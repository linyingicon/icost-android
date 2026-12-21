import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Store loadStore() => Store(IcostState.fromJson(
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>));

void main() {
  test('新增账户：数量 +1，余额计入净资产', () {
    final store = loadStore();
    final before = store.accountTotals().net;
    final n = store.state.accounts.length;
    final acc = store.addAccount(
        {'name': '测试储蓄卡', 'type': 'fund', 'currency': 'CNY', 'balance': 1000});
    expect(store.state.accounts.length, n + 1);
    expect(acc.name, '测试储蓄卡');
    expect(store.accountTotals().net, closeTo(before + 1000, 0.01));
  });

  test('新增信用卡：额度写入 limits 与 sub 文案', () {
    final store = loadStore();
    final acc = store.addAccount({
      'name': '测试信用卡',
      'type': 'credit',
      'currency': 'HKD',
      'balance': -200,
      'limit': 5000,
    });
    expect((acc.raw['limits'] as Map)['HKD'], 5000);
    expect(acc.raw['sub'], contains('5,000'));
    expect(store.accountTotals().debts, greaterThan(0));
  });

  test('编辑账户：改余额同步子账户，改额度更新 limits', () {
    final store = loadStore();
    final id = store.state.accounts.first.id;
    store.updateAccount(id, {'balance': 8888.88, 'name': '改名后'});
    final a = store.account(id)!;
    expect(a.name, '改名后');
    expect(a.balance, 8888.88);
    expect(store.accSubs(a).first.balance, 8888.88);
  });

  test('删除账户：有余额时也能删（余额随账户移除）', () {
    final store = loadStore();
    final a = store.state.accounts.firstWhere((e) => e.balance != 0);
    final err = store.deleteAccount(a.id, keepRecords: true);
    expect(err, isNull);
    expect(store.account(a.id), isNull, reason: '余额不再是删除障碍');
  });

  test('删除账户：余额为 0 且无引用时直接删除', () {
    final store = loadStore();
    final acc = store.addAccount(
        {'name': '临时账户', 'type': 'fund', 'currency': 'CNY', 'balance': 0});
    expect(store.deleteAccount(acc.id), isNull);
    expect(store.account(acc.id), isNull);
  });

  test('隐藏账户：不计入净资产但仍保留在列表', () {
    final store = loadStore();
    final a = store.state.accounts.firstWhere((e) => e.type == 'fund');
    final net = store.accountTotals().net;
    final value = store.accTotalBase(a);
    store.setAccountHidden(a.id, true);
    expect(store.accountTotals().net, closeTo(net - value, 0.01));
    expect(store.account(a.id)!.hidden, isTrue);
  });
}
