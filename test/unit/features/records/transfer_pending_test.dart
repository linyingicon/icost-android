import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Map<String, dynamic> _fixture() =>
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>;

double _balance(Store store, String id, [String? code]) {
  final acc = store.account(id)!;
  final sub = code == null
      ? acc.subs.first
      : acc.subs.firstWhere((s) => s.code == code);
  return sub.balance.toDouble();
}

void main() {
  late Store store;

  setUp(() {
    store = Store(IcostState.fromJson(_fixture()));
  });

  test('延迟到账：只扣转出账户，不记入转入账户', () {
    final from = _balance(store, 'cmb');
    final toBefore = _balance(store, 'hsbc', 'HKD');
    final rec = store.addRecord({
      'type': 'transfer',
      'amount': 1000,
      'currency': 'CNY',
      'accountId': 'cmb',
      'toAccountId': 'hsbc',
      'toCurrency': 'HKD',
      'note': '跨境汇款',
      'date': '2026-11-27T19:00',
      'pendingTransfer': true,
      'transferExpectedAt': '2026-11-30',
    });

    expect(rec.pendingTransfer, isTrue);
    expect(rec.transferExpectedAt, '2026-11-30');
    expect(_balance(store, 'cmb'), closeTo(from - 1000, 1e-9));
    expect(_balance(store, 'hsbc', 'HKD'), closeTo(toBefore, 1e-9),
        reason: '到账前不应计入转入账户');
    expect(store.pendingTransfers().map((r) => r.id), contains(rec.id));
  });

  test('确认到账：金额入转入账户，且只能确认一次', () {
    final toBefore = _balance(store, 'hsbc', 'HKD');
    final rec = store.addRecord({
      'type': 'transfer',
      'amount': 1000,
      'currency': 'CNY',
      'accountId': 'cmb',
      'toAccountId': 'hsbc',
      'toCurrency': 'HKD',
      'date': '2026-11-27T19:00',
      'pendingTransfer': true,
      'transferExpectedAt': '2026-11-30',
    });

    expect(store.confirmTransferArrival(rec.id), isTrue);
    expect(_balance(store, 'hsbc', 'HKD'),
        closeTo(toBefore + rec.toAmount!.toDouble(), 1e-9));
    expect(store.pendingTransfers(), isEmpty);
    expect(store.state.records.first.raw['transferArrivedAt'], isNotEmpty);

    final after = _balance(store, 'hsbc', 'HKD');
    expect(store.confirmTransferArrival(rec.id), isFalse);
    expect(_balance(store, 'hsbc', 'HKD'), closeTo(after, 1e-9),
        reason: '重复确认不应再次入账');
  });

  test('在途转账：编辑其它字段保持待到账，删除只回退转出账户', () {
    final from = _balance(store, 'cmb');
    final toBefore = _balance(store, 'hsbc', 'HKD');
    final rec = store.addRecord({
      'type': 'transfer',
      'amount': 800,
      'currency': 'CNY',
      'accountId': 'cmb',
      'toAccountId': 'hsbc',
      'toCurrency': 'HKD',
      'date': '2026-11-27T19:00',
      'pendingTransfer': true,
      'transferExpectedAt': '2026-11-30',
    });

    // 模拟详情页只改备注，input 不携带 pendingTransfer
    store.updateRecord(rec.id, {
      'type': 'transfer',
      'amount': 800,
      'currency': 'CNY',
      'accountId': 'cmb',
      'toAccountId': 'hsbc',
      'toCurrency': 'HKD',
      'note': '改备注',
      'date': '2026-11-27T19:00',
      'fee': 0,
      'discount': 0,
      'tagIds': const <String>[],
      'excludeFromStats': true,
      'excludeFromBudget': true,
      'ledger': rec.ledger,
    });
    expect(store.pendingTransfers().length, 1);
    expect(_balance(store, 'hsbc', 'HKD'), closeTo(toBefore, 1e-9));

    store.deleteRecord(rec.id);
    expect(_balance(store, 'cmb'), closeTo(from, 1e-9));
    expect(_balance(store, 'hsbc', 'HKD'), closeTo(toBefore, 1e-9));
    expect(store.pendingTransfers(), isEmpty);
  });

  test('RC 积分待到账：列表可查，手动入账后计入积分账户', () {
    final rec = store.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'HKD',
      'catId': 'food',
      'accountId': 'pulse',
      'date': '2026-11-20T12:00',
    });
    rec.raw['rcAccountId'] = 'rc';
    rec.raw['rcPoints'] = 120;
    rec.raw['rcSubCurrency'] = 'CNY';
    rec.raw['rcStatus'] = 'pending';
    rec.raw['rcPostDate'] = '2099-01-01';

    expect(store.pendingRcPoints().map((r) => r.id), contains(rec.id));
    final before = _balance(store, 'rc', 'CNY');
    expect(store.postRcPointsNow(rec.id), isTrue);
    expect(_balance(store, 'rc', 'CNY'), closeTo(before + 120, 1e-9));
    expect(store.state.records.first.raw['rcStatus'], 'posted');
    expect(store.pendingRcPoints(), isEmpty);
  });

  test('部分到账：转账可分批入账，全部到账后才结束', () {
    final toBefore = _balance(store, 'hsbc', 'HKD');
    final rec = store.addRecord({
      'type': 'transfer',
      'amount': 1000,
      'currency': 'CNY',
      'accountId': 'cmb',
      'toAccountId': 'hsbc',
      'toCurrency': 'HKD',
      'date': '2026-11-27T19:00',
      'pendingTransfer': true,
      'transferExpectedAt': '2026-11-30',
    });
    final total = rec.toAmount!.toDouble();

    expect(store.confirmTransferArrival(rec.id, amount: 400), isTrue);
    expect(_balance(store, 'hsbc', 'HKD'), closeTo(toBefore + 400, 1e-9));
    expect(store.pendingTransfers().length, 1);
    expect(store.state.records.first.raw['transferArrivedAmount'], 400);

    expect(store.confirmTransferArrival(rec.id), isTrue, reason: '不传金额时登记剩余部分');
    expect(_balance(store, 'hsbc', 'HKD'), closeTo(toBefore + total, 1e-9));
    expect(store.pendingTransfers(), isEmpty);
  });

  test('部分到账：报销与退款按已到金额分批生成收入', () {
    final expense = store.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'cmb',
      'date': '2026-11-20T12:00',
    });
    store.setClaimTracking(expense.id,
        expectedAt: '2026-11-30', accountId: 'cmb');
    expect(store.settleClaim(expense.id, amount: 40), isTrue);
    expect(
        store.state.records.firstWhere((r) => r.id == expense.id).claimStatus,
        'pending');
    final claimIncomes = store.state.records
        .where((r) => r.catId == 'claim' && r.linkId == expense.id)
        .toList();
    expect(claimIncomes.length, 1);
    expect(claimIncomes.first.amount, 40);
    expect(store.settleClaim(expense.id, amount: 60), isTrue);
    expect(
        store.state.records.firstWhere((r) => r.id == expense.id).claimStatus,
        'done');
    expect(
        store.state.records
            .where((r) => r.catId == 'claim' && r.linkId == expense.id)
            .length,
        2);
    expect(store.pendingTrackings().any((r) => r.id == expense.id), isFalse);

    final refundExpense = store.addRecord({
      'type': 'expense',
      'amount': 80,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'cmb',
      'date': '2026-11-21T12:00',
    });
    store.setRefundTracking(refundExpense.id, expectedAt: '2026-11-30');
    expect(store.settleRefund(refundExpense.id, amount: 30), isNotNull);
    var raw = store.state.records.firstWhere((r) => r.id == refundExpense.id);
    expect(raw.refunded, isFalse);
    expect(raw.raw['refundArrivedAmount'], 30);
    expect(store.settleRefund(refundExpense.id), isNotNull);
    raw = store.state.records.firstWhere((r) => r.id == refundExpense.id);
    expect(raw.refunded, isTrue);
    expect(raw.raw['refundArrivedAmount'], 80);
  });

  test('部分到账：RC 积分可分批入账，删除已入账部分会扣回', () {
    final rec = store.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'HKD',
      'catId': 'food',
      'accountId': 'pulse',
      'date': '2026-11-20T12:00',
    });
    rec.raw['rcAccountId'] = 'rc';
    rec.raw['rcPoints'] = 120;
    rec.raw['rcSubCurrency'] = 'CNY';
    rec.raw['rcStatus'] = 'pending';
    rec.raw['rcPostDate'] = '2099-01-01';
    final before = _balance(store, 'rc', 'CNY');

    expect(store.postRcPointsNow(rec.id, points: 50), isTrue);
    expect(_balance(store, 'rc', 'CNY'), closeTo(before + 50, 1e-9));
    expect(store.state.records.first.raw['rcStatus'], 'pending');
    expect(store.state.records.first.raw['rcArrivedPoints'], 50);

    store.deleteRecord(rec.id);
    expect(_balance(store, 'rc', 'CNY'), closeTo(before, 1e-9),
        reason: '删除待入账积分账单只扣回已入账部分');
  });

  test('确认到账：可指定进入另一张卡（CNY 同币种），原转入账户不变', () {
    final toBefore = _balance(store, 'hsbc', 'CNY');
    final aliBefore = _balance(store, 'alipay', 'CNY');
    final rec = store.addRecord({
      'type': 'transfer',
      'amount': 1000,
      'currency': 'CNY',
      'accountId': 'cmb',
      'toAccountId': 'hsbc',
      'toCurrency': 'CNY',
      'date': '2026-11-27T19:00',
      'pendingTransfer': true,
      'transferExpectedAt': '2026-11-30',
    });

    // 到账时改选支付宝：钱进支付宝，预设的汇丰账户不受影响
    expect(store.confirmTransferArrival(rec.id, accountId: 'alipay'), isTrue);
    expect(_balance(store, 'alipay', 'CNY'), closeTo(aliBefore + 1000, 1e-9));
    expect(_balance(store, 'hsbc', 'CNY'), closeTo(toBefore, 1e-9));
    expect(rec.raw['pendingTransfer'], false);
  });

  test('确认到账：分批可分别进不同账户', () {
    final toBefore = _balance(store, 'hsbc', 'CNY');
    final aliBefore = _balance(store, 'alipay', 'CNY');
    final rec = store.addRecord({
      'type': 'transfer',
      'amount': 1000,
      'currency': 'CNY',
      'accountId': 'cmb',
      'toAccountId': 'hsbc',
      'toCurrency': 'CNY',
      'date': '2026-11-27T19:00',
      'pendingTransfer': true,
      'transferExpectedAt': '2026-11-30',
    });
    // 记账时转出账户已先扣总额，以此时余额为基准
    final cmbBefore = _balance(store, 'cmb', 'CNY');

    // 第一批 400 进支付宝，第二批 600 进招商银行（转出卡）
    expect(
        store.confirmTransferArrival(rec.id, amount: 400, accountId: 'alipay'),
        isTrue);
    expect(_balance(store, 'alipay', 'CNY'), closeTo(aliBefore + 400, 1e-9));
    expect(rec.raw['pendingTransfer'], true, reason: '未到账完仍是待到账');

    expect(store.confirmTransferArrival(rec.id, amount: 600, accountId: 'cmb'),
        isTrue);
    expect(_balance(store, 'cmb', 'CNY'), closeTo(cmbBefore + 600, 1e-9));
    expect(_balance(store, 'hsbc', 'CNY'), closeTo(toBefore, 1e-9));
    expect(rec.raw['pendingTransfer'], false);
    expect(rec.raw['transferArrivedAmount'], 1000);
  });

  test('确认到账：传入无效账户时回退到原转入账户', () {
    final toBefore = _balance(store, 'hsbc', 'HKD');
    final rec = store.addRecord({
      'type': 'transfer',
      'amount': 1000,
      'currency': 'CNY',
      'accountId': 'cmb',
      'toAccountId': 'hsbc',
      'toCurrency': 'HKD',
      'date': '2026-11-27T19:00',
      'pendingTransfer': true,
      'transferExpectedAt': '2026-11-30',
    });

    expect(
        store.confirmTransferArrival(rec.id, accountId: 'nonexistent'), isTrue);
    expect(_balance(store, 'hsbc', 'HKD'),
        closeTo(toBefore + rec.toAmount!.toDouble(), 1e-9));
  });
}
