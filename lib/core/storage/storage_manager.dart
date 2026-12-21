import 'dart:convert';

import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/storage/json_storage_default.dart'
    if (dart.library.io) 'package:youshu_app/core/storage/json_storage_io.dart'
    if (dart.library.js_interop) 'package:youshu_app/core/storage/json_storage_web.dart'
    as backend;

enum LoadStatus { ok, empty, corrupt }

class LoadResult {
  final LoadStatus status;
  final IcostState? state;
  final String? error;
  LoadResult(this.status, {this.state, this.error});
}

/// 顶层解析函数：只在后台 isolate 里做纯数据转换（jsonDecode + fromJson），
/// 不触碰插件，避免大数据文件在冷启动时阻塞首帧导致一直转圈。
IcostState? parseIcostStateText(String text) {
  if (text.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(text);
    if (decoded is! Map) return null;
    return IcostState.fromJson(decoded.map((k, v) => MapEntry('$k', v)));
  } catch (_) {
    // 非法 JSON / 结构异常统一返回 null（由调用方按损坏处理），不抛到界面。
    return null;
  }
}

/// 单文件 JSON 持久化：移动端写文件（主文件 + .bak + 每日快照），
/// Web 端写到浏览器 localStorage，接口保持一致。
/// 损坏时先回备份，仍不可读则进入只读保护，不覆盖原数据。
abstract class StatePersistence {
  String get path;
  LoadResult load();
  Future<LoadResult> loadAsync();
  void save(IcostState state);
  Future<void> saveAsync(IcostState state) async => save(state);
  Future<void> waitForWrites() async {}
  String? snapshot({int keep = 7, DateTime? now});
  Future<String?> snapshotAsync({int keep = 7, DateTime? now}) async =>
      snapshot(keep: keep, now: now);
  int snapshotCount();
  List<({String id, int count})> listSnapshots();
  String? readSnapshotText(String id);

  /// 异步读取指定快照原文。SQLite 存储里快照密文存于数据库，同步接口
  /// 拿不到；默认实现退回同步读取（Web / 旧 JSON 文件实现）。
  Future<String?> readSnapshotTextAsync(String id) async =>
      readSnapshotText(id);
  ({int count, int size})? get backupInfo;
  String? readBackupText();

  /// 异步读取最新备份原文（优先最新每日快照，其次 .bak）。
  Future<String?> readBackupTextAsync() async => readBackupText();
  void wipe();
  Future<void> wipeAsync() async => wipe();
}

abstract class JsonStoreFile implements StatePersistence {
  /// [keyPath] 为加密密钥文件位置：应与数据文件分目录存放，
  /// 这样单独拷走 `.json` / `.bak` / 每日快照也解不开。
  /// 缺省时退化为与数据文件同目录（仅测试与本地脚本使用）。
  factory JsonStoreFile(String path, {String? keyPath}) =>
      backend.createJsonStore(path, keyPath: keyPath);

  /// 逻辑路径（移动端为文件绝对路径，Web 端为存储键前缀）
  String get path;

  LoadResult load();

  /// 异步读取：移动端把 JSON 解析放到后台 isolate，启动不卡主线程。
  /// 默认（Web）退回同步实现。
  Future<LoadResult> loadAsync() async => load();

  void save(IcostState state);

  /// 每日快照：只保留最近 [keep] 份。返回快照标识，失败/无数据返回 null。
  String? snapshot({int keep = 7, DateTime? now});
  Future<String?> snapshotAsync({int keep = 7, DateTime? now}) async =>
      snapshot(keep: keep, now: now);

  /// 已保留的每日快照数量
  int snapshotCount();

  /// 列出可用每日快照（标识 + 记录条数），按日期倒序。
  /// 标识为 'YYYY-MM-DD'，供 UI 展示与选择恢复。
  List<({String id, int count})> listSnapshots();

  /// 读取指定每日快照原文，供恢复使用；不存在返回 null。
  String? readSnapshotText(String id);

  /// .bak 快照信息：条数与大小
  ({int count, int size})? get backupInfo;

  /// 读取 .bak 原文，供恢复使用；不存在返回 null
  String? readBackupText();

  /// 异步读取指定快照原文（默认回退同步实现）
  Future<String?> readSnapshotTextAsync(String id) async =>
      readSnapshotText(id);

  /// 异步读取最新备份原文（默认回退同步实现）
  Future<String?> readBackupTextAsync() async => readBackupText();

  /// 清空本机全部数据：主文件、备份与每日快照
  void wipe();
}
