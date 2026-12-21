import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/backup/backup_cipher.dart';
import 'package:youshu_app/core/backup/backup_service.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/models/models.dart';

Map<String, dynamic> _state({
  int n = 3,
  String note = 'bk',
  String updated = '2026-12-01T00:00:00.000Z',
}) =>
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BackupCipher（YSBK1）', () {
    test('密码加密往返、密文不含明文、随机盐/nonce 每次不同', () {
      const plain = '{"records":[{"id":"r1","note":"午餐机密备注"}]}';
      final c1 = BackupCipher.seal(plain, 'pass-123');
      final c2 = BackupCipher.seal(plain, 'pass-123');
      expect(c1.startsWith('YSBK1:'), isTrue);
      expect(c1.contains('午餐机密备注'), isFalse);
      expect(c1.contains('records'), isFalse);
      expect(c1, isNot(c2));
      expect(BackupCipher.open(c1, 'pass-123'), plain);
      expect(BackupCipher.open(c2, 'pass-123'), plain);
    });

    test('错误密码 / 篡改密文 / 截断 / 非加密文本均返回 null', () {
      final sealed = BackupCipher.seal('{"records":[]}', 'right');
      expect(BackupCipher.open(sealed, 'wrong'), isNull);
      final raw = sealed.substring(BackupCipher.prefix.length);
      final bytes = base64Decode(raw);
      final tampered = List<int>.from(bytes)..[bytes.length - 1] ^= 0x01;
      expect(BackupCipher.open('YSBK1:${base64Encode(tampered)}', 'right'),
          isNull);
      expect(
          BackupCipher.open(
              'YSBK1:${base64Encode(bytes.sublist(0, 20))}', 'right'),
          isNull);
      expect(BackupCipher.open('{"records":[]}', 'right'), isNull);
    });
  });

  test('导出剥离本机备份密码与锁屏凭据，备份包不含密码', () {
    final c = AppController();
    addTearDown(c.dispose);
    c.replaceState(IcostState.fromJson(_state()));
    c.store!.state.settings.raw['pin'] = '1234';
    c.store!.state.settings.raw['password'] = true;
    c.store!.setBackupPassword('my-backup-secret');
    final text = Exporter.json(c.state!);
    expect(text.contains('my-backup-secret'), isFalse);
    expect(text.contains('"backupPass": ""'), isTrue);
    expect(text.contains('1234'), isFalse);
  });

  test('开启备份密码：导出为 YSBK1 密文，导入需正确密码且不覆盖原数据', () async {
    final c = AppController();
    addTearDown(c.dispose);
    c.replaceState(IcostState.fromJson(_state(n: 4, note: 'secret')));
    c.store!.setBackupPassword('pw-1');
    final exported = await c.exportJsonTextAsync();
    expect(BackupCipher.isEncrypted(exported), isTrue);
    expect(exported.contains('secret-0'), isFalse);

    // 错误密码：拒绝导入，本机数据不变
    final before = c.state;
    final bad =
        await c.backupController.importJsonText(exported, password: 'wrong');
    expect(bad, isFalse);
    expect(identical(c.state, before), isTrue);
    expect(c.backupController.lastRestoreError, contains('密码错误'));

    // 本机保存了正确密码：不传 password 也能导入
    final ok = await c.backupController.importJsonText(exported);
    expect(ok, isTrue);
    expect(c.state!.records.length, 4);
    expect(c.state!.records.first.note, 'secret-0');
    // 恢复后本机备份密码保留（keepSecurity）
    expect(c.store!.backupPassword(), 'pw-1');
  });

  test('单独指定导出密码；明文 JSON 备份在有密码时仍可导入', () async {
    final c = AppController();
    addTearDown(c.dispose);
    c.replaceState(IcostState.fromJson(_state(n: 2, note: 'plain')));
    final json = await c.exportJsonTextAsync(password: 'one-off');
    expect(BackupCipher.isEncrypted(json), isTrue);
    expect(await Exporter.decodeAsync(json, password: 'one-off'), isNotNull);
    expect(await Exporter.decodeAsync(json, password: 'bad'), isNull);

    // 开启本机密码后，导入旧版明文 JSON 仍然兼容
    c.store!.setBackupPassword('local-pw');
    final legacyPlain = Exporter.json(c.state!);
    final legacy = await c.backupController.importJsonText(legacyPlain);
    expect(legacy, isTrue);
    expect(c.state!.records.length, 2);
  });

  test('云同步自动拉取：加密备份用本机密码解密；无密码则跳过不覆盖本机', () async {
    final c = AppController();
    addTearDown(c.dispose);
    c.replaceState(IcostState.fromJson(
        _state(n: 2, note: 'local', updated: '2026-12-01T00:00:00.000Z')));
    final remoteRaw =
        _state(n: 5, note: 'remote', updated: '2026-12-02T00:00:00.000Z');
    final remotePlain = Exporter.json(IcostState.fromJson(remoteRaw));
    final remoteSealed = BackupCipher.seal(remotePlain, 'cloud-pw');

    // 没设置密码：无法解密，不覆盖本机
    final skipped = await c.applyRemoteIfNewer(remoteSealed, channel: 'test');
    expect(skipped, isFalse);
    expect(c.state!.records.length, 2);

    // 设置相同密码后可解密并覆盖，且本地备份密码保留
    c.store!.setBackupPassword('cloud-pw');
    final pulled = await c.applyRemoteIfNewer(remoteSealed, channel: 'test');
    expect(pulled, isTrue);
    expect(c.state!.records.length, 5);
    expect(c.state!.records.first.note, 'remote-0');
    expect(c.store!.backupPassword(), 'cloud-pw');
  });
}
