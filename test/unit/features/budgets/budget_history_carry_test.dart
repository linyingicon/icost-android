import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

/// 清空账本记录，保证结转测试不受示例数据里既有支出干扰。
void _clearRecords(AppController c) {
  c.store!.state.raw['records'] = <dynamic>[];
  c.store!.markRecordsChanged();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('P2 C1 预算历史', () {
    test('设置不同月份预算互不覆盖，历史可查询', () {
      final s = _c().store!;
      s.setBudgetForMonth('2026-10', 3000);
      s.setBudgetForMonth('2026-11', 4000);
      s.setBudgetForMonth('2026-12', 5000);

      expect(s.budgetForMonth('2026-10'), 3000);
      expect(s.budgetForMonth('2026-11'), 4000);
      expect(s.budgetForMonth('2026-12'), 5000);
      expect(s.budgetHistory().length, 3);
    });

    test('修改当前月预算不影响历史月份', () {
      final s = _c().store!;
      s.setBudgetForMonth('2026-10', 3000);
      s.setBudgetForMonth('2026-11', 4000);
      // 只改 11 月
      s.setBudgetForMonth('2026-11', 4500);
      expect(s.budgetForMonth('2026-10'), 3000, reason: '历史月份不被覆盖');
      expect(s.budgetForMonth('2026-11'), 4500);
    });

    test('旧数据无 history 时回退 monthly，向前兼容', () {
      final s = _c().store!;
      // 模拟旧数据：只有 monthly，没有 history
      s.state.budget.raw.remove('history');
      s.state.budget.raw['monthly'] = 2500;
      final now = DateTime.now();
      final key = '${now.year}-${now.month.toString().padLeft(2, '0')}';
      expect(s.budgetForMonth(key), 2500, reason: '当前月回退 monthly');
      expect(s.budgetForMonth('2020-01'), 0, reason: '历史月份无记录回退 0');
    });
  });

  group('P2 C2 预算结转', () {
    test('关闭结转时 carryIn 为 0', () {
      final c = _c();
      _clearRecords(c);
      final s = c.store!;
      s.setBudgetForMonth('2026-10', 3000);
      s.setBudgetForMonth('2026-11', 4000);
      expect(s.budgetCarryOver, isFalse);
      expect(s.budgetCarryIn('2026-11'), 0);
      expect(s.budgetAvailable('2026-11'), 4000);
    });

    test('开启结转：上月剩余计入下月（无支出时全额结转）', () {
      final c = _c();
      _clearRecords(c);
      final s = c.store!;
      s.setBudgetForMonth('2026-10', 3000);
      s.setBudgetForMonth('2026-11', 4000);
      s.setBudgetCarryOver(true);
      // 10 月无支出，剩余 3000 结转到 11 月
      expect(s.budgetCarryIn('2026-11'), 3000);
      expect(s.budgetAvailable('2026-11'), 7000);
    });

    test('超支时结转为负数，减少下月可用预算', () {
      final c = _c();
      _clearRecords(c);
      final s = c.store!;
      s.setBudgetForMonth('2026-10', 1000);
      s.setBudgetForMonth('2026-11', 4000);
      // 10 月支出 1500（超支 500）
      s.addRecord({
        'type': 'expense',
        'amount': 1500,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'cmb',
        'note': '超支测试',
        'date': '2026-10-15T10:00',
      });
      s.setBudgetCarryOver(true);
      expect(s.budgetCarryIn('2026-11'), closeTo(-500, 1e-6),
          reason: '超支 500 结转为负');
      expect(s.budgetAvailable('2026-11'), closeTo(3500, 1e-6));
    });

    test('跨年结转：12 月剩余结转到次年 1 月', () {
      final c = _c();
      _clearRecords(c);
      final s = c.store!;
      s.setBudgetForMonth('2025-12', 2000);
      s.setBudgetForMonth('2026-01', 3000);
      s.setBudgetCarryOver(true);
      expect(s.budgetCarryIn('2026-01'), 2000);
      expect(s.budgetAvailable('2026-01'), 5000);
    });

    test('多月链式结转：每月剩余累加到下月', () {
      final c = _c();
      _clearRecords(c);
      final s = c.store!;
      s.setBudgetForMonth('2026-09', 1000);
      s.setBudgetForMonth('2026-10', 1000);
      s.setBudgetForMonth('2026-11', 1000);
      // 9、10 月无支出，各剩 1000，链式结转到 11 月 = 2000
      s.setBudgetCarryOver(true);
      expect(s.budgetCarryIn('2026-11'), 2000);
      expect(s.budgetAvailable('2026-11'), 3000);
    });
  });
}
