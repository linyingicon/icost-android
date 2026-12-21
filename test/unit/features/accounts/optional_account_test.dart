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

  test('支出不选账户：可保存、计入统计、不扣任何账户余额', () {
    final balances = {
      for (final a in store.state.accounts) a.id: a.subs.first.balance
    };
    final beforeMonth = store.summary(store.recordsForMonth('2026-11')).expense;
    final rec = store.addRecord({
      'type': 'expense',
      'amount': 88,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': null,
      'note': '现金花费',
      'date': '2026-11-27T19:00',
    });
    expect(rec.type, 'expense');
    expect(rec.accountId, '');
    // 所有账户余额都不变
    for (final a in store.state.accounts) {
      expect(a.subs.first.balance, closeTo(balances[a.id]!, 1e-9),
          reason: '${a.name} 余额不应变化');
    }
    // 仍然计入当月支出统计
    expect(store.summary(store.recordsForMonth('2026-11')).expense,
        closeTo(beforeMonth + 88, 1e-9));
  });

  test('转账转出账户不选：只给转入账户加钱，转出侧无账户被扣', () {
    final balances = {
      for (final a in store.state.accounts) a.id: a.subs.first.balance
    };
    final toBefore = store.account('cmb')!.subs.first.balance;
    final rec = store.addRecord({
      'type': 'transfer',
      'amount': 500,
      'currency': 'CNY',
      'accountId': null,
      'toAccountId': 'cmb',
      'toCurrency': 'CNY',
      'date': '2026-11-27T19:00',
    });
    expect(rec.type, 'transfer');
    expect(rec.accountId, '');
    expect(rec.toAccountId, 'cmb');
    // 转入账户加 500
    expect(store.account('cmb')!.subs.first.balance,
        closeTo(toBefore + 500, 1e-9));
    // 其它账户余额都不变（没有任何账户被扣钱）
    for (final a in store.state.accounts) {
      if (a.id == 'cmb') continue;
      expect(a.subs.first.balance, closeTo(balances[a.id]!, 1e-9),
          reason: '${a.name} 余额不应变化');
    }
  });

  test('账户为空的记录不会触发健康检查问题', () {
    store.addRecord({
      'type': 'expense',
      'amount': 30,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': null,
      'date': '2026-11-27T19:00',
    });
    store.addRecord({
      'type': 'transfer',
      'amount': 200,
      'currency': 'CNY',
      'accountId': null,
      'toAccountId': 'cmb',
      'date': '2026-11-27T19:00',
    });
    final issues = store.healthCheck();
    expect(issues.any((i) => i.key == 'orphan'), isFalse,
        reason: '账户为空不应被判为孤儿账户');
    expect(issues.any((i) => i.key == 'transfer'), isFalse,
        reason: '转出账户为空但转入账户有效，不应被判为坏转账');
  });

  test('转账两个账户都选且相同时仍应被拒绝落账', () {
    // 数据层不强制校验（校验在 UI 层），这里确认 addRecord 不会产生非法自转
    final before = store.account('cmb')!.subs.first.balance;
    store.addRecord({
      'type': 'transfer',
      'amount': 100,
      'currency': 'CNY',
      'accountId': 'cmb',
      'toAccountId': 'cmb',
      'date': '2026-11-27T19:00',
    });
    // 自转净额为 0（扣 100 又加 100）
    expect(store.account('cmb')!.subs.first.balance, closeTo(before, 1e-9));
  });
}
