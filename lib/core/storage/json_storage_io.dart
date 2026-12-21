import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show compute;

import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/core/isolate/isolate_manager.dart';
import 'package:youshu_app/core/security/encryption_service.dart';
import 'package:youshu_app/core/security/key_manager.dart';

class _IoJsonStore implements JsonStoreFile {
  @override
  final String path;
  late final File _file = File(path);
  late final File _backup = File('$path.bak');

  /// 落盘加密：主文件、.bak、每日快照存的内容都是密文。
  /// 密钥懒加载（Android 上经 Android Keystore 封装/解封），与数据文件分目录存放。
  final String _keyPath;
  Future<({String key, bool created})>? _keyFuture;
  String? _keyCache;
  bool _keyCreated = false;
  DataCipher? _cipherCache;

  Future<({String key, bool created})> _ensureKey() async {
    final cached = _keyCache;
    if (cached != null) return (key: cached, created: _keyCreated);
    final info = await (_keyFuture ??= loadOrCreateDataKeyAsync(_keyPath));
    _keyCache = info.key;
    _keyCreated = info.created;
    return info;
  }

  /// 同步路径兼容：仅历史明文密钥文件（桌面/测试/旧版）可直接读取；
  /// Android Keystore 封装密钥必须走异步加载，此处不会覆盖原密钥文件。
  ({String key, bool created}) get _keyInfoSync {
    final cached = _keyCache;
    if (cached != null) return (key: cached, created: _keyCreated);
    final info = loadOrCreateDataKey(_keyPath);
    _keyCache = info.key;
    _keyCreated = info.created;
    return info;
  }

  DataCipher get _cipher =>
      _cipherCache ??= DataCipher.fromKeyString(_keyInfoSync.key);

  _IoJsonStore(this.path, {String? keyPath})
      : _keyPath = keyPath ?? '$path.key';

  /// 把磁盘原文解成明文 JSON；解密失败返回 null，按损坏处理。
  String? _plain(String raw) {
    final text = _cipher.open(raw);
    if (text == null || text.trim().isEmpty) return null;
    return text;
  }

  /// 主文件是否处于「我们确认过可读」的状态。
  /// 加载时从主文件成功读出为 true；只能从 .bak 回退时为 false。
  /// save() 只有在 true 时才把旧主文件复制成 .bak，避免把损坏文件
  /// 覆盖掉唯一完好的备份。
  bool _healthy = false;

  /// 保存串行队列：避免并发写同一个 .tmp 文件
  Future<void> _saveQueue = Future<void>.value();

  /// 最近一次保存/加载时的账单条数：生成快照时直接复用，无需重新解析
  int _lastSavedCount = 0;

  /// .bak / .daily 元数据在后台 isolate 解密统计后缓存到这里，
  /// 界面（我的页备份文案、备份页快照列表）读取时不再主线程同步解密。
  ({int count, int size})? _metaInfo;
  List<({String id, int count})> _metaSnaps = const [];
  bool _metaStarted = false;

  /// 读不出来时给出准确原因：密钥这次是新生成的、而磁盘上是密文，
  /// 说明是「密钥丢失」（多见于换机后只恢复了数据文件），
  /// 提示应指向导出/云端备份恢复，而不是笼统的「文件损坏」。
  String _corruptReason(File f) {
    try {
      if (_keyCreated && f.existsSync()) {
        if (DataCipher.isSealed(f.readAsStringSync())) {
          return '本机加密密钥丢失，数据无法解密';
        }
      }
    } catch (_) {}
    return '主文件与备份都无法解析';
  }

  /// 启动路径使用异步读取，避免大文件 readAsStringSync 阻塞 UI isolate。
  Future<String> _corruptReasonAsync(File f) async {
    try {
      if (_keyCreated && await f.exists()) {
        final raw = await f.readAsString();
        if (DataCipher.isSealed(raw)) return '本机加密密钥丢失，数据无法解密';
      }
    } catch (_) {}
    return '主文件与备份都无法解析';
  }

  @override
  LoadResult load() {
    final primary = _read(_file);
    if (primary != null) {
      _healthy = true;
      return LoadResult(LoadStatus.ok, state: primary);
    }
    if (!_file.existsSync()) return LoadResult(LoadStatus.empty);
    final bak = _read(_backup);
    if (bak != null)
      return LoadResult(LoadStatus.ok, state: bak, error: '主文件不可读，已回退备份');
    return LoadResult(LoadStatus.corrupt, error: _corruptReason(_file));
  }

