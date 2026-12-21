import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/migrations/boot_migration.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/isolate/isolate_manager.dart';
import 'package:youshu_app/core/security/encryption_service.dart';

/// 启动卡死的根因修复回归：
/// 旧数据变大后，AES-GCM 加解密、SHA-256、jsonEncode/Decode、以及启动时
/// 预解密全部快照都可能在主线程同步执行，直接堵死事件循环（看门狗与
/// 「跳过加载」按钮全部失灵）。这里验证新的后台任务函数正确、可往返、
/// 且元数据扫描不再回传明文。
void main() {
  final key = base64Encode(List<int>.generate(32, (i) => i + 11));
  late DataCipher cipher;

  setUp(() => cipher = DataCipher.fromKeyString(key));

  IcostState stateWith(int records) => IcostState.fromJson(<String, dynamic>{
        'version': 1,
        'ledger': '默认账本',
        'records': <dynamic>[
          for (var i = 0; i < records; i++)
            <String, dynamic>{
              'id': 'r$i',
              'type': 'expense',
              'amount': i + 1.5,
              'date': '2026-01-01',
            },
        ],
        'syncMeta': <String, dynamic>{'updatedAt': '2026-01-01T00:00:00Z'},
      });

  test('编码 + 加密后台任务：密文可还原且哈希/指纹一致', () {
    final st = stateWith(3);
    final out = encodeAndSealStateInBackground(<String, dynamic>{
      'key': key,
      'data': st.toJson(),
    });
    final plain = out['plain'] as String;
    final sealed = out['sealed'] as String;
    expect(jsonDecode(plain)['records'].length, 3);
    expect(DataCipher.isSealed(sealed), isTrue);
    expect(cipher.open(sealed), plain);
    expect((out['hash'] as String).length, 64);
    expect((out['fingerprint'] as String).length, 64);

    // 指纹忽略 syncMeta.updatedAt，业务数据相同则一致
    final other = encodeAndSealStateInBackground(<String, dynamic>{
      'key': key,
      'data': <String, dynamic>{
        ...st.toJson(),
        'syncMeta': <String, dynamic>{'updatedAt': '2026-12-31T00:00:00Z'},
      },
    });
    expect(other['fingerprint'], out['fingerprint']);
    expect(other['plain'], isNot(plain), reason: '同步时间戳不同，明文会变化');
  });

  test('解密 + 校验 + 解析后台任务：正常往返，坏哈希/坏密钥返回失败', () {
    final out = encodeAndSealStateInBackground(<String, dynamic>{
      'key': key,
      'data': stateWith(2).toJson(),
    });
    final ok = decodeAndParseSealedStateInBackground(<String, dynamic>{
      'key': key,
      'sealed': out['sealed'],
      'hash': out['hash'],
    });
    expect(ok['ok'], isTrue);
    expect((ok['state'] as IcostState).records.length, 2);
    expect(ok['plain'], out['plain']);

    final badHash = decodeAndParseSealedStateInBackground(<String, dynamic>{
      'key': key,
      'sealed': out['sealed'],
      'hash': 'deadbeef',
    });
    expect(badHash['ok'], isFalse);
    expect(badHash['reason'], 'hash');

    final wrongKey = decodeAndParseSealedStateInBackground(<String, dynamic>{
      'key': base64Encode(List<int>.filled(32, 1)),
      'sealed': out['sealed'],
      'hash': out['hash'],
    });
    expect(wrongKey['ok'], isFalse);
  });

  test('旧 JSON 后台解密解析任务：往返正确，坏数据返回 null', () {
    final raw = cipher.seal(jsonEncode(stateWith(4).toJson()));
    final st = decryptAndParseStateInBackground(<String, dynamic>{
      'key': key,
      'raw': raw,
    });
    expect(st, isNotNull);
    expect(st!.records.length, 4);
    expect(
        decryptAndParseStateInBackground(
            <String, dynamic>{'key': key, 'raw': 'YSC1:broken'}),
        isNull);
    expect(
        decryptAndParseStateInBackground(
            <String, dynamic>{'key': key, 'raw': ''}),
        isNull);
    expect(decryptTextInBackground(<String, dynamic>{'key': key, 'raw': raw}),
        isNotNull);
  });

  test('迁移入口直接传/回状态对象，结果与原字符串入口一致', () {
    final raw = jsonEncode(stateWith(2).toJson());
    final fromText = runBootMigrations(raw);
    final fromMap = runBootMigrationsEntry(stateWith(2).toJson());
    expect(fromMap['state'], isA<IcostState>());
    final stText = IcostState.fromJson(
        Map<String, dynamic>.from(jsonDecode(fromText['state'] as String)));
    final stMap = fromMap['state'] as IcostState;
    expect(stMap.raw['ruleSchemaVersion'], stText.raw['ruleSchemaVersion']);
    expect(stMap.raw['categoryIconsLinearized'],
        stText.raw['categoryIconsLinearized']);
    expect(fromMap['generated'], fromText['generated']);
  });

  test('旧版快照元数据后台扫描：只回传 id/条数，不含明文', () async {
    final dir = await Directory.systemTemp.createTemp('youshu-meta-');
    try {
      final daily = Directory('${dir.path}/state.json.daily');
      await daily.create(recursive: true);
      await File('${daily.path}/2026-12-01.json')
          .writeAsString(cipher.seal(jsonEncode(stateWith(1).toJson())));
      await File('${daily.path}/2026-12-02.json')
          .writeAsString(cipher.seal(jsonEncode(stateWith(3).toJson())));
      final bakPath = '${dir.path}/state.json.bak';
      await File(bakPath)
          .writeAsString(cipher.seal(jsonEncode(stateWith(5).toJson())));
      final scanned = scanLegacyBackupMetaInBackground(<String, dynamic>{
        'key': key,
        'legacyPaths': [
          {'id': '2026-12-01', 'path': '${daily.path}/2026-12-01.json'},
          {'id': '2026-12-02', 'path': '${daily.path}/2026-12-02.json'},
        ],
        'backupPath': bakPath,
      });
      final items = scanned['items'] as List;
      expect(items.length, 2);
      for (final raw in items) {
        final m = raw as Map;
        expect(m.keys.toSet(), {'id', 'count'});
      }
      expect((items.first as Map)['count'], 1);
      expect((items.last as Map)['count'], 3);
      expect(scanned['hasBackup'], isTrue);
      expect(scanned['backupCount'], 5);
      expect(scanned['backupSize'], greaterThan(0));
    } finally {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  });
}
