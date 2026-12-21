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

  void add(Map<String, dynamic> raw) {
    (store.state.raw['records'] as List).insert(0, raw);
  }

  test('已入账的 RC 积分出现在已到账历史', () {
    add(<String, dynamic>{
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
      'rcPostLogs': [
        {'at': '2026-12-06T10:00', 'points': 295.6}
      ],
      'ledger': store.state.ledger,
    });
    final done = store.completedArrivals();
    expect(done.any((r) => r.id == 'done-rc'), isTrue);
  });

  test('已完成的收支延迟到账出现在历史，未完成的不出现', () {
    add(<String, dynamic>{
      'id': 'done-settle',
      'type': 'expense',
      'amount': 100,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'pulse',
      'date': '2026-12-01T10:00',
      'settlementArrivedAmount': 100,
      'settlementArrivedAt': '2026-12-05T10:00',
      'ledger': store.state.ledger,
    });
    add(<String, dynamic>{
      'id': 'pending-settle',
      'type': 'expense',
      'amount': 200,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'pulse',
      'date': '2026-12-02T10:00',
      'pendingSettlement': true,
      'settlementExpectedAt': '2026-12-20',
      'settlementArrivedAmount': 0,
      'ledger': store.state.ledger,
    });
    final done = store.completedArrivals();
    expect(done.any((r) => r.id == 'done-settle'), isTrue);
    expect(done.any((r) => r.id == 'pending-settle'), isFalse);
  });

  test('已完成的报销 / 转账在途出现在历史', () {
    add(<String, dynamic>{
      'id': 'done-claim',
      'type': 'expense',
      'amount': 300,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'pulse',
      'date': '2026-11-20T10:00',
      'claimStatus': 'done',
      'claimArrivedAmount': 300,
      'ledger': store.state.ledger,
    });
    add(<String, dynamic>{
      'id': 'done-transfer',
      'type': 'transfer',
      'amount': 500,
      'currency': 'CNY',
      'catId': 'transfer',
      'accountId': 'pulse',
      'toAccountId': 'cmb',
      'date': '2026-11-21T10:00',
      'transferExpectedAt': '2026-11-22',
      'transferArrivedAmount': 500,
      'transferArrivedAt': '2026-11-22T10:00',
      'ledger': store.state.ledger,
    });
    final done = store.completedArrivals();
    expect(done.any((r) => r.id == 'done-claim'), isTrue);
    expect(done.any((r) => r.id == 'done-transfer'), isTrue);
  });

  test('普通记账（从未延迟到账）不会混进已到账历史', () {
    add(<String, dynamic>{
      'id': 'normal-expense',
      'type': 'expense',
      'amount': 66,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'pulse',
      'date': '2026-12-05T10:00',
      'ledger': store.state.ledger,
    });
    final done = store.completedArrivals();
    expect(done.any((r) => r.id == 'normal-expense'), isFalse);
  });
}
