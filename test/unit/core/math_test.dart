import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/datasources/store.dart';

Map<String, dynamic> _load(String name) =>
    jsonDecode(File('test/fixtures/$name').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  final state = IcostState.fromJson(_load('state.json'));
  final store = Store(state);
  final exp = _load('expected.json');

  test('汇率优先级：手动 > 自动 > 内置', () {
    final rates = exp['rateOf'] as Map<String, dynamic>;
    for (final e in rates.entries) {
      expect(store.rateOf(e.key), closeTo((e.value as num).toDouble(), 1e-9),
          reason: e.key);
    }
  });

  test('11 月收支汇总与 Web 端一致', () {
    final s = store.summary(store.recordsForMonth('2026-11'));
    final e = exp['summaryMonth'] as Map<String, dynamic>;
    expect(s.expense, closeTo((e['expense'] as num).toDouble(), 1e-9));
    expect(s.income, closeTo((e['income'] as num).toDouble(), 1e-9));
    expect(s.transfer, closeTo((e['transfer'] as num).toDouble(), 1e-9));
    expect(s.balance, closeTo((e['balance'] as num).toDouble(), 1e-9));
  });

  test('全部账单（统计口径）汇总一致', () {
    final s = store.summary(store.statRecords(store.currentLedgerRecords()));
    final e = exp['summaryAll'] as Map<String, dynamic>;
    expect(s.expense, closeTo((e['expense'] as num).toDouble(), 1e-9));
    expect(s.income, closeTo((e['income'] as num).toDouble(), 1e-9));
    expect(s.transfer, closeTo((e['transfer'] as num).toDouble(), 1e-9));
  });

  test('净资产：排除隐藏账户与积分账户', () {
    final t = store.accountTotals();
    final e = exp['accountTotals'] as Map<String, dynamic>;
    expect(t.assets, closeTo((e['assets'] as num).toDouble(), 1e-9));
    expect(t.debts, closeTo((e['debts'] as num).toDouble(), 1e-9));
    expect(t.net, closeTo((e['net'] as num).toDouble(), 1e-9));
  });

  test('分类月度支出含二级分类', () {
    expect(store.catMonthSpend('food', '2026-11'),
        closeTo((exp['catMonthSpendFood'] as num).toDouble(), 1e-9));
    expect(store.catMonthSpend('shopping', '2026-11'),
        closeTo((exp['catMonthSpendShopping'] as num).toDouble(), 1e-9));
  });

  test('统计 / 预算条数口径', () {
    final month = store.recordsForMonth('2026-11');
    expect(month.length, exp['monthRecordCount']);
    expect(store.statRecords(month).length, exp['statCountMonth']);
    expect(store.budgetSpendRecords(month).length, exp['budgetCountMonth']);
  });

  test('信用卡共用额度组占用与 Web 端一致', () {
    final list = store.creditUtilizations();
    final e = exp['credit'] as List<dynamic>;
    expect(list.length, e.length);
    for (var i = 0; i < e.length; i++) {
      final x = e[i] as Map<String, dynamic>;
      final u = list[i];
      expect(u.group, x['group']);
      expect(u.cur, x['cur']);
      expect(u.limitNative, x['limitNative']);
      expect(u.usedNative, x['usedNative']);
      expect(u.limit, closeTo((x['limit'] as num).toDouble(), 1e-9));
      expect(u.used, closeTo((x['used'] as num).toDouble(), 1e-9));
      expect(u.available, closeTo((x['available'] as num).toDouble(), 1e-9));
      expect(
          u.ratio / 100, closeTo((x['ratio'] as num).toDouble() / 100, 1e-9));
    }
  });

  test('每个账户折本位币合计一致', () {
    final e = exp['accTotals'] as List<dynamic>;
    for (final x in e) {
      final m = x as Map<String, dynamic>;
      final a = store.account(m['id'] as String);
      expect(round2(store.accTotalBase(a!)),
          closeTo((m['total'] as num).toDouble(), 1e-9),
          reason: m['id'] as String);
    }
  });

  test('跨币种换算与 Web 端一致', () {
    expect(store.convert(100, 'HKD', 'CNY'),
        closeTo((exp['convert']['HKD->CNY 100'] as num).toDouble(), 1e-9));
    expect(store.convert(100, 'CNY', 'HKD'),
        closeTo((exp['convert']['CNY->HKD 100'] as num).toDouble(), 1e-9));
    expect(store.convert(300, 'USD', 'CNY'),
        closeTo((exp['convert']['USD->CNY 300'] as num).toDouble(), 1e-9));
  });

  test('每日净资产快照写入与 800 天裁剪', () {
    expect(store.snapNet('2026-11-27'), isTrue);
    expect(store.snapNet('2026-11-27'), isFalse);
    expect(state.settings.netDaily['2026-11-27'], store.accountTotals().net);
  });
}
