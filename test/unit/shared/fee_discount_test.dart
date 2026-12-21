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

  test('优惠与手续费拆成独立账单，并计入余额、收支与预算', () {
    final c = _c();
    final s = c.store!;
    final acc = s.state.accounts.firstWhere((a) => a.type == 'fund');
    final before = s.accTotalIn(acc, s.accMain(acc));
    final month = '2026-12';

    s.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': acc.id,
      'date': '2026-12-01T10:00',
      'fee': 2,
      'discount': 10,
      'excludeFromStats': false,
      'excludeFromBudget': false,
    });

    final monthRecords = s.recordsForMonth(month);
    expect(monthRecords.where((r) => r.note == '优惠').length, 1);
    expect(monthRecords.where((r) => r.note == '手续费').length, 1);

    // 余额：支出 100 + 手续费 2 - 优惠 10 = 92
    final after = s.accTotalIn(acc, s.accMain(acc));
    expect(after, closeTo(before - 92, 0.001));

    // 收支口径：手续费计入支出，优惠计入收入
    final sum = s.summary(s.statRecords(monthRecords));
    expect(sum.expense, closeTo(102, 0.001));
    expect(sum.income, closeTo(10, 0.001));
    // 预算只看支出：100 + 手续费 2
    final budgetSum = s.summary(s.budgetSpendRecords(monthRecords));
    expect(budgetSum.expense, closeTo(102, 0.001));
  });

  test('删除主账单时优惠/手续费一起删除，余额还原', () {
    final c = _c();
    final s = c.store!;
    final acc = s.state.accounts.firstWhere((a) => a.type == 'fund');
    final before = s.accTotalIn(acc, s.accMain(acc));

    final main = s.addRecord({
      'type': 'expense',
      'amount': 50,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': acc.id,
      'date': '2026-12-01T12:00',
      'fee': 1,
      'discount': 5,
      'excludeFromStats': false,
      'excludeFromBudget': false,
    });
    expect(s.state.records.where((r) => r.companionOf == main.id).length, 2);

    s.deleteRecord(main.id);
    expect(s.state.records.where((r) => r.companionOf == main.id).length, 0);
    expect(s.accTotalIn(acc, s.accMain(acc)), closeTo(before, 0.001));
  });

  test('编辑主账单后从属账单同步重建，不重复', () {
    final c = _c();
    final s = c.store!;
    final acc = s.state.accounts.firstWhere((a) => a.type == 'fund');
    final main = s.addRecord({
      'type': 'expense',
      'amount': 30,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': acc.id,
      'date': '2026-12-01T13:00',
      'fee': 1,
      'discount': 2,
      'excludeFromStats': false,
      'excludeFromBudget': false,
    });

    s.updateRecord(main.id, {
      'type': 'expense',
      'amount': 30,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': acc.id,
      'date': '2026-12-01T13:00',
      'fee': 3,
      'discount': 0,
      'excludeFromStats': false,
      'excludeFromBudget': false,
    });

    final extras =
        s.state.records.where((r) => r.companionOf == main.id).toList();
    expect(extras.length, 1);
    expect(extras.first.note, '手续费');
    expect(extras.first.amount, 3);
  });

  test('删除手续费只删从属账单，原单保留且之后编辑不会重新生成', () {
    final c = _c();
    final s = c.store!;
    final acc = s.state.accounts.firstWhere((a) => a.type == 'fund');
    final before = s.accTotalIn(acc, s.accMain(acc));

    final main = s.addRecord({
      'type': 'expense',
      'amount': 40,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': acc.id,
      'date': '2026-12-01T14:00',
      'fee': 2,
      'discount': 0,
      'excludeFromStats': false,
      'excludeFromBudget': false,
    });
    final feeRec = s.state.records
        .firstWhere((r) => r.companionOf == main.id && r.note == '手续费');

    s.deleteRecord(feeRec.id);
    // 原单还在，从属账单只剩 0 条，余额只保留原单金额
    expect(s.state.records.any((r) => r.id == main.id), isTrue);
    expect(s.state.records.where((r) => r.companionOf == main.id).length, 0);
    expect(s.accTotalIn(acc, s.accMain(acc)), closeTo(before - 40, 0.001));

    // 再编辑原单：手续费字段已清零，不会再生成手续费账单
    s.updateRecord(main.id, {
      'type': 'expense',
      'amount': 40,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': acc.id,
      'date': '2026-12-01T14:00',
      'fee': 0,
      'discount': 0,
      'excludeFromStats': false,
      'excludeFromBudget': false,
    });
    expect(s.state.records.where((r) => r.companionOf == main.id).length, 0);
  });

  test('删除手续费从属账单后，原单手续费清零且不可恢复', () {
    final c = _c();
    final s = c.store!;
    final acc = s.state.accounts.firstWhere((a) => a.type == 'fund');
    final main = s.addRecord({
      'type': 'expense',
      'amount': 20,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': acc.id,
      'date': '2026-12-01T15:00',
      'fee': 3,
      'discount': 0,
      'excludeFromStats': false,
      'excludeFromBudget': false,
    });
    final feeRec = s.state.records
        .firstWhere((r) => r.companionOf == main.id && r.note == '手续费');
    s.deleteRecord(feeRec.id);
    expect(s.state.records.firstWhere((r) => r.id == main.id).fee,
        closeTo(0, 0.001));
    expect(s.state.records.any((r) => r.id == feeRec.id), isFalse);
  });

  test('转账的优惠与手续费同样拆成独立账单，余额只结算一次', () {
    final c = _c();
    final s = c.store!;
    final funds = s.state.accounts.where((a) => a.type == 'fund').toList();
    final from = funds.firstWhere((a) => a.currency == 'CNY');
    final to = funds.firstWhere((a) => a.currency == 'CNY' && a.id != from.id);
    final fromBefore = s.accTotalIn(from, s.accMain(from));
    final toBefore = s.accTotalIn(to, s.accMain(to));
    final month = '2026-12';
    final sumBefore = s.summary(s.statRecords(s.recordsForMonth(month)));

    final rec = s.addRecord({
      'type': 'transfer',
      'amount': 100,
      'currency': 'CNY',
      'accountId': from.id,
      'toAccountId': to.id,
      'toCurrency': 'CNY',
      'date': '2026-12-02T10:00',
      'fee': 2,
      'discount': 5,
      'feeSide': 'from',
    });

    final extras =
        s.state.records.where((r) => r.companionOf == rec.id).toList();
    expect(extras.length, 2);
    expect(extras.any((e) => e.note == '手续费'), isTrue);
    expect(extras.any((e) => e.note == '优惠'), isTrue);
    expect(extras.every((e) => e.excludeFromStats == false), isTrue);
    expect(extras.every((e) => e.excludeFromBudget == true), isTrue);

    // 转出 100 + 手续费 2 - 优惠 5，转入 +100；独立账单不再动余额
    expect(
        s.accTotalIn(from, s.accMain(from)), closeTo(fromBefore - 97, 0.001));
    expect(s.accTotalIn(to, s.accMain(to)), closeTo(toBefore + 100, 0.001));

    // 收支：手续费计支出、优惠计收入，本金不进
    final sumAfter = s.summary(s.statRecords(s.recordsForMonth(month)));
    expect(sumAfter.expense - sumBefore.expense, closeTo(2, 0.001));
    expect(sumAfter.income - sumBefore.income, closeTo(5, 0.001));
  });
}
