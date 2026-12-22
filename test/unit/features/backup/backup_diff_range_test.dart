import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/backup/backup_diff.dart';
import 'package:youshu_app/data/models/models.dart';

Map<String, dynamic> _state({List<Map<String, dynamic>>? records}) =>
    <String, dynamic>{
      'version': 1,
      'modelSchemaVersion': 2,
      'ledger': '默认账本',
      'records': records ??
          [
            {
              'id': 'r1',
              'type': 'expense',
              'amount': 100,
              'currency': 'CNY',
              'catId': 'food',
              'accountId': 'a1',
              'ledger': '默认账本',
              'date': '2026-12-05T10:00',
              'note': '午餐',
            }
          ],
      'accounts': [
        {
          'id': 'a1',
          'name': '储蓄卡',
          'type': 'fund',
          'currency': 'CNY',
          'balance': 1000
        },
        {
          'id': 'a2',
          'name': '信用卡',
          'type': 'credit',
          'currency': 'CNY',
          'balance': 0
        }
      ],
      'categories': [
        {'id': 'food', 'name': '餐饮', 'type': 'expense'}
      ],
      'tags': <dynamic>[],
      'ledgers': [
        {'id': '默认账本', 'name': '默认账本'},
        {'id': '旅行', 'name': '旅行'},
      ],
      'settings': <String, dynamic>{},
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('P2 E1 选择性恢复按账户 / 账本过滤', () {
    test('按账户过滤只并入该账户在范围内的新账单', () async {
      final c = AppController();
      addTearDown(c.dispose);
      c.replaceState(IcostState.fromJson(_state()));
      final backup = _state(records: [
        {
          'id': 'r1',
          'type': 'expense',
          'amount': 100,
          'currency': 'CNY',
          'catId': 'food',
          'accountId': 'a1',
          'ledger': '默认账本',
          'date': '2026-12-05T10:00',
          'note': '午餐',
        },
        {
          'id': 'r2',
          'type': 'expense',
          'amount': 50,
          'currency': 'CNY',
          'catId': 'food',
          'accountId': 'a2',
          'ledger': '默认账本',
          'date': '2026-12-06T10:00',
          'note': '信用卡消费',
        },
        {
          'id': 'r3',
          'type': 'expense',
          'amount': 70,
          'currency': 'CNY',
          'catId': 'food',
          'accountId': 'a1',
          'ledger': '默认账本',
          'date': '2026-12-07T10:00',
          'note': '另一账户',
        },
      ]);
      final added = await c.backupController.mergeBackupRange(
        jsonEncode(backup),
        from: '2026-12-01',
        to: '2026-12-31',
        accountIds: {'a2'},
      );
      expect(added, 1, reason: '只并入 a2 的新账单 r2');
      expect(c.state!.records.map((r) => r.id).toList(), ['r1', 'r2']);
    });

    test('按账本过滤 + 日期范围只并入匹配账单', () async {
      final c = AppController();
      addTearDown(c.dispose);
      c.replaceState(IcostState.fromJson(_state(records: [])));
      final backup = _state(records: [
        {
          'id': 'r1',
          'type': 'expense',
          'amount': 100,
          'currency': 'CNY',
          'catId': 'food',
          'accountId': 'a1',
          'ledger': '旅行',
          'date': '2026-12-05T10:00',
          'note': '旅行午餐',
        },
        {
          'id': 'r2',
          'type': 'expense',
          'amount': 50,
          'currency': 'CNY',
          'catId': 'food',
          'accountId': 'a1',
          'ledger': '默认账本',
          'date': '2026-12-06T10:00',
          'note': '日常',
        },
        {
          'id': 'r3',
          'type': 'expense',
          'amount': 70,
          'currency': 'CNY',
          'catId': 'food',
          'accountId': 'a1',
          'ledger': '旅行',
          'date': '2026-11-20T10:00',
          'note': '范围外',
        },
      ]);
      final added = await c.backupController.mergeBackupRange(
        jsonEncode(backup),
        from: '2026-12-01',
        to: '2026-12-31',
        ledger: '旅行',
      );
      expect(added, 1);
      expect(c.state!.records.single.id, 'r1');
    });

    test('勾选偏好恢复时合并设置，但保留本机凭据与云登录态', () async {
      final currentJson = _state(records: []);
      currentJson['theme'] = 'light';
      currentJson['budget'] = {'monthly': 1000};
      currentJson['settings'] = <String, dynamic>{
        'baseCurrency': 'CNY',
        'pin': '1111',
        'cloudbase': <String, dynamic>{
          'password': 'local-pass',
          'username': 'local-user',
        },
      };

      final backupJson = _state(records: []);
      backupJson['theme'] = 'dark';
      backupJson['budget'] = {'monthly': 2000};
      backupJson['categoryBudget'] = <String, dynamic>{'food': 800};
      backupJson['settings'] = <String, dynamic>{
        'baseCurrency': 'USD',
        'weekStart': 1,
        'financeFeatureVisibility': <String, dynamic>{'debt': true},
        'pin': '9999',
        'backupPass': 'backup-pass',
        'cloudbase': <String, dynamic>{
          'password': 'remote-pass',
          'username': 'remote-user',
        },
        'webdav': <String, dynamic>{'pass': 'webdav-pass'},
      };

      final c = AppController();
      addTearDown(c.dispose);
      c.replaceState(IcostState.fromJson(currentJson));

      final added = await c.backupController.mergeBackupRange(
        jsonEncode(backupJson),
        from: '2026-12-01',
        to: '2026-12-31',
        includePreferences: true,
      );

      expect(added, 0);
      final raw = c.state!.raw;
      final settings = c.state!.settings.raw;
      expect(raw['theme'], 'dark');
      expect((raw['budget'] as Map)['monthly'], 2000);
      expect((raw['categoryBudget'] as Map)['food'], 800);
      expect(settings['baseCurrency'], 'USD');
      expect(settings['weekStart'], 1);
      expect(
        (settings['financeFeatureVisibility'] as Map)['debt'],
        isTrue,
      );

      // 凭据和本机云登录态不随选择性恢复被覆盖。
      expect(settings['pin'], '1111');
      expect(settings.containsKey('backupPass'), isFalse);
      final cloudbase = settings['cloudbase'] as Map;
      expect(cloudbase['password'], 'local-pass');
      expect(cloudbase['username'], 'local-user');
      final webdav = settings['webdav'];
      expect(webdav is Map ? webdav['pass'] : null, isNot('webdav-pass'));
    });
  });

  group('P2 E2 恢复前差异预览', () {
    test('按 id 统计新增 / 缺失 / 变更并生成摘要', () {
      final backup = _state(records: [
        {
          'id': 'r1',
          'type': 'expense',
          'amount': 120, // 金额变化
          'currency': 'CNY',
          'catId': 'food',
          'accountId': 'a1',
          'ledger': '默认账本',
          'date': '2026-12-05T10:00',
          'note': '午餐',
        },
        {
          'id': 'r2',
          'type': 'expense',
          'amount': 50,
          'currency': 'CNY',
          'catId': 'food',
          'accountId': 'a1',
          'ledger': '默认账本',
          'date': '2026-12-06T10:00',
          'note': '新账单',
        },
      ]);
      final current = _state(records: [
        {
          'id': 'r1',
          'type': 'expense',
          'amount': 100,
          'currency': 'CNY',
          'catId': 'food',
          'accountId': 'a1',
          'ledger': '默认账本',
          'date': '2026-12-05T10:00',
          'note': '午餐',
        },
        {
          'id': 'r9',
          'type': 'expense',
          'amount': 10,
          'currency': 'CNY',
          'catId': 'food',
          'accountId': 'a1',
          'ledger': '默认账本',
          'date': '2026-12-08T10:00',
          'note': '仅当前有',
        },
      ]);
      final diff = BackupDiff.compare(current, backup);
      expect(diff.addedRecords, 1, reason: 'r2 新增');
      expect(diff.removedRecords, 1, reason: 'r9 备份里没有，恢复后会丢失');
      expect(diff.changedRecords, 1, reason: 'r1 金额变化');
      expect(diff.accounts.added, isEmpty);
      expect(diff.identical, isFalse);
      expect(diff.summary, contains('新增 1'));
      expect(diff.summary, contains('缺失 1'));
      expect(diff.summary, contains('变更 1'));
      expect(diff.summary, contains('新账单'));
    });
  });
}
