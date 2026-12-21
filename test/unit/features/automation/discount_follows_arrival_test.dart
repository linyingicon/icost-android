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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('转账延迟到账：8.8 优惠从属账单跟随主单，到账前不计收支/预算，到账后恢复', () {
    final c = _c();
    final s = c.store!;
    final from = s.state.accounts.firstWhere((a) => a.id == 'pulse');
    final to = s.state.accounts.firstWhere((a) => a.id == 'cmb');
    final month = '2026-12';

    // 20 元转账，转入 to，设延迟到账，带 8.8 优惠
    final main = s.addRecord({
      'type': 'transfer',
      'amount': 20,
      'currency': 'CNY',
      'catId': 'transfer',
      'accountId': from.id,
      'toAccountId': to.id,
      'date': '2026-12-07T11:47',
      'discount': 8.8,
      'pendingTransfer': true,
      'transferExpectedAt': '2026-12-09',
      'excludeFromStats': true,
      'excludeFromBudget': true,
    });

    final discount = s.state.records
        .firstWhere((r) => r.companionOf == main.id && r.isDiscount);
    expect(discount.amount, closeTo(8.8, 1e-9));
    expect('${discount.raw['noBalance']}', 'true', reason: '转账优惠不直接动余额');
    // 主单未到账：优惠账单也被视为未到账
    expect(s.isUnarrived(discount), isTrue);

    // 到账前：优惠 8.8 不计入收入，预算支出也不含它
    var monthRecs = s.recordsForMonth(month);
    var sum = s.summary(s.statRecords(monthRecs));
    final incomeBefore = sum.income;
    final discountInStatsBefore =
        s.statRecords(monthRecs).any((r) => r.id == discount.id);
    expect(discountInStatsBefore, isFalse, reason: '主单未到账时优惠不计入收支统计');
    expect(s.budgetSpendRecords(monthRecs).any((r) => r.id == discount.id),
        isFalse);

    // 主单全部到账
    expect(s.confirmTransferArrival(main.id), isTrue);
    final updatedMain = s.state.records.firstWhere((r) => r.id == main.id);
    expect(updatedMain.pendingTransfer, isFalse);

    // 到账后：优惠恢复计入收入
    final updatedDiscount =
        s.state.records.firstWhere((r) => r.id == discount.id);
    expect(s.isUnarrived(updatedDiscount), isFalse);
    monthRecs = s.recordsForMonth(month);
    expect(s.statRecords(monthRecs).any((r) => r.id == discount.id), isTrue,
        reason: '主单到账后优惠应恢复计入收支统计');
    sum = s.summary(s.statRecords(monthRecs));
    expect(sum.income, closeTo(incomeBefore + 8.8, 0.001));
  });

  test('收支延迟到账：优惠也从属跟随，到账前不计统计', () {
    final c = _c();
    final s = c.store!;
    final acc = s.state.accounts.firstWhere((a) => a.type == 'fund');
    final month = '2026-12';

    final main = s.addRecord({
      'type': 'expense',
      'amount': 20,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': acc.id,
      'date': '2026-12-07T12:00',
      'discount': 8.8,
      'pendingSettlement': true,
      'settlementExpectedAt': '2026-12-09',
      'excludeFromStats': false,
      'excludeFromBudget': false,
    });
    // 收支延迟到账通过 settlementExpectedAt 自动置位
    final updatedMain = s.state.records.firstWhere((r) => r.id == main.id);
    expect(updatedMain.pendingSettlement, isTrue);

    final discount = s.state.records
        .firstWhere((r) => r.companionOf == main.id && r.isDiscount);
    expect(s.isUnarrived(discount), isTrue);
    final monthRecs = s.recordsForMonth(month);
    expect(s.statRecords(monthRecs).any((r) => r.id == discount.id), isFalse);

    // 全部到账
    expect(s.confirmSettlementArrival(main.id), isTrue);
    expect(
        s.isUnarrived(s.state.records.firstWhere((r) => r.id == discount.id)),
        isFalse);
    expect(
        s.statRecords(s.recordsForMonth(month)).any((r) => r.id == discount.id),
        isTrue);
  });
}