  /// 异步读取：文件 IO 与 JSON 解析都不占主线程，
  /// 大数据量冷启动不再长时间卡在转圈页。
  @override
  Future<LoadResult> loadAsync() async {
    final primary = await _readAsync(_file);
    if (primary != null) {
      _healthy = true;
      _lastSavedCount = primary.records.length;
      _warmMeta();
      return LoadResult(LoadStatus.ok, state: primary);
    }
    if (!await _file.exists()) return LoadResult(LoadStatus.empty);
    final bak = await _readAsync(_backup);
    if (bak != null) {
      _lastSavedCount = bak.records.length;
      _warmMeta();
      return LoadResult(LoadStatus.ok, state: bak, error: '主文件不可读，已回退备份');
    }
    return LoadResult(LoadStatus.corrupt,
        error: await _corruptReasonAsync(_file));
  }

  /// 后台预热 .bak / .daily 元数据：只在后台 isolate 里解密计数，
  /// 结果写入缓存；主线程绝不同步解密整份备份/快照。
  void _warmMeta() {
    if (_metaStarted) return;
    _metaStarted = true;
    unawaited(_warmMetaAsync());
  }

  Future<void> _warmMetaAsync() async {
    try {
      final paths = <Map<String, dynamic>>[];
      final dir = Directory('${_file.path}.daily');
      if (await dir.exists()) {
        await for (final f in dir.list()) {
          if (f is! File || !f.path.endsWith('.json')) continue;
          final id =
              f.uri.pathSegments.last.replaceFirst(RegExp(r'\.json$'), '');
          paths.add(<String, dynamic>{'id': id, 'path': f.path});
        }
      }
      final bak = File('${_file.path}.bak');
      final hasBak = await bak.exists();
      if (!hasBak && paths.isEmpty) return;
      final keyInfo = await _ensureKey();
      final scanned =
          await compute(scanLegacyBackupMetaInBackground, <String, dynamic>{
        'key': keyInfo.key,
        'legacyPaths': paths,
        'backupPath': hasBak ? bak.path : null,
      });
      final snaps = <({String id, int count})>[
        for (final raw in (scanned['items'] as List?) ?? const <dynamic>[])
          (
            id: '${(raw as Map)['id']}',
            count: raw['count'] is int ? raw['count'] as int : 0,
          ),
      ]..sort((a, b) => b.id.compareTo(a.id));
      _metaSnaps = snaps;
      if (scanned['hasBackup'] == true) {
        _metaInfo = (
          count: scanned['backupCount'] as int? ?? 0,
          size: scanned['backupSize'] as int? ?? 0,
        );
      }
    } catch (_) {
      // 后台统计失败不影响启动与已有功能
    }
  }

  Future<IcostState?> _readAsync(File f) async {
    try {
      if (!await f.exists()) return null;
      final raw = await f.readAsString();
      if (raw.trim().isEmpty) return null;
      // AES-GCM 解密（纯 Dart 实现）+ jsonDecode + fromJson 全部放后台 isolate：
      // 大账本冷启动时主线程不再被同步解密堵死。
      try {
        final keyInfo = await _ensureKey();
        return await compute(decryptAndParseStateInBackground,
                <String, dynamic>{'key': keyInfo.key, 'raw': raw})
            .timeout(const Duration(seconds: 30));
      } catch (_) {
        // Isolate 启动失败或超时时绝不退回主 isolate 同步解密/解析。
        // 大账本会堵塞 Flutter 事件循环，导致启动看门狗也无法执行、无限转圈。
        // 返回 null 交由上层尝试 .bak；原始文件和备份均不删除、不覆盖。
        return null;
      }
    } catch (_) {
      return null;
    }
  }

  IcostState? _read(File f) {
    try {
      if (!f.existsSync()) return null;
      final text = _plain(f.readAsStringSync());
      if (text == null) return null;
      final decoded = jsonDecode(text);
      if (decoded is! Map) return null;
      return IcostState.fromJson(decoded.map((k, v) => MapEntry('$k', v)));
    } catch (_) {
      return null;
    }
  }

