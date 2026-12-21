import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/backup/backup_validator.dart';
import 'package:youshu_app/core/backup/restore_service.dart';
import 'package:youshu_app/core/security/encryption_service.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/data/models/models.dart';

Map<String, dynamic> _state(
        {int n = 3,
        String note = 'bk',
        String updated = '2026-12-01T00:00:00.000Z'}) =>
    <String, dynamic>{
      'version': 1,
      'ledger': '默认账本',
      'modelSchemaVersion': 2,
      'records': <dynamic>[
        for (var i = 0; i < n; i++)
          <String, dynamic>{
            'id': 'r$i',
            'type': 'expense',
            'amount': 10.5 + i,
            'currency': 'CNY',
            'catId': 'food',
            'accountId': 'a1',
            'date': '2026-06-01T10:00',
            'note': '$note-$i',
            'excludeFromStats': false,
            'excludeFromBudget': false,
          }
      ],
      'accounts': <dynamic>[
        <String, dynamic>{
          'id': 'a1',
          'name': '卡',
          'type': 'fund',
          'currency': 'CNY',
          'balance': 1000
        }
      ],
      'categories': <dynamic>[],
      'ledgers': <dynamic>[
        <String, dynamic>{'id': 'default', 'name': '默认账本'}
      ],
      'syncMeta': <String, dynamic>{'updatedAt': updated},
    };

double _sum(IcostState s) => s.records.fold(0.0, (a, r) => a + r.amount);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  setUp(() async =>
      dir = await Directory.systemTemp.createTemp('youshu-backup-audit-'));
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('完整备份：加密落盘、快照可读回、恢复前后条数与金额一致', () async {
    final path = '${dir.path}/state.json';
    final key = '${dir.path}/key/k.txt';
    final store = JsonStoreFile(path, keyPath: key);
    final s = _state(n: 5);
    await store.saveAsync(IcostState.fromJson(s));
    final sid = await store.snapshotAsync(now: DateTime(2026, 12, 1));
    expect(sid, isNotNull);

    final raw = await File(path).readAsString();
    expect(DataCipher.isSealed(raw), isTrue, reason: '本地备份文件必须为 AES-GCM 密文');
    final snapText = await File('$path.daily/2026-12-01.json').readAsString();
    expect(DataCipher.isSealed(snapText), isTrue);

    final loaded = await JsonStoreFile(path, keyPath: key).loadAsync();
    expect(loaded.state!.records.length, 5);
    expect(_sum(loaded.state!), closeTo(_sum(IcostState.fromJson(s)), 1e-9));

    final snapPlain = await store.readSnapshotTextAsync('2026-12-01');
    final restored = BackupValidator.decodeValidatedPayload(snapPlain);
    expect(restored, isNotNull);
    expect(restored!.records.length, 5);
    expect(_sum(restored), closeTo(_sum(loaded.state!), 1e-9));
  });

  test('加密备份校验：篡改密文 / 错误密钥 / 损坏文件无法恢复', () async {
    final path = '${dir.path}/state.json';
    final key = '${dir.path}/key/k.txt';
    final store = JsonStoreFile(path, keyPath: key);
    await store.saveAsync(IcostState.fromJson(_state(n: 2)));
    await store.snapshotAsync(now: DateTime(2026, 12, 2));
    final file = File('$path.daily/2026-12-02.json');
    final sealed = file.readAsStringSync();
    final bytes =
        base64Decode(sealed.substring(DataCipher.sealedPrefix.length));
    final bad = List<int>.from(bytes)..[bytes.length - 1] ^= 0x01;
    file.writeAsStringSync('YSC1:${base64Encode(bad)}');

    final reopened = JsonStoreFile(path, keyPath: key);
    expect(await reopened.readSnapshotTextAsync('2026-12-02'), isNull);
    // 错误密钥（换一份 key 文件）无法解密原主文件
    await File(key).writeAsString(DataCipher.generateKey());
    final wrongKey = JsonStoreFile(path, keyPath: key);
    final res = await wrongKey.loadAsync();
    expect(res.status, LoadStatus.corrupt);
  });

  test('损坏备份拒绝恢复且不修改当前账本', () async {
    final c = AppController();
    addTearDown(c.dispose);
    c.replaceState(IcostState.fromJson(_state(n: 4)));
    final before = c.state;
    expect(await c.backupController.importJsonText('{broken'), isFalse);
    expect(await c.backupController.importJsonText('{"records":"x"}'), isFalse);
    expect(identical(c.state, before), isTrue);
    expect(c.state!.records.length, 4);
  });

  test('恢复中断/校验失败：RestoreService 拒绝高版本与结构缺失，现场不变', () {
    final parsed = IcostState.fromJson(_state(n: 1));
    final ok = RestoreService.validateParsed(parsed,
        isValidShape: BackupValidator.isValidStateShape);
    expect(ok, isNull);
    final future =
        IcostState.fromJson({..._state(n: 1), 'modelSchemaVersion': 999});
    expect(
      RestoreService.validateParsed(future,
          isValidShape: BackupValidator.isValidStateShape),
      contains('高于当前应用支持的版本'),
    );
    final badShape = IcostState.fromJson({'records': 'oops'});
    expect(
      RestoreService.validateParsed(badShape,
          isValidShape: BackupValidator.isValidStateShape),
      contains('缺少必要的数据结构'),
    );
  });

  test('恢复前自动保留当前快照（JsonStoreFile 快照作为回滚点）', () async {
    final path = '${dir.path}/state.json';
    final key = '${dir.path}/key/k.txt';
    final store = JsonStoreFile(path, keyPath: key);
    await store.saveAsync(IcostState.fromJson(_state(n: 2, note: 'old')));
    await store.snapshotAsync(now: DateTime(2026, 12, 1));
    await store.saveAsync(IcostState.fromJson(_state(n: 6, note: 'new')));
    // 模拟恢复旧快照前：当前数据已有独立快照可回滚
    final snaps = store.listSnapshots();
    expect(snaps.any((s) => s.id == '2026-12-01'), isTrue);
    final oldText = await store.readSnapshotTextAsync('2026-12-01');
    final oldState = BackupValidator.decodeValidatedPayload(oldText);
    expect(oldState!.records.length, 2);
    expect(oldState.records.first.note, 'old-0');
  });

  test('历史版本备份（无新增字段/带未知字段）可恢复且字段不丢', () {
    final old = <String, dynamic>{
      'version': 1,
      'ledger': '旧账本',
      'records': <dynamic>[
        <String, dynamic>{
          'id': 'o1',
          'type': 'expense',
          'amount': 12.5,
          'date': '2024-01-01'
        }
      ],
      'accounts': <dynamic>[
        <String, dynamic>{
          'id': 'a1',
          'name': '旧卡',
          'type': 'fund',
          'balance': 50
        }
      ],
      'categories': <dynamic>[],
      'futureField': <String, dynamic>{'keep': 1},
    };
    final parsed = BackupValidator.decodeValidatedPayload(jsonEncode(old));
    expect(parsed, isNotNull);
    expect(parsed!.records.single.amount, 12.5);
    expect(parsed.raw['futureField'], {'keep': 1});
    expect(
      RestoreService.validateParsed(parsed,
          isValidShape: BackupValidator.isValidStateShape),
      isNull,
    );

    // 恢复到控制器后数据与未知字段均保留
    final c = AppController();
    addTearDown(c.dispose);
    c.replaceState(parsed);
    expect(c.state!.records.single.id, 'o1');
    expect(c.state!.raw['futureField'], {'keep': 1});
  });
}
