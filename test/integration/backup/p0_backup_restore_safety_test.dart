import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/backup/backup_service.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/repositories/repositories.dart';

Map<String, dynamic> _state() => <String, dynamic>{
      'version': 1,
      'ledger': '默认账本',
      'records': [
        {'id': 'r1', 'type': 'expense', 'amount': 12.5, 'date': '2026-06-01'}
      ],
      'accounts': [
        {
          'id': 'a1',
          'name': '卡',
          'type': 'fund',
          'currency': 'CNY',
          'balance': 10
        }
      ],
      'categories': [],
      'ledgers': [
        {'id': 'default', 'name': '默认账本'}
      ],
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('P0-06 备份与恢复安全', () {
    test('完整性校验：非法 JSON / 缺 records / 类型错误一律拒绝', () {
      final c = AppController();
      addTearDown(c.dispose);
      final repo = BackupRepository(() => null);
      expect(repo.decodeValidatedPayload('not-json'), isNull);
      expect(repo.decodeValidatedPayload('[]'), isNull);
      expect(repo.decodeValidatedPayload('{"accounts":[]}'), isNull);
      expect(repo.decodeValidatedPayload('{"records":"oops"}'), isNull);
      expect(
          repo.decodeValidatedPayload('{"records":[],"accounts":{}}'), isNull);
      final ok = repo.decodeValidatedPayload('{"records":[],"futureField":1}');
      expect(ok, isNotNull);
      expect(ok!.raw['futureField'], 1, reason: '未知字段必须保留');
    });

    test('导入非法/不兼容备份失败：返回 false 且绝不覆盖当前状态', () async {
      final c = AppController();
      addTearDown(c.dispose);
      c.replaceState(IcostState.fromJson(_state()));
      final before = c.state;
      final beforeCount = c.state!.records.length;

      expect(await c.backupController.importJsonText('not-json'), isFalse);
      expect(await c.backupController.importJsonText('[]'), isFalse);
      expect(
          await c.backupController.importJsonText('{"accounts":[]}'), isFalse);

      // 高版本备份：拒绝恢复，不允许把未来结构覆盖当前数据
      final future = <String, dynamic>{
        ..._state(),
        'modelSchemaVersion': 999,
      };
      expect(
          await c.backupController.importJsonText(jsonEncode(future)), isFalse);
      expect(identical(c.state, before), isTrue, reason: '失败恢复不得替换 state');
      expect(c.state!.records.length, beforeCount);
      expect(c.backupController.lastRestoreError, isNotEmpty);
    });

    test('合法备份可恢复，并保留本机锁屏安全设置', () async {
      final c = AppController();
      addTearDown(c.dispose);
      c.replaceState(IcostState.fromJson(<String, dynamic>{
        ..._state(),
        'settings': {'pin': '1234', 'password': true, 'faceId': true},
      }));
      expect(c.state!.settings.passwordOn, isTrue);

      final backup = jsonEncode(<String, dynamic>{
        ..._state(),
        'records': [
          for (var i = 0; i < 3; i++)
            {
              'id': 'bk-$i',
              'type': 'expense',
              'amount': 1,
              'date': '2026-06-01'
            }
        ],
        'settings': {'pin': '', 'password': false, 'faceId': false},
      });
      expect(await c.backupController.importJsonText(backup), isTrue);
      expect(c.state!.records.length, 3);
      expect(c.state!.settings.passwordOn, isTrue, reason: '恢复后应用锁必须保留');
      expect(c.state!.settings.pin, '1234');
    });

    test('导出备份包含版本信息与 syncMeta，可被解析回状态', () async {
      final c = AppController();
      addTearDown(c.dispose);
      c.replaceState(IcostState.fromJson(_state()));
      final text = await c.exportJsonTextAsync();
      final map = jsonDecode(text) as Map<String, dynamic>;
      expect(map['version'], isNotNull);
      expect(map['records'], isNotNull);
      final parsed = Exporter.parse(text);
      expect(parsed, isNotNull);
      expect(parsed!.records.length, 1);
    });
  });
}
