import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/core/security/encryption_service.dart';
import 'package:youshu_app/core/database/database_version.dart';

/// 启动 / 保存路径上的重活统一放这里，由 [compute] 在后台 isolate 执行。
///
/// 背景：旧数据变大后，AES-GCM（pointycastle 纯 Dart 实现）加解密整包
/// JSON、SHA-256、jsonEncode / jsonDecode 都是同步 CPU 操作。只要其中一个
/// 留在主 isolate，冷启动时整个事件循环会被堵死——启动页转圈动画卡住、
/// 看门狗 Timer 无法触发、「跳过加载」按钮也点不动，用户看到的就是
/// 「更新安装包后开屏旋转进不去，清数据才恢复」。
///
/// 这里的函数都是纯数据转换，不触碰插件 / rootBundle，可以安全跨 isolate。

int _countRecords(String text) {
  try {
    final v = jsonDecode(text);
    return v is Map && v['records'] is List ? (v['records'] as List).length : 0;
  } catch (_) {
    return 0;
  }
}

/// 后台把状态 Map 编码为 JSON 并用 AES-GCM 加密为落盘文本。
/// 供旧版 JSON 存储（v1.2.7 沿用下来的主存储路径）异步保存使用，
/// 避免在主线程同步 jsonEncode + 纯 Dart AES 加密整份账本。
String encodeSealedJsonInBackground(Map<String, dynamic> args) {
  final key = args['key'] as String;
  final data = Map<String, dynamic>.from(args['data'] as Map);
  final plain = jsonEncode(data);
  return DataCipher.fromKeyString(key).seal(plain);
}

String _sha256Hex(String text) => sha256.convert(utf8.encode(text)).toString();

/// 后台把状态 Map 编码为 JSON，同时算出业务指纹、AES-GCM 密文与明文哈希。
///
/// 返回的 `plain` / `sealed` 都比较大，但跨 isolate 只发生一次拷贝；
/// 相比在主线程同步加密几十 MB 数据，这点拷贝开销可以忽略。
Map<String, dynamic> encodeAndSealStateInBackground(Map<String, dynamic> args) {
  final data = Map<String, dynamic>.from(args['data'] as Map);
  final key = args['key'] as String;
  final plain = jsonEncode(data);
  // 业务指纹：抹掉每次保存都会前进的同步时间戳，只反映真正的业务数据。
  final biz = <String, dynamic>{...data};
  final sync = biz['syncMeta'];
  if (sync is Map) {
    final m = <String, dynamic>{...sync.map((k, v) => MapEntry('$k', v))};
    m.remove('updatedAt');
    biz['syncMeta'] = m;
  }
  final fingerprint = _sha256Hex(jsonEncode(biz));
  final sealed = DataCipher.fromKeyString(key).seal(plain);
  final hash = _sha256Hex(plain);
  return <String, dynamic>{
    'plain': plain,
    'sealed': sealed,
    'hash': hash,
    'fingerprint': fingerprint,
    // v5：财务中心派生索引（只统计各集合条数，不含业务明细）
    'financeIndex': financeIndexFromData(data),
  };
}

/// 后台完成 SQLite 主 payload 的解密 + 哈希校验 + 模型解析。
///
/// 返回 `{ok, state?, plain?, reason?}`；任何失败都返回 ok=false，
/// 由调用方决定是否回退旧 JSON 或标记损坏，绝不在这里抛异常。
Map<String, dynamic> decodeAndParseSealedStateInBackground(
    Map<String, dynamic> args) {
  final key = args['key'] as String;
  final sealed = args['sealed'] as String? ?? '';
  final expectHash = args['hash'] as String?;
  try {
    final plain =
        sealed.isEmpty ? null : DataCipher.fromKeyString(key).open(sealed);
    if (plain == null || plain.trim().isEmpty) {
      return <String, dynamic>{'ok': false, 'reason': 'decrypt'};
    }
    if (expectHash != null &&
        expectHash.isNotEmpty &&
        _sha256Hex(plain) != expectHash) {
      return <String, dynamic>{'ok': false, 'reason': 'hash'};
    }
    final st = parseIcostStateText(plain);
    if (st == null) return <String, dynamic>{'ok': false, 'reason': 'parse'};
    return <String, dynamic>{'ok': true, 'state': st, 'plain': plain};
  } catch (e) {
    return <String, dynamic>{'ok': false, 'reason': 'error:$e'};
  }
}

/// 后台解密旧 JSON 文件 / 快照原文并解析（JsonStoreFile 冷启动路径）。
IcostState? decryptAndParseStateInBackground(Map<String, dynamic> args) {
  final key = args['key'] as String;
  final raw = args['raw'] as String? ?? '';
  if (raw.trim().isEmpty) return null;
  try {
    final text = DataCipher.fromKeyString(key).open(raw);
    if (text == null || text.trim().isEmpty) return null;
    return parseIcostStateText(text);
  } catch (_) {
    return null;
  }
}

/// 后台仅解密为明文（用户主动恢复某份快照 / 备份时按需调用）。
String? decryptTextInBackground(Map<String, dynamic> args) {
  final key = args['key'] as String;
  final raw = args['raw'] as String? ?? '';
  if (raw.trim().isEmpty) return null;
  try {
    return DataCipher.fromKeyString(key).open(raw);
  } catch (_) {
    return null;
  }
}

/// 后台扫描旧版本遗留的 `.bak` 与 `.daily` 元数据（只返回 id 与记录条数）。
///
/// 注意与旧版扫描的根本区别：这里**不回传任何明文**，而且路径由后台
/// isolate 自己读取（主线程只传路径字符串）。旧版把每份快照的明文都解密
/// 出来放进内存缓存，数据大 + 快照多时内存直接爆掉，而且每次冷启动都要
/// 重复做一遍。现在明文只在后台 isolate 里出现，统计完即丢弃。
Map<String, dynamic> scanLegacyBackupMetaInBackground(
    Map<String, dynamic> args) {
  final key = args['key'] as String;
  final cipher = DataCipher.fromKeyString(key);
  final items = <Map<String, dynamic>>[];
  for (final raw in (args['legacyPaths'] as List?) ?? const <dynamic>[]) {
    final m = raw as Map;
    final id = '${m['id']}';
    final path = m['path'] as String?;
    if (path == null || path.isEmpty) continue;
    var count = 0;
    try {
      final sealed = File(path).readAsStringSync();
      final plain = cipher.open(sealed);
      if (plain != null && plain.isNotEmpty) count = _countRecords(plain);
    } catch (_) {}
    items.add(<String, dynamic>{'id': id, 'count': count});
  }
  var hasBackup = false;
  var backupCount = 0;
  var backupSize = 0;
  final bakPath = args['backupPath'] as String?;
  if (bakPath != null && bakPath.isNotEmpty) {
    try {
      final sealed = File(bakPath).readAsStringSync();
      final plain = cipher.open(sealed);
      if (plain != null && plain.trim().isNotEmpty) {
        hasBackup = true;
        backupCount = _countRecords(plain);
        backupSize = plain.length;
      }
    } catch (_) {}
  }
  return <String, dynamic>{
    'items': items,
    'hasBackup': hasBackup,
    'backupCount': backupCount,
    'backupSize': backupSize,
  };
}
