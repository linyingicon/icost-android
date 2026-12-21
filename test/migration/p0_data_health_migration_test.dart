import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/migrations/boot_migration.dart';
import 'package:youshu_app/data/data_health.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/migrations/schema.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('P0-04 数据迁移安全', () {
    test('后台启动迁移与主线程迁移共用同一规则版本，避免 v7 迁移被跳过', () {
      final result = runBootMigrations(jsonEncode(<String, dynamic>{
        'version': 1,
        'records': <dynamic>[],
        'accounts': <dynamic>[],
        'categories': <dynamic>[],
        'ledgers': [
          {'id': 'default', 'name': '默认账本'}
        ],
      }));
      final out = IcostState.fromJson(
          jsonDecode(result['state'] as String) as Map<String, dynamic>);
      expect(out.raw['ruleSchemaVersion'], kRuleSchemaVersionConst);
      expect(out.raw['ruleSchemaVersion'], 7);
      expect(result.containsKey('errors'), isTrue);
    });

    test('迁移中断/单项失败不影响其他步骤，未知字段保留，重复执行幂等', () {
      final raw = <String, dynamic>{
        'version': 1,
        'futureField': {'keep': true},
        'theme': 'dark',
        'records': [
          {'id': 'r1', 'type': 'expense', 'amount': 1, 'date': '2026-06-01'}
        ],
        'accounts': <dynamic>[],
        'categories': <dynamic>[],
        'ledgers': [
          {'id': 'default', 'name': '默认账本'}
        ],
      };
      final first = runBootMigrations(jsonEncode(raw));
      final mid = IcostState.fromJson(
          jsonDecode(first['state'] as String) as Map<String, dynamic>);
      expect(mid.raw['futureField'], {'keep': true});
      expect(mid.records.length, 1, reason: '迁移不得丢失账单');

      final second = runBootMigrations(first['state'] as String);
      final end = IcostState.fromJson(
          jsonDecode(second['state'] as String) as Map<String, dynamic>);
      expect(end.records.length, mid.records.length, reason: '重复迁移必须幂等');
      expect(end.raw['futureField'], {'keep': true});
    });

    test('启动迁移能处理不完整旧 JSON（缺字段/脏值）且不把数据转成空', () {
      final raw = <String, dynamic>{
        'records': [
          {'id': 'only-id'}
        ],
        'accounts': [
          {'id': 'a', 'type': 'fund', 'balance': 'NaN'}
        ],
      };
      final result = runBootMigrations(jsonEncode(raw));
      final out = IcostState.fromJson(
          jsonDecode(result['state'] as String) as Map<String, dynamic>);
      expect(out.records.length, 1);
      expect(out.accounts.length, 1);
      expect(out.accounts.first.balance.isFinite, isTrue);
    });

    test('数据库迁移历史记录符合 v7 能力（源码校验迁移历史表使用）', () {
      final src =
          File('lib/core/database/database_manager.dart').readAsStringSync();
      expect(src, contains('migration_history'));
      expect(src, contains('kStateStoreSchemaVersion'));
      expect(File('lib/core/database/database_version.dart').readAsStringSync(),
          contains('kStateStoreSchemaVersion = 4'));
      expect(File('lib/data/migrations/boot_migration.dart').readAsStringSync(),
          contains('kRuleSchemaVersionConst'));
    });
  });

  group('P0-10 异常数据与完整性检查', () {
    test('检测重复主键、非法金额、孤儿账户引用，但不修改数据', () {
      final raw = <String, dynamic>{
        'version': 1,
        'records': [
          {
            'id': 'dup',
            'type': 'expense',
            'amount': 10,
            'date': '2026-06-01',
            'accountId': 'a1'
          },
          {
            'id': 'dup',
            'type': 'expense',
            'amount': -5,
            'date': '2026-06-01',
            'accountId': 'missing'
          },
          {
            'id': 'r3',
            'type': 'transfer',
            'amount': 'NaN',
            'date': '2026-06-01',
            'accountId': 'a1',
            'toAccountId': 'gone'
          },
        ],
        'accounts': [
          {
            'id': 'a1',
            'name': '卡',
            'type': 'fund',
            'currency': 'CNY',
            'balance': 1
          },
          {
            'id': 'a1',
            'name': '重复卡',
            'type': 'fund',
            'currency': 'CNY',
            'balance': 1
          },
        ],
        'categories': <dynamic>[],
        'ledgers': [
          {'id': 'default', 'name': '默认账本'}
        ],
      };
      final state = IcostState.fromJson(raw);
      final countBefore = state.records.length;
      final report = DataHealthChecker.check(state);
      final codes = report.issues.map((i) => i.code).toSet();
      expect(
          codes,
          containsAll(<String>[
            'duplicate_record_ids',
            'invalid_amounts',
            'orphan_account_refs',
            'duplicate_account_ids',
          ]));
      expect(report.hasRecoverableIssues, isTrue);
      expect(state.records.length, countBefore, reason: '健康检查绝不能删除数据');
      expect(state.raw['records'], raw['records']);
      // 报告可序列化，供界面展示修复报告
      expect(jsonEncode(report.toJson()), contains('duplicate_record_ids'));
    });

    test('健康数据报告通过且未知字段 / 空数据不误报', () {
      final ok = IcostState.fromJson(<String, dynamic>{
        'version': 1,
        'futureField': 'keep',
        'records': [
          {
            'id': 'r1',
            'type': 'expense',
            'amount': 1,
            'date': '2026-06-01',
            'accountId': 'a1'
          }
        ],
        'accounts': [
          {
            'id': 'a1',
            'name': '卡',
            'type': 'fund',
            'currency': 'CNY',
            'balance': 1
          }
        ],
        'categories': <dynamic>[],
        'ledgers': [
          {'id': 'default', 'name': '默认账本'}
        ],
      });
      final report = DataHealthChecker.check(ok);
      expect(report.isHealthy, isTrue);
      expect(report.issues, isEmpty);
      expect(ok.raw['futureField'], 'keep');
    });

    test('空账本可检查（不崩溃、不自动创建数据）', () {
      final empty = IcostState.fromJson(<String, dynamic>{});
      final report = DataHealthChecker.check(empty);
      expect(report.recordCount, 0);
      expect(report.issues.map((i) => i.code), contains('missing_ledgers'));
    });
  });
}
