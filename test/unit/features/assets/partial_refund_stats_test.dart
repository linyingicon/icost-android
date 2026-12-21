import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Store _storeNoRecords() {
  final d = jsonDecode(File('test/fixtures/state.json').readAsStringSync())
      as Map<String, dynamic>;
  d['records'] = <Map<String, dynamic>>[];
  return Store(IcostState.fromJson(d));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('部分退款按净额计入收支、预算与分类统计', () {
    final s = _storeNoRecords();
    final r = s.addRecord({
      'type': 'expense',
      'amount': 1000,
      'currency': 'CNY',
      'accountId': 'cmb',
      'catId': 'food',
      'date': '2026-12-01T10:00',
      'excludeFromStats': false,
      'excludeFromBudget': false,
    });
    final refund = s.settleRefund(r.id, amount: 300)!;
    expect(refund, isNotNull);
    expect(r.refundArrivedAmount, closeTo(300, 1e-9));

    final sum = s.summary([r, refund]);
    expect(sum.expense, closeTo(700, 1e-9));
    expect(sum.income, closeTo(0, 1e-9), reason: '退款收入应与原单净额抵消，不能再算收入');

    final budget = s.summary(s.budgetSpendRecords([r, refund]));
    expect(budget.expense, closeTo(700, 1e-9));

    expect(s.catMonthSpend('food', '2026-12'), closeTo(700, 1e-9));
    final slices = s.categoryBreakdown('2026-12');
    expect(slices.fold<double>(0, (a, e) => a + e.amount), closeTo(700, 1e-9));
  });

  test('退满后整笔排除，收支回到 0 且不把退款算收入', () {
    final s = _storeNoRecords();
    final r = s.addRecord({
      'type': 'expense',
      'amount': 500,
      'currency': 'CNY',
      'accountId': 'cmb',
      'catId': 'food',
      'date': '2026-12-01T10:00',
    });
    final refund = s.settleRefund(r.id)!;
    expect(r.refunded, isTrue);
    final sum = s.summary([r, refund]);
    expect(sum.expense, 0);
    expect(sum.income, 0);
  });
}