  /// 原子写入：先写 .tmp，再改名覆盖，避免中途断电留下半个文件
  @override
  void save(IcostState state) {
    final text = _cipher.seal(jsonEncode(state.toJson()));
    // 只有确认过主文件可读时才滚动备份；否则当前主文件很可能就是
    // 损坏的那一份，复制过去会把唯一完好的 .bak 覆盖掉。
    if (_healthy && _file.existsSync()) {
      _file.copySync(_backup.path);
    }
    final tmp = File('${_file.path}.tmp');
    tmp.writeAsStringSync(text, flush: true);
    tmp.renameSync(_file.path);
    _healthy = true;
  }

  /// 后台把状态编码 + 加密为落盘文本。
  ///
  /// 安全约束：isolate 不可用、异常或超时一律直接抛出，禁止回退到主 isolate
  /// 同步编码/加密大账本；保存失败由上层提示，磁盘旧主文件与 .bak 均保持原样。
  Future<String> _sealInBackground(Map<String, dynamic> data) async {
    final keyInfo = await _ensureKey();
    final args = <String, dynamic>{'key': keyInfo.key, 'data': data};
    try {
      return await compute(encodeSealedJsonInBackground, args)
          .timeout(const Duration(seconds: 30));
    } catch (e) {
      throw StateError('后台保存编码/加密失败（已中止，不覆盖原数据）：$e');
    }
  }

  /// 后台解密落盘文本（用户恢复备份 / 快照时按需调用）。
  Future<String?> _decryptInBackground(String raw) async {
    try {
      final keyInfo = await _ensureKey();
      return await compute(decryptTextInBackground, <String, dynamic>{
        'key': keyInfo.key,
        'raw': raw
      }).timeout(const Duration(seconds: 30));
    } catch (_) {
      // P0-02：后台解密失败/超时返回 null（按损坏处理），不回退主线程解密。
      return null;
    }
  }

  /// 异步保存：jsonEncode + AES 加密放到后台 isolate，文件写入异步化，
  /// 主线程不再同步做整包加密与同步写盘。
  @override
  Future<void> saveAsync(IcostState state) {
    final data = state.toJson();
    final count = state.records.length;
    final task = _saveQueue.then((_) async {
      final text = await _sealInBackground(data);
      // 只有确认过主文件可读时才滚动备份；否则当前主文件很可能就是
      // 损坏的那一份，复制过去会把唯一完好的 .bak 覆盖掉。
      if (_healthy && await _file.exists()) {
        try {
          await _file.copy(_backup.path);
        } catch (_) {}
      }
      final tmp = File('${_file.path}.tmp');
      await tmp.writeAsString(text, flush: true);
      await tmp.rename(_file.path);
      _healthy = true;
      _lastSavedCount = count;
    });
    _saveQueue = task.then((_) {}).catchError((_) {});
    return task;
  }

