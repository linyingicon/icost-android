import 'dart:convert';

import 'package:web/web.dart' as web;

import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/core/security/encryption_service.dart';
import 'package:youshu_app/core/security/key_manager.dart';

/// Web 端存储：用 localStorage 模拟「主文件 / .bak / 每日快照」三个层次，
/// 让同一套持久化逻辑在浏览器里也能工作（刷新不丢数据）。
/// 存放内容为 AES-256-GCM 密文，密钥是 localStorage 里另一个独立的键。
class _WebJsonStore implements JsonStoreFile {
  @override
  final String path;

  _WebJsonStore(this.path, {String? keyPath})
      : _keyPath = keyPath ?? '$path.key';

  final String _keyPath;

  late final ({String key, bool created}) _keyInfo =
      loadOrCreateDataKey(_keyPath);
  late final DataCipher _cipher = DataCipher.fromKeyString(_keyInfo.key);

  /// 把存储原文解成明文；解密失败返回 null，按损坏处理。
  String? _plain(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final text = _cipher.open(raw);
    if (text == null || text.trim().isEmpty) return null;
    return text;
  }

  web.Storage get _ls => web.window.localStorage;

  /// 主文件本次是否可正常解析。为 false（回退到 .bak 或彻底损坏）时禁止把
  /// 损坏的主文件滚动进 .bak / 每日快照，否则会覆盖唯一可用的备份。
  bool _healthy = true;

  String get _mainKey => 'icost:$path';
  String get _bakKey => '$_mainKey.bak';
  String get _dailyIndexKey => '$_mainKey.daily.index';
  String _dailyKey(String name) => '$_mainKey.daily.$name';

  @override
  LoadResult load() {
    final primary = _parse(_ls.getItem(_mainKey));
    if (primary != null) {
      _healthy = true;
      return LoadResult(LoadStatus.ok, state: primary);
    }
    if (_ls.getItem(_mainKey) == null) {
      _healthy = true;
      return LoadResult(LoadStatus.empty);
    }
    final bak = _parse(_ls.getItem(_bakKey));
    // 主文件损坏：即便备份可用也标记为不健康，避免下次保存把损坏主文件
    // 写进 .bak 覆盖掉这份唯一可用的备份。
    _healthy = false;
    if (bak != null)
      return LoadResult(LoadStatus.ok, state: bak, error: '主文件不可读，已回退备份');
    return LoadResult(LoadStatus.corrupt, error: '主文件与备份都无法解析');
  }

  /// Web 端 localStorage 读取本身就是同步的，保持原逻辑即可。
  @override
  Future<LoadResult> loadAsync() async => load();

  IcostState? _parse(String? text) {
    try {
      final plain = _plain(text);
      if (plain == null) return null;
      final decoded = jsonDecode(plain);
      if (decoded is! Map) return null;
      return IcostState.fromJson(decoded.map((k, v) => MapEntry('$k', v)));
    } catch (_) {
      return null;
    }
  }

  @override
  void save(IcostState state) {
    final text = _cipher.seal(jsonEncode(state.toJson()));
    final old = _ls.getItem(_mainKey);
    // 只在旧主文件确认可解析时才滚动 .bak，避免用损坏内容覆盖好备份。
    if (old != null && _healthy) _ls.setItem(_bakKey, old);
    _ls.setItem(_mainKey, text);
    // 新主文件已写入且可被后续读取，恢复正常状态
    _healthy = true;
  }

  @override
  Future<void> saveAsync(IcostState state) async => save(state);

  @override
  Future<String?> snapshotAsync({int keep = 7, DateTime? now}) async =>
      snapshot(keep: keep, now: now);

  @override
  Future<void> waitForWrites() async {}

  @override
  String? snapshot({int keep = 7, DateTime? now}) {
    // 不健康（主文件损坏）时不要生成快照，避免把损坏内容存成历史版本。
    if (!_healthy) return null;
    final text = _ls.getItem(_mainKey);
    if (text == null) return null;
    final d = now ?? DateTime.now();
    final name = '${d.year}-${_p(d.month)}-${_p(d.day)}';
    final key = _dailyKey(name);
    if (_ls.getItem(key) != null) return 'daily/$name.json';
    _ls.setItem(key, text);
    final index = _dailyIndex();
    if (!index.contains(name)) index.add(name);
    index.sort();
    while (index.length > keep) {
      final removed = index.removeAt(0);
      _ls.removeItem(_dailyKey(removed));
    }
    _ls.setItem(_dailyIndexKey, jsonEncode(index));
    return 'daily/$name.json';
  }

  List<String> _dailyIndex() {
    final raw = _ls.getItem(_dailyIndexKey);
    if (raw == null || raw.isEmpty) return <String>[];
    try {
      final v = jsonDecode(raw);
      if (v is List) return v.map((e) => '$e').toList();
    } catch (_) {}
    return <String>[];
  }

  @override
  int snapshotCount() => _dailyIndex().length;

  @override
  List<({String id, int count})> listSnapshots() {
    final out = <({String id, int count})>[];
    final index = _dailyIndex()..sort();
    for (final name in index.reversed) {
      final text = _plain(_ls.getItem(_dailyKey(name)));
      var count = 0;
      if (text != null) {
        try {
          final data = jsonDecode(text);
          if (data is Map && data['records'] is List) {
            count = (data['records'] as List).length;
          }
        } catch (_) {}
      }
      out.add((id: name, count: count));
    }
    return out;
  }

  @override
  String? readSnapshotText(String id) {
    final name = id.startsWith('daily/')
        ? id
            .replaceFirst(RegExp(r'^daily/'), '')
            .replaceFirst(RegExp(r'\.json$'), '')
        : id;
    return _plain(_ls.getItem(_dailyKey(name)));
  }

  @override
  ({int count, int size})? get backupInfo {
    final text = _plain(_ls.getItem(_bakKey));
    if (text == null) return null;
    try {
      final data = jsonDecode(text);
      final n = data is Map && data['records'] is List
          ? (data['records'] as List).length
          : 0;
      return (count: n, size: text.length);
    } catch (_) {
      return null;
    }
  }

  @override
  String? readBackupText() => _plain(_ls.getItem(_bakKey));

  @override
  void wipe() {
    for (final name in _dailyIndex()) {
      _ls.removeItem(_dailyKey(name));
    }
    _ls.removeItem(_dailyIndexKey);
    _ls.removeItem(_bakKey);
    _ls.removeItem(_mainKey);
  }

  static String _p(int v) => v.toString().padLeft(2, '0');
  @override
  Future<void> wipeAsync() async => wipe();

  @override
  Future<String?> readSnapshotTextAsync(String id) async =>
      readSnapshotText(id);

  @override
  Future<String?> readBackupTextAsync() async => readBackupText();
}

JsonStoreFile createJsonStore(String path, {String? keyPath}) =>
    _WebJsonStore(path, keyPath: keyPath);
