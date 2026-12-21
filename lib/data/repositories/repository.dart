/// Repository 基础层（P1-02 / P1-06）。
///
/// 架构约定：
///   UI → Controller / UseCase → Repository → 数据源（Store / 本地存储）
///
/// - 所有 Repository 通过 [StoreProvider] 拿到当前内存数据层（引用最新 store），
///   UI 与 Controller 不直接接触存储实现（SQLite / JSON 文件 / 加密层）。
/// - [Repository.guard] 统一捕获数据层异常并归类为 [AppException]（P1-05），
///   同时写入脱敏日志；不吞异常，业务语义保持不变。
/// - 多步写操作用 [RepositoryTransaction] 保护：失败时按数据分区快照回滚，
///   保证不会留下「改了一半」的状态；单步写操作本身是原子的。
library;

import 'dart:convert';

import 'package:youshu_app/core/errors/app_exception.dart';
import 'package:youshu_app/core/logging/app_logger.dart';
import 'package:youshu_app/data/datasources/store.dart';

/// 提供当前最新 [Store] 的函数（由应用装配层注入）。
typedef StoreProvider = Store Function();

/// 所有 Repository 的基类。
abstract class Repository {
  Repository(this.storeProvider, {required this.errorCode});

  final StoreProvider storeProvider;

  /// 该仓库的兜底错误归类。
  final AppErrorCode errorCode;

  /// 当前数据层（每次都取最新引用，状态替换后自动生效）。
  Store get store => storeProvider();

  /// 日志作用域（默认类名）。
  String get scope => runtimeType.toString();

  /// 同步执行数据操作，并将异常统一归类为 [AppException]。
  T guard<T>(String operation, T Function() action, {AppErrorCode? code}) {
    try {
      return action();
    } catch (e, st) {
      final ex = _classify(e, st, code ?? errorCode);
      AppLogger.warn('$operation 失败: ${ex.message}', scope: scope, error: e);
      if (e is AppException) rethrow;
      throw ex;
    }
  }

  /// 异步执行数据操作，并将异常统一归类为 [AppException]。
  Future<T> guardAsync<T>(String operation, Future<T> Function() action,
      {AppErrorCode? code}) async {
    try {
      return await action();
    } catch (e, st) {
      final ex = _classify(e, st, code ?? errorCode);
      AppLogger.warn('$operation 失败: ${ex.message}', scope: scope, error: e);
      if (e is AppException) rethrow;
      throw ex;
    }
  }

  AppException _classify(Object e, StackTrace st, AppErrorCode fallback) {
    if (e is StateError) {
      // 数据层抛出的 StateError 都是面向用户的业务校验提示（如「金额必须大于零」），
      // 归类为校验异常，并保留原文作为用户提示。
      return ValidationException(e.message,
          userMessage: e.message, cause: e, stackTrace: st);
    }
    if (e is ArgumentError) {
      return ValidationException('$e', cause: e, stackTrace: st);
    }
    return mapToAppException(e, stackTrace: st, fallbackCode: fallback);
  }
}

/// 业务事务：在操作失败时把受影响的数据分区恢复到事务开始前的快照。
///
/// 只对传入的 [sections]（`state.raw` 的顶层键，如 `accounts` / `records` / `benefits`）
/// 做 JSON 深拷贝，避免对整包大账本做无谓的全量复制。
class RepositoryTransaction {
  RepositoryTransaction._(
      this._store, this.name, this._sections, this._snapshots, this._existed);

  final Store _store;
  final String name;
  final Set<String> _sections;
  final Map<String, dynamic> _snapshots;
  final Set<String> _existed;

  bool _finished = false;

  /// 事务是否已结束（提交或回滚）。
  bool get finished => _finished;

  /// 提交事务：保留全部改动。
  void commit() {
    _finished = true;
  }

  /// 回滚事务：把涉及的数据分区恢复为事务开始前的快照。
  void rollback() {
    if (_finished) return;
    _finished = true;
    final raw = _store.state.raw;
    for (final section in _sections) {
      if (_existed.contains(section)) {
        raw[section] = _deepCopy(_snapshots[section]);
      } else {
        raw.remove(section);
      }
    }
    AppLogger.warn('事务已回滚: $name', scope: 'repository.transaction');
  }
}

dynamic _deepCopy(dynamic value) {
  if (value == null) return null;
  try {
    return jsonDecode(jsonEncode(value));
  } catch (_) {
    // 非 JSON 可编码的数据（理论上不会出现在 state.raw）：退化为浅拷贝引用。
    if (value is List) return List<dynamic>.from(value);
    if (value is Map) return Map<String, dynamic>.from(value);
    return value;
  }
}

/// 事务管理器：由 Repository 聚合对象提供。
class RepositoryTransactions {
  RepositoryTransactions(this._storePointer);

  final Store Function() _storePointer;

  /// 开启事务并记录 [sections] 的快照。
  RepositoryTransaction begin(String name, Iterable<String> sections) {
    final store = _storePointer();
    final raw = store.state.raw;
    final keys = sections.toSet();
    final snapshots = <String, dynamic>{};
    final existed = <String>{};
    for (final key in keys) {
      if (raw.containsKey(key)) {
        existed.add(key);
        snapshots[key] = _deepCopy(raw[key]);
      }
    }
    return RepositoryTransaction._(store, name, keys, snapshots, existed);
  }

  /// 在事务中执行 [body]：成功提交、异常回滚并把异常继续抛出。
  T run<T>(String name, Iterable<String> sections, T Function() body) {
    final tx = begin(name, sections);
    try {
      final result = body();
      tx.commit();
      return result;
    } catch (_) {
      tx.rollback();
      rethrow;
    }
  }
}