  @override
  Future<String?> snapshotAsync({int keep = 7, DateTime? now}) async {
    try {
      if (!_healthy || !await _file.exists()) return null;
      final d = now ?? DateTime.now();
      final dir = Directory('${_file.path}.daily');
      if (!await dir.exists()) await dir.create(recursive: true);
      final id = '${d.year}-${_p(d.month)}-${_p(d.day)}';
      final target = File('${dir.path}/$id.json');
      if (!await target.exists()) {
        await _file.copy(target.path);
      }
      final all = await dir
          .list()
          .where((f) => f is File && f.path.endsWith('.json'))
          .cast<File>()
          .toList();
      all.sort((a, b) => a.path.compareTo(b.path));
      while (all.length > keep) {
        try {
          await all.removeAt(0).delete();
        } catch (_) {}
      }
      if (!_metaSnaps.any((s) => s.id == id)) {
        _metaSnaps = [..._metaSnaps, (id: id, count: _lastSavedCount)]
          ..sort((a, b) => b.id.compareTo(a.id));
      }
      return target.path;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> waitForWrites() async {}

  /// 每日快照：把当前文件复制到 `<file>.daily/YYYY-MM-DD.json`，只保留最近 [keep] 份。
  /// 与滚动 .bak 的区别是「同一天多次保存不会互相覆盖」。
  @override
  String? snapshot({int keep = 7, DateTime? now}) {
    try {
      // 主文件不可读（本次是从 .bak 回退或损坏状态）时不要再做每日快照，
      // 否则会把损坏内容固化成当天唯一的历史快照。
      if (!_healthy || !_file.existsSync()) return null;
      final d = now ?? DateTime.now();
      final dir = Directory('${_file.path}.daily');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final name = '${d.year}-${_p(d.month)}-${_p(d.day)}.json';
      final target = File('${dir.path}/$name');
      if (target.existsSync()) return target.path;
      target.writeAsStringSync(_file.readAsStringSync(), flush: true);
      final all = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      while (all.length > keep) {
        all.removeAt(0).deleteSync();
      }
      return target.path;
    } catch (_) {
      return null;
    }
  }

  @override
  int snapshotCount() {
    if (!_metaStarted) return _snapshotCountSync();
    _warmMeta();
    return _metaSnaps.length;
  }

  int _snapshotCountSync() {
    try {
      final dir = Directory('${_file.path}.daily');
      if (!dir.existsSync()) return 0;
      return dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .length;
    } catch (_) {
      return 0;
    }
  }

  /// 备份元数据：启动路径已在后台预热（_warmMeta），界面构建时只读缓存，
  /// 绝不在主线程同步解密整份 .bak；仅在从未走过异步加载（测试 / 同步调用）
  /// 时退回同步读取。
  @override
  ({int count, int size})? get backupInfo {
    if (!_metaStarted) {
      if (!_backup.existsSync()) return null;
      try {
        final text = _plain(_backup.readAsStringSync());
        if (text == null) return null;
        final data = jsonDecode(text);
        final n = data is Map && data['records'] is List
            ? (data['records'] as List).length
            : 0;
        return (count: n, size: text.length);
      } catch (_) {
        return null;
      }
    }
    _warmMeta();
    return _metaInfo;
  }

  @override
  String? readBackupText() {
    try {
      if (!_backup.existsSync()) return null;
      return _plain(_backup.readAsStringSync());
    } catch (_) {
      return null;
    }
  }

  @override
  List<({String id, int count})> listSnapshots() {
    if (!_metaStarted) return _listSnapshotsSync();
    _warmMeta();
    return List<({String id, int count})>.of(_metaSnaps);
  }

  List<({String id, int count})> _listSnapshotsSync() {
    try {
      final dir = Directory('${_file.path}.daily');
      if (!dir.existsSync()) return const [];
      final out = <({String id, int count})>[];
      for (final f in dir.listSync().whereType<File>()) {
        if (!f.path.endsWith('.json')) continue;
        final id = f.uri.pathSegments.last.replaceFirst(RegExp(r'\.json$'), '');
        var count = 0;
        try {
          final text = _plain(f.readAsStringSync());
          if (text != null) {
            final data = jsonDecode(text);
            if (data is Map && data['records'] is List) {
              count = (data['records'] as List).length;
            }
          }
        } catch (_) {}
        out.add((id: id, count: count));
      }
      out.sort((a, b) => b.id.compareTo(a.id));
      return out;
    } catch (_) {
      return const [];
    }
  }

  @override
  String? readSnapshotText(String id) {
    try {
      final f = File('${_file.path}.daily/$id.json');
      if (!f.existsSync()) return null;
      return _plain(f.readAsStringSync());
    } catch (_) {
      return null;
    }
  }

  /// 清空磁盘上的全部本机数据：主文件、备份、临时文件与每日快照
  @override
  void wipe() {
    for (final f in [_file, _backup, File('${_file.path}.tmp')]) {
      try {
        if (f.existsSync()) f.deleteSync();
      } catch (_) {
        // 忽略：单个文件删不掉不影响其余清理
      }
    }
    try {
      final dir = Directory('${_file.path}.daily');
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (_) {
      // 忽略
    }
  }

  static String _p(int v) => v.toString().padLeft(2, '0');
  @override
  Future<void> wipeAsync() async => wipe();

  @override
  Future<String?> readSnapshotTextAsync(String id) async {
    try {
      final f = File('${_file.path}.daily/$id.json');
      if (!await f.exists()) return null;
      return await _decryptInBackground(await f.readAsString());
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> readBackupTextAsync() async {
    try {
      if (!await _backup.exists()) return null;
      return await _decryptInBackground(await _backup.readAsString());
    } catch (_) {
      return null;
    }
  }
}

JsonStoreFile createJsonStore(String path, {String? keyPath}) =>
    _IoJsonStore(path, keyPath: keyPath);
