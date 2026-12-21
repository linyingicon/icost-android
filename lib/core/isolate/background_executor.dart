import 'dart:async';

import 'package:flutter/foundation.dart' show compute;

typedef BackgroundEntry<M, R> = FutureOr<R> Function(M message);

/// 统一的后台任务执行器（P0-02）。
///
/// 规则：
/// - 所有大型 JSON 解析、加解密、编码都通过 [run] 在后台 isolate 执行；
/// - 超时或 isolate 失败时**直接抛出**，绝不退回主 Isolate 同步执行；
/// - 支持同 key 单飞（single-flight），避免同一份数据被重复解析 / 重复解密；
/// - 记录最近任务状态，便于诊断与测试，但不长期持有大对象（结果不缓存）。
class BackgroundTaskExecutor {
  BackgroundTaskExecutor._();

  static final BackgroundTaskExecutor instance = BackgroundTaskExecutor._();

  final Map<String, Future<Object?>> _inFlight = {};

  int _active = 0;
  int _completed = 0;
  int _failed = 0;
  String? _lastLabel;
  Object? _lastError;

  int get activeTasks => _active;
  int get completedTasks => _completed;
  int get failedTasks => _failed;
  String? get lastLabel => _lastLabel;
  Object? get lastError => _lastError;

  /// 在后台 isolate 执行 [entry]。禁止主线程回退。
  Future<R> run<M, R>({
    required BackgroundEntry<M, R> entry,
    required M message,
    required String label,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    _active++;
    _lastLabel = label;
    try {
      final result = await compute<M, R>(entry, message).timeout(timeout);
      _completed++;
      return result;
    } catch (e) {
      _failed++;
      _lastError = e;
      rethrow;
    } finally {
      _active--;
    }
  }

  /// 同一 [key] 的任务共享同一个 Future，避免重复解析 / 重复解密。
  /// 任务结束（成功或失败）后立即移除，不缓存结果、不保留大数据。
  Future<R> singleFlight<R>({
    required String key,
    required Future<R> Function() task,
  }) {
    final existing = _inFlight[key];
    if (existing != null) return existing.then((v) => v as R);
    late final Future<Object?> wrapped;
    wrapped = task().then<Object?>((v) => v).whenComplete(() {
      if (identical(_inFlight[key], wrapped)) _inFlight.remove(key);
    });
    _inFlight[key] = wrapped;
    return wrapped.then((v) => v as R);
  }

  /// 仅供测试：等待当前全部后台任务结束。
  Future<void> get idle async {
    while (_inFlight.isNotEmpty) {
      await Future.wait(_inFlight.values.toList());
    }
  }
}
