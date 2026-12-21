import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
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

  test('支出延迟到账：记账时不扣余额，确认到账后才扣', () {
    final before = store.account('alipay')!.subs.first.balance;
    store.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'alipay',
      'date': '2026-11-27T19:00',
      'pendingSettlement': true,
      'settlementExpectedAt': '2026-12-20',
      'settlementAccountId': 'alipay',
    });
    // 记账时余额不变
    expect(store.account('alipay')!.subs.first.balance, closeTo(before, 1e-9));
    // 出现在待入账列表
    expect(store.pendingSettlements().length, 1);
    // 确认到账后扣 100
    expect(store.confirmSettlementArrival(store.pendingSettlements().first.id),
        isTrue);
    expect(store.account('alipay')!.subs.first.balance,
        closeTo(before - 100, 1e-9));
    expect(store.pendingSettlements().length, 0);
  });

  test('收入延迟到账：记账时不加余额，确认到账后才加', () {
    final before = store.account('cmb')!.subs.first.balance;
    store.addRecord({
      'type': 'income',
      'amount': 500,
      'currency': 'CNY',
      'catId': 'bonus',
      'accountId': 'cmb',
      'date': '2026-11-27T19:00',
      'pendingSettlement': true,
      'settlementExpectedAt': '2026-12-20',
      'settlementAccountId': 'cmb',
    });
    expect(store.account('cmb')!.subs.first.balance, closeTo(before, 1e-9));
    final id = store.pendingSettlements().first.id;
    expect(store.confirmSettlementArrival(id), isTrue);
    expect(
        store.account('cmb')!.subs.first.balance, closeTo(before + 500, 1e-9));
  });

  test('部分到账：分批登记余额只累加已登记部分', () {
    final before = store.account('alipay')!.subs.first.balance;
    store.addRecord({
      'type': 'expense',
      'amount': 200,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'alipay',
      'date': '2026-11-27T19:00',
      'pendingSettlement': true,
      'settlementExpectedAt': '2026-12-20',
      'settlementAccountId': 'alipay',
    });
    final id = store.pendingSettlements().first.id;
    // 先到账 80
    expect(store.confirmSettlementArrival(id, amount: 80), isTrue);
    expect(store.account('alipay')!.subs.first.balance,
        closeTo(before - 80, 1e-9));
    expect(store.pendingSettlements().length, 1, reason: '未全额到账应仍在待入账');
    // 再到账 120（全额）
    expect(store.confirmSettlementArrival(id, amount: 120), isTrue);
    expect(store.account('alipay')!.subs.first.balance,
        closeTo(before - 200, 1e-9));
    expect(store.pendingSettlements().length, 0);
  });

  test('到账账户可改选：到账金额计入到账账户而非原账户', () {
    final alipayBefore = store.account('alipay')!.subs.first.balance;
    final cmbBefore = store.account('cmb')!.subs.first.balance;
    store.addRecord({
      'type': 'expense',
      'amount': 60,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'alipay',
      'date': '2026-11-27T19:00',
      'pendingSettlement': true,
      'settlementExpectedAt': '2026-12-20',
      'settlementAccountId': 'alipay',
    });
    final id = store.pendingSettlements().first.id;
    // 到账时改选 cmb
    expect(store.confirmSettlementArrival(id, accountId: 'cmb'), isTrue);
    expect(store.account('alipay')!.subs.first.balance,
        closeTo(alipayBefore, 1e-9),
        reason: '原账户不应扣款');
    expect(
        store.account('cmb')!.subs.first.balance, closeTo(cmbBefore - 60, 1e-9),
        reason: '到账账户应扣款');
  });

  test('取消待到账：未到账作废，已到账部分固化', () {
    final before = store.account('alipay')!.subs.first.balance;
    store.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'alipay',
      'date': '2026-11-27T19:00',
      'pendingSettlement': true,
      'settlementExpectedAt': '2026-12-20',
      'settlementAccountId': 'alipay',
    });
    final id = store.pendingSettlements().first.id;
    // 先到账 40
    store.confirmSettlementArrival(id, amount: 40);
    expect(store.account('alipay')!.subs.first.balance,
        closeTo(before - 40, 1e-9));
    // 取消：已到账 40 保留，未到账 60 作废
    expect(store.cancelSettlement(id), isTrue);
    expect(
        store.account('alipay')!.subs.first.balance, closeTo(before - 40, 1e-9),
        reason: '取消不应改变已有余额');
    final rec = store.state.records.firstWhere((r) => '${r.raw['id']}' == id);
    expect(rec.amount, closeTo(40, 1e-9), reason: '账单金额应改为已到账部分');
    expect(rec.pendingSettlement, isFalse);
  });

  test('延迟到账收支不计入即时余额但仍计入统计', () {
    final before = store.summary(store.recordsForMonth('2026-11')).expense;
    store.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'alipay',
      'date': '2026-11-27T19:00',
      'pendingSettlement': true,
      'settlementExpectedAt': '2026-12-20',
      'settlementAccountId': 'alipay',
    });
    // 记账即计入支出统计（收支延迟到账不影响统计口径）
    expect(store.summary(store.recordsForMonth('2026-11')).expense,
        closeTo(before + 100, 1e-9));
  });
}
