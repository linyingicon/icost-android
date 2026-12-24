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

  test('撤销收支延迟到账：回到待入账、清除到账留痕，余额保持已扣', () {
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
    expect(store.account('alipay')!.subs.first.balance,
        closeTo(before - 100, 1e-9));
    expect(store.confirmSettlementArrival(id), isTrue);
    expect(store.account('alipay')!.subs.first.balance,
        closeTo(before - 100, 1e-9));

    expect(store.undoArrival(id, 'settlement'), isTrue);
    expect(store.account('alipay')!.subs.first.balance,
        closeTo(before - 100, 1e-9),
        reason: '支出记账时已扣原卡，撤销到账只清留痕不回退余额');
    expect(store.pendingSettlements().any((r) => r.id == id), isTrue,
        reason: '应回到待入账列表');
    expect(store.completedArrivals().any((r) => r.id == id), isFalse,
        reason: '不应再出现在已到账历史');
    final raw = store.state.records.firstWhere((r) => r.id == id).raw;
    expect(raw['settlementArrivedAt'], isNull);
    expect(raw['settlementArrivedAmount'], 0);
  });

  test('撤销到账幂等：未到账 / 已撤销时再次撤销返回 false', () {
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
    final id = store.pendingSettlements().first.id;
    // 还没登记到账，不能撤销
    expect(store.undoArrival(id, 'settlement'), isFalse);
    store.confirmSettlementArrival(id);
    expect(store.undoArrival(id, 'settlement'), isTrue);
    // 撤销后再撤销，应返回 false
    expect(store.undoArrival(id, 'settlement'), isFalse);
  });

  test('撤销转账在途到账：转入账户余额回退、回到在途', () {
    final cmbBefore = store.account('cmb')!.subs.first.balance;
    store.addRecord({
      'type': 'transfer',
      'amount': 500,
      'currency': 'CNY',
      'catId': 'transfer',
      'accountId': 'alipay',
      'toAccountId': 'cmb',
      'date': '2026-11-27T19:00',
      'transferExpectedAt': '2026-12-20',
      'pendingTransfer': true,
    });
    final id = store.pendingTransfers().first.id;
    expect(store.confirmTransferArrival(id), isTrue);
    expect(store.account('cmb')!.subs.first.balance,
        closeTo(cmbBefore + 500, 1e-9));

    expect(store.undoArrival(id, 'transfer'), isTrue);
    expect(store.account('cmb')!.subs.first.balance, closeTo(cmbBefore, 1e-9),
        reason: '转入账户余额应回退');
    expect(store.pendingTransfers().any((r) => r.id == id), isTrue,
        reason: '应回到在途列表');
  });

  test('撤销退款到账：删除关联退款收入、回到待退款', () {
    final alipayBefore = store.account('alipay')!.subs.first.balance;
    store.addRecord({
      'type': 'expense',
      'amount': 200,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'alipay',
      'date': '2026-11-27T19:00',
    });
    final id = store.state.records.firstWhere((r) => r.type == 'expense').id;
    expect(store.setRefundTracking(id, expectedAt: '2026-12-20'), isTrue);
    expect(store.settleRefund(id) != null, isTrue);
    expect(store.account('alipay')!.subs.first.balance,
        closeTo(alipayBefore - 200 + 200, 1e-9));

    expect(store.undoArrival(id, 'refund'), isTrue);
    expect(store.account('alipay')!.subs.first.balance,
        closeTo(alipayBefore - 200, 1e-9),
        reason: '退款收入应被删除，余额回到未退款状态');
    final raw = store.state.records.firstWhere((r) => r.id == id).raw;
    expect(raw['refunded'], false);
    expect(raw['refundStatus'], 'pending');
    expect(store.pendingTrackings().any((r) => r.id == id), isTrue);
  });

  test('撤销报销到账：删除关联报销收入、回到待报销', () {
    store.addRecord({
      'type': 'expense',
      'amount': 300,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'alipay',
      'date': '2026-11-27T19:00',
    });
    final id = store.state.records.firstWhere((r) => r.type == 'expense').id;
    expect(store.setClaimTracking(id, expectedAt: '2026-12-20'), isTrue);
    expect(store.settleClaim(id), isTrue);
    expect(store.undoArrival(id, 'claim'), isTrue);
    final raw = store.state.records.firstWhere((r) => r.id == id).raw;
    expect(raw['claimStatus'], 'pending');
    expect(raw['claimArrivedAmount'], 0);
    expect(store.pendingTrackings().any((r) => r.id == id), isTrue);
  });

  test('撤销跨境转账到账：有到账金额但无时间戳（如截图）也能撤销', () {
    // 复现问题：跨境支付通转账，到账后 transferArrivedAmount 有值，
    // 但 transferArrivedAt 为空（分批到账 / 编辑过 / 老数据），
    // UI 显示「撤销到账」按钮，旧逻辑强制要求时间戳导致撤销失败。
    double cnyBalance() =>
        (store.account('hsbc')!.subs.firstWhere((s) => s.code == 'CNY').balance)
            .toDouble();
    final before = cnyBalance();
    // 直接构造一条「已到账」跨境转账记录（到账金额有值、无完成态时间戳）
    (store.state.raw['records'] as List).insert(0, <String, dynamic>{
      'id': 'xborder-done',
      'type': 'transfer',
      'amount': 1880.13,
      'currency': 'HKD',
      'catId': 'transfer',
      'accountId': 'pulse',
      'toAccountId': 'hsbc',
      'toCurrency': 'CNY',
      'toAmount': 1594.22,
      'date': '2026-12-10T08:05',
      'xborder': true,
      'transferArrivedAmount': 1594.22,
      'transferArrivedAccountId': 'hsbc',
      'pendingTransfer': false,
      'ledger': store.state.ledger,
    });
    // 模拟到账已入账的人民币余额
    store.account('hsbc')!.subs.firstWhere((s) => s.code == 'CNY').balance =
        before + 1594.22;
    final id = 'xborder-done';
    // 该记录应出现在「已到账」历史，且详情页会显示撤销按钮
    expect(store.completedArrivals().any((r) => r.id == id), isTrue);

    expect(store.undoArrival(id, 'transfer'), isTrue,
        reason: '有到账金额留痕即应可撤销，不应强制要求 transferArrivedAt');
    final raw = store.state.records.firstWhere((r) => r.id == id).raw;
    expect(raw['pendingTransfer'], true);
    expect(raw['transferArrivedAmount'], 0);
    expect(raw['transferArrivedAt'], isNull);
    expect(store.pendingTransfers().any((r) => r.id == id), isTrue);
    expect(store.completedArrivals().any((r) => r.id == id), isFalse);
    expect(cnyBalance(), closeTo(before, 1e-9), reason: '跨境到账计入的人民币应回退');
  });

  test('撤销转账到账：一并删除手续费 / 优惠关联账单并回退其余额', () {
    double cnyBalance() =>
        (store.account('cmb')!.subs.firstWhere((s) => s.code == 'CNY').balance)
            .toDouble();
    final before = cnyBalance();
    store.addRecord({
      'type': 'transfer',
      'amount': 500,
      'currency': 'CNY',
      'catId': 'transfer',
      'accountId': 'alipay',
      'toAccountId': 'cmb',
      'date': '2026-12-01T10:00',
      'transferExpectedAt': '2026-12-20',
      'pendingTransfer': true,
    });
    final id = store.pendingTransfers().first.id;
    expect(store.confirmTransferArrival(id), isTrue);
    expect(
        store.addArrivalExtras(id, accountId: 'cmb', fee: 5, discount: 2), 2);
    // 手续费支出 -5、优惠收入 +2，净 -3
    expect(cnyBalance(), closeTo(before + 500 - 3, 1e-9));

    final extrasBefore = store.state.records
        .where(
            (r) => r.raw['companionOf'] == id && r.raw['arrivalExtra'] == true)
        .length;
    expect(extrasBefore, 2);

    expect(store.undoArrival(id, 'transfer'), isTrue);
    final extrasAfter = store.state.records
        .where(
            (r) => r.raw['companionOf'] == id && r.raw['arrivalExtra'] == true)
        .length;
    expect(extrasAfter, 0, reason: '手续费 / 优惠关联账单应被删除');
    expect(cnyBalance(), closeTo(before, 1e-9), reason: '到账额及手续费 / 优惠都应回退');
  });

  test('撤销 RC 积分到账：改回待到账、清空已入账积分', () {
    (store.state.raw['records'] as List).insert(0, <String, dynamic>{
      'id': 'done-rc',
      'type': 'expense',
      'amount': 4915,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'pulse',
      'date': '2026-12-04T21:53',
      'rcAccountId': 'rc',
      'rcPoints': 295.6,
      'rcStatus': 'posted',
      'rcArrivedPoints': 295,
      'rcPostLogs': [
        {'at': '2026-12-06T10:00', 'points': 295}
      ],
      'ledger': store.state.ledger,
    });
    expect(store.completedArrivals().any((r) => r.id == 'done-rc'), isTrue);
    expect(store.undoArrival('done-rc', 'rc'), isTrue);
    final raw = store.state.records.firstWhere((r) => r.id == 'done-rc').raw;
    expect(raw['rcStatus'], 'pending');
    expect(raw['rcArrivedPoints'], isNull);
    expect(store.completedArrivals().any((r) => r.id == 'done-rc'), isFalse);
  });
}
