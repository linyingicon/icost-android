import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Map<String, dynamic> _fixture() =>
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  late Store store;

  setUp(() {
    store = Store(IcostState.fromJson(_fixture()));
  });

  Record addPendingExpense({
    required num amount,
    required String month,
    bool pending = true,
    bool excludeFromStats = false,
    bool excludeFromBudget = false,
  }) {
    final rec = store.addRecord({
      'type': 'expense',
      'amount': amount,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'alipay',
      'date': '$month-15T19:00',
      'pendingSettlement': pending,
      'settlementExpectedAt': '$month-25',
      'settlementAccountId': 'alipay',
      'excludeFromStats': excludeFromStats,
      'excludeFromBudget': excludeFromBudget,
    });
    return store.currentLedgerRecords().firstWhere((r) => r.id == rec.id);
  }

  test('未到账的支出不计入收支统计', () {
    final before =
        store.summary(store.statRecords(store.currentLedgerRecords()));
    addPendingExpense(amount: 300, month: '2026-11');
    final after =
        store.summary(store.statRecords(store.currentLedgerRecords()));
    expect(after.expense, closeTo(before.expense, 1e-9),
        reason: '未到账支出不应计入收支统计');
  });

  test('未到账的支出不计入预算口径', () {
    final month = '2026-11';
    final before =
        store.summary(store.budgetSpendRecords(store.recordsForMonth(month)));
    addPendingExpense(amount: 300, month: month);
    final after =
        store.summary(store.budgetSpendRecords(store.recordsForMonth(month)));
    expect(after.expense, closeTo(before.expense, 1e-9), reason: '未到账支出不应计入预算');
  });

  test('到账确认后按设定恢复计入收支与预算', () {
    final month = '2026-11';
    final before =
        store.summary(store.budgetSpendRecords(store.recordsForMonth(month)));
    final rec = addPendingExpense(amount: 300, month: month);
    // 到账前不计
    expect(
        store
            .summary(store.budgetSpendRecords(store.recordsForMonth(month)))
            .expense,
        closeTo(before.expense, 1e-9));
    // 确认到账
    expect(store.confirmSettlementArrival(rec.id), isTrue);
    final after =
        store.summary(store.budgetSpendRecords(store.recordsForMonth(month)));
    expect(after.expense, closeTo(before.expense + 300, 1e-9),
        reason: '到账后应按原设定（计入）恢复统计');
  });

  test('到账后仍尊重「不计入收支」设定', () {
    final month = '2026-11';
    final before =
        store.summary(store.statRecords(store.recordsForMonth(month)));
    final rec =
        addPendingExpense(amount: 300, month: month, excludeFromStats: true);
    expect(store.confirmSettlementArrival(rec.id), isTrue);
    final after =
        store.summary(store.statRecords(store.recordsForMonth(month)));
    expect(after.expense, closeTo(before.expense, 1e-9),
        reason: '记录本身设为不计收支，到账后也不应计入');
  });

  test('未到账的转账在途不计入收支统计', () {
    final month = '2026-11';
    final before =
        store.summary(store.statRecords(store.recordsForMonth(month)));
    store.addRecord({
      'type': 'transfer',
      'amount': 400,
      'currency': 'CNY',
      'catId': 'transfer',
      'accountId': 'alipay',
      'toAccountId': 'cmb',
      'date': '$month-15T19:00',
      'pendingTransfer': true,
      'transferExpectedAt': '$month-25',
      'excludeFromStats': true,
      'excludeFromBudget': true,
    });
    final after =
        store.summary(store.statRecords(store.recordsForMonth(month)));
    expect(after.expense, closeTo(before.expense, 1e-9));
    expect(after.transfer, closeTo(before.transfer, 1e-9));
  });

  test('isUnarrived 正确识别收支延迟与转账在途', () {
    final settlement = addPendingExpense(amount: 100, month: '2026-11');
    expect(store.isUnarrived(settlement), isTrue);
    final transfer = store.addRecord({
      'type': 'transfer',
      'amount': 100,
      'currency': 'CNY',
      'catId': 'transfer',
      'accountId': 'alipay',
      'toAccountId': 'cmb',
      'date': '2026-11-15T19:00',
      'pendingTransfer': true,
      'transferExpectedAt': '2026-11-25',
    });
    final tr =
        store.currentLedgerRecords().firstWhere((r) => r.id == transfer.id);
    expect(store.isUnarrived(tr), isTrue);
    expect(store.confirmSettlementArrival(settlement.id), isTrue);
    expect(store.isUnarrived(settlement), isFalse);
  });

  test('分类预算排除未到账支出', () {
    final month = '2026-11';
    final before = store.catMonthSpend('food', month);
    addPendingExpense(amount: 300, month: month);
    expect(store.catMonthSpend('food', month), closeTo(before, 1e-9));
  });
}
