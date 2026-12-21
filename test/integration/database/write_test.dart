import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/datasources/store.dart';

Map<String, dynamic> _fixture() =>
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  late Store store;

  setUp(() {
    store = Store(IcostState.fromJson(_fixture()));
  });

  test('记一笔支出：扣账户余额、进当月统计与分类支出', () {
    final before = store.account('alipay')!.subs.first.balance;
    final rec = store.addRecord({
      'type': 'expense',
      'amount': 66.6,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'alipay',
      'note': '晚饭',
      'date': '2026-11-27T19:00',
    });
    expect(rec.type, 'expense');
    expect(rec.amount, 66.6);
    expect(store.account('alipay')!.subs.first.balance,
        closeTo(before - 66.6, 1e-9));
    final month = store.summary(store.recordsForMonth('2026-11'));
    expect(month.expense, closeTo(4156.36 + 66.6, 1e-9));
    expect(store.catMonthSpend('food', '2026-11'), closeTo(650.5 + 66.6, 1e-9));
  });

  test('记一笔收入：入账账户余额增加', () {
    final before = store.account('cmb')!.subs.first.balance;
    store.addRecord({
      'type': 'income',
      'amount': 200,
      'currency': 'CNY',
      'catId': 'bonus',
      'accountId': 'cmb',
      'note': '红包',
      'date': '2026-11-27T19:00',
    });
    expect(
        store.account('cmb')!.subs.first.balance, closeTo(before + 200, 1e-9));
  });

  test('转账默认不计收支，转出扣减、转入按汇率到账', () {
    final from = store.account('cmb')!.subs.first.balance;
    final toBefore =
        store.account('hsbc')!.subs.firstWhere((s) => s.code == 'HKD').balance;
    final rec = store.addRecord({
      'type': 'transfer',
      'amount': 1000,
      'fee': 10,
      'currency': 'CNY',
      'accountId': 'cmb',
      'toAccountId': 'hsbc',
      'toCurrency': 'HKD',
      'note': '汇款',
      'date': '2026-11-27T19:00',
    });
    expect(rec.excludeFromStats, isTrue);
    expect(
        store.account('cmb')!.subs.first.balance, closeTo(from - 1000, 1e-9));
    final net = 1000 - 10;
    expect(
        rec.toAmount, closeTo(round2(store.convert(net, 'CNY', 'HKD')), 1e-9));
    expect(
        store.account('hsbc')!.subs.firstWhere((s) => s.code == 'HKD').balance,
        closeTo(toBefore + (rec.toAmount!), 1e-9));
    final s = store.summary(store.recordsForMonth('2026-11'));
    expect(s.expense, closeTo(4156.36 + 10, 1e-9),
        reason: '转账本金不进支出，只有 10 元手续费进');
  });

  test('转账手续费/优惠记入转出卡：转出多扣手续费、少扣优惠，转入收原金额', () {
    final from = store.account('cmb')!.subs.first.balance;
    final toBefore =
        store.account('hsbc')!.subs.firstWhere((s) => s.code == 'HKD').balance;
    final rec = store.addRecord({
      'type': 'transfer',
      'amount': 1000,
      'fee': 10,
      'discount': 5,
      'feeSide': 'from',
      'currency': 'CNY',
      'accountId': 'cmb',
      'toAccountId': 'hsbc',
      'toCurrency': 'HKD',
      'date': '2026-11-27T19:00',
    });
    expect(store.account('cmb')!.subs.first.balance, closeTo(from - 1005, 1e-9),
        reason: '转出卡：1000 + 手续费 10 - 优惠 5');
    final expectTo = round2(store.convert(1000, 'CNY', 'HKD'));
    expect(rec.raw['toAmount'], closeTo(expectTo, 1e-9));
    expect(
        store.account('hsbc')!.subs.firstWhere((s) => s.code == 'HKD').balance,
        closeTo(toBefore + expectTo, 1e-9));
  });

  test('转账手续费/优惠记入转入卡：转出只扣本金，到账少收手续费、多收优惠', () {
    final from = store.account('cmb')!.subs.first.balance;
    final rec = store.addRecord({
      'type': 'transfer',
      'amount': 1000,
      'fee': 10,
      'discount': 5,
      'feeSide': 'to',
      'currency': 'CNY',
      'accountId': 'cmb',
      'toAccountId': 'hsbc',
      'toCurrency': 'HKD',
      'date': '2026-11-27T19:00',
    });
    expect(
        store.account('cmb')!.subs.first.balance, closeTo(from - 1000, 1e-9));
    expect(rec.raw['toAmount'],
        closeTo(round2(store.convert(995, 'CNY', 'HKD')), 1e-9));
  });

  test('退款生成关联收入并抵消原单', () {
    final target = store.state.records.firstWhere((r) => r.id == 'r002');
    final income = store.refundRecord('r002');
    expect(income, isNotNull);
    expect(income!.catId, 'refund');
    expect(income.linkId, 'r002');
    expect(target.refunded, isTrue);
    // 18 元原单 + 18 元退款收入互相抵消，统计支出回到 4156.36 - 18
    final s = store.summary(store.recordsForMonth('2026-11'));
    expect(s.expense, closeTo(4156.36 - 18, 1e-9));
    store.cancelRefund('r002');
    expect(
        store.state.records
            .any((r) => r.catId == 'refund' && r.linkId == 'r002'),
        isFalse);
    expect(store.state.records.firstWhere((r) => r.id == 'r002').refunded,
        isFalse);
  });

  test('单币种账户（无 subs 字段）记账后余额同步增减', () {
    final acc = store.addAccount({
      'name': '测试储蓄卡',
      'type': 'fund',
      'currency': 'CNY',
      'balance': 1000,
    });
    expect(acc.raw['subs'], isNull, reason: '常规单币种账户不写 subs');
    store.addRecord({
      'type': 'expense',
      'amount': 120.5,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': acc.id,
      'date': '2026-11-27T19:00',
    });
    expect(store.account(acc.id)!.balance, closeTo(879.5, 1e-9));
    expect(
        store.accTotalIn(store.account(acc.id)!, 'CNY'), closeTo(879.5, 1e-9));
  });

  test('余额调整生成不计收支/预算的账单并修正余额', () {
    final acc = store.addAccount({
      'name': '调整测试卡',
      'type': 'fund',
      'currency': 'CNY',
      'balance': 500,
    });
    final rec =
        store.addBalanceAdjustment(store.account(acc.id)!, 'CNY', 120.0);
    expect(rec, isNotNull);
    expect(rec!.note, '余额调整');
    expect(rec.excludeFromStats, isTrue);
    expect(rec.excludeFromBudget, isTrue);
    expect(store.account(acc.id)!.balance, closeTo(620, 1e-9));
    // 统计口径里不应出现这条调整（月份按账单自身日期取，避免跨月失效）
    final mk = rec.date.substring(0, 7);
    expect(
        store.statRecords(store.recordsForMonth(mk)).any((r) => r.id == rec.id),
        isFalse);
  });

  test('储蓄卡/信用卡卡号可保存并更新（自动去掉空格）', () {
    final acc = store.addAccount({
      'name': '卡号测试卡',
      'type': 'fund',
      'currency': 'CNY',
      'balance': 0,
      'cardNo': '6222 0000 1234 5678',
    });
    expect(store.account(acc.id)!.raw['cardNo'], '6222000012345678');
    expect(store.updateAccount(acc.id, {'cardNo': '6222 9999 0000'}), isTrue);
    expect(store.account(acc.id)!.raw['cardNo'], '622299990000');
  });

  test('删除账单会回滚账户余额', () {
    final before = store.account('alipay')!.subs.first.balance;
    final rec = store.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'CNY',
      'catId': 'shopping',
      'accountId': 'alipay',
      'note': '测试删除',
      'date': '2026-11-27T19:00',
    });
    expect(store.account('alipay')!.subs.first.balance,
        closeTo(before - 100, 1e-9));
    expect(store.deleteRecord(rec.id), isTrue);
    expect(store.account('alipay')!.subs.first.balance, closeTo(before, 1e-9));
  });
}
