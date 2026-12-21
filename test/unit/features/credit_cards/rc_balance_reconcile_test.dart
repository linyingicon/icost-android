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

  Account rcAcc() => store.state.accounts.firstWhere((a) => a.id == 'rc');

  /// 复刻截图里的数据：
  /// 期初 2,659 + 已到账 216 = 2,875；积分记录本身是 295.6（含餐饮加码 80）。
  void seed({num balance = 2875, num arrived = 216, num points = 295.6}) {
    final rc = rcAcc();
    rc.raw['balance'] = balance;
    rc.raw['subs'] = [
      {'code': 'CNY', 'balance': balance}
    ];
    final list = store.state.raw['records'] as List;
    list.insert(0, {
      'id': 'rc_open',
      'type': 'income',
      'amount': 2659,
      'currency': 'CNY',
      'catId': '',
      'accountId': 'rc',
      'note': '账户创建',
      'date': '2026-12-04T21:56',
      'excludeFromStats': true,
      'excludeFromBudget': true,
    });
    list.insert(0, {
      'id': 'rc_buy',
      'type': 'expense',
      'amount': 4915,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'pulse',
      'note': '美团百惠',
      'date': '2026-12-04T21:53',
      'rcAccountId': 'rc',
      'rcPoints': points,
      'rcArrivedPoints': arrived,
      'rcStatus': 'posted',
      'rcPostLogs': [
        {'at': '2026-12-07T10:00', 'points': arrived}
      ],
      'rcSubCurrency': 'CNY',
      'tagIds': <String>[],
      'ledger': store.state.ledger,
    });
    list.insert(0, {
      'id': 'rc_credit',
      'type': 'income',
      'amount': arrived,
      'currency': 'CNY',
      'catId': 'rc',
      'accountId': 'rc',
      'note': 'RC 积分入账',
      'date': '2026-12-07T10:00',
      'noBalance': true,
      'rcCreditRecord': true,
      'rcCreditOf': 'rc_buy',
      'excludeFromStats': true,
      'excludeFromBudget': true,
    });
  }

  test('余额与到账记录一致时无需校正', () {
    seed();
    expect(store.rcBalanceGap(rcAcc()).abs() < 0.01, isTrue);
    expect(store.reconcileRcBalance(rcAcc()), isFalse);
  });

  test('余额虚高 295.6 时能识别并按到账记录校正', () {
    seed(balance: 3170.6);
    expect(store.rcBalanceGap(rcAcc()), closeTo(-295.6, 0.01));
    expect(store.reconcileRcBalance(rcAcc()), isTrue);
    expect(rcAcc().balance, closeTo(2875, 0.01));
    expect(store.rcBalanceGap(rcAcc()).abs() < 0.01, isTrue);
    // 幂等：再次校正不应再改
    expect(store.reconcileRcBalance(rcAcc()), isFalse);
  });

  test('启动校准会自动修掉虚高余额', () {
    seed(balance: 3170.6);
    expect(store.reconcileAllRcBalances(), 1);
    expect(rcAcc().balance, closeTo(2875, 0.01));
    // 再跑一次幂等
    expect(store.reconcileAllRcBalances(), 0);
  });

  test('删除已入账账单只扣真正到账的积分', () {
    seed();
    expect(store.deleteRecord('rc_buy'), isTrue);
    expect(rcAcc().balance, closeTo(2659, 0.01));
  });

  test('没有积分账单的账户不会被清零', () {
    final rc = rcAcc();
    // 移除所有 RC 账单
    (store.state.raw['records'] as List)
        .removeWhere((r) => r is Map && r['rcAccountId'] == 'rc');
    final before = rc.balance;
    expect(store.reconcileAllRcBalances(), 0);
    expect(rcAcc().balance, before);
  });
}
