import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

AppController _c() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  group('系统账单不计入 RC 积分计算', () {
    test('手动改余额（余额调整，expense 方向）挂在信用卡上不产生积分', () {
      final s = _c().store!;
      // 明确把 pulse 设为 RC 来源账户，确保任何信用卡支出都会被算分
      s.updateAccount('rc', {
        'rcSourceAccountIds': ['pulse']
      });

      // 减少信用卡余额 → 生成 expense 方向的「余额调整」账单。
      // 底层欠款是负数，diff<0 对应 expense。
      final adj = s.addBalanceAdjustment(s.account('pulse')!, 'HKD', -1000);
      expect(adj, isNotNull);
      expect(adj!.raw['type'], 'expense');
      expect(adj.raw['note'], '余额调整');

      // 回归：此前 addRecord 无条件 _applyRcPoints，导致余额调整被算进积分
      expect(adj.raw['rcAccountId'], isNull, reason: '余额调整是余额流水，不应挂 RC 积分账户');
      expect((adj.raw['rcPoints'] as num?) ?? 0, 0, reason: '余额调整不应产生 RC 积分');
    });

    test('余额调整 income 方向同样不产生积分', () {
      final s = _c().store!;
      s.updateAccount('rc', {
        'rcSourceAccountIds': ['pulse']
      });
      final adj = s.addBalanceAdjustment(s.account('pulse')!, 'HKD', 500);
      expect(adj, isNotNull);
      expect(adj!.raw['type'], 'income');
      expect(adj.raw['rcAccountId'], isNull);
      expect((adj.raw['rcPoints'] as num?) ?? 0, 0);
    });

    test('账户创建流水（expense 方向）不产生积分', () {
      final s = _c().store!;
      s.updateAccount('rc', {
        'rcSourceAccountIds': ['pulse']
      });
      // 直接构造一条「账户创建」账单，走 addRecord 路径
      final opening = s.addRecord({
        'type': 'expense',
        'amount': 2000,
        'currency': 'HKD',
        'catId': '',
        'accountId': 'pulse',
        'note': '账户创建',
        'excludeFromStats': true,
        'excludeFromBudget': true,
      });
      expect(opening.raw['rcAccountId'], isNull,
          reason: '账户创建是余额流水，不应挂 RC 积分账户');
      expect((opening.raw['rcPoints'] as num?) ?? 0, 0);
    });

    test('正常信用卡消费仍然计入积分（防止误伤）', () {
      final s = _c().store!;
      s.updateAccount('rc', {
        'rcSourceAccountIds': ['pulse']
      });
      final spend = s.addRecord({
        'type': 'expense',
        'amount': 500,
        'currency': 'HKD',
        'catId': 'dining',
        'accountId': 'pulse',
        'note': '晚餐',
      });
      expect(spend.raw['rcAccountId'], 'rc', reason: '真实消费仍应计分');
      expect((spend.raw['rcPostPoints'] as num?) ?? 0, greaterThan(0));
    });

    test('迁移会清掉历史误算到系统账单上的积分字段', () {
      final c = _c();
      final s = c.store!;
      // 模拟历史数据：一条被误算积分的「余额调整」账单（直接写 raw）
      final raw = <String, dynamic>{
        'id': 'legacy-adj',
        'type': 'expense',
        'amount': 1000,
        'currency': 'HKD',
        'catId': '',
        'accountId': 'pulse',
        'note': '余额调整',
        'rcAccountId': 'rc',
        'rcPoints': 4.0,
        'rcPostPoints': 4.0,
        'rcStatus': 'pending',
      };
      (s.state.raw['records'] as List).insert(0, raw);

      s.normalizeRulesToCurrent();

      final after = s.records.firstWhere((r) => r.id == 'legacy-adj');
      expect(after.raw.containsKey('rcAccountId'), isFalse,
          reason: '迁移应清掉系统账单上误算的 rcAccountId');
      expect(after.raw.containsKey('rcPoints'), isFalse);
    });

    test('来源账户配置重算不会给历史余额调整补算积分', () {
      final s = _c().store!;
      // 先记一条余额调整（此时 pulse 已被默认卡名识别为 RC 来源）
      final adj = s.addBalanceAdjustment(s.account('pulse')!, 'HKD', -1000)!;
      // 再改来源账户配置，触发 recomputeRcForSourceAccounts 全量重算
      s.updateAccount('rc', {
        'rcSourceAccountIds': ['pulse']
      });
      final after = s.records.firstWhere((r) => r.id == adj.id);
      expect(after.raw['rcAccountId'], isNull, reason: '重算也不能把余额调整变成积分账单');
      expect((after.raw['rcPoints'] as num?) ?? 0, 0);
    });
  });
}
