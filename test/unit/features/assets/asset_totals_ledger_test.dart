import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Store _s() => Store(IcostState.fromJson(jsonDecode('''
{
  "ledger": "日常",
  "ledgers": [{"id":"l1","name":"日常"},{"id":"l2","name":"家庭"}],
  "accounts": [
    {"id":"a1","name":"A","type":"fund","currency":"CNY","balance":100,"ledger":"日常"},
    {"id":"a2","name":"B","type":"fund","currency":"CNY","balance":900,"ledger":"家庭"},
    {"id":"a3","name":"C","type":"fund","currency":"CNY","balance":50,"hidden":true,"ledger":"日常"}
  ],
  "records": [], "categories": [], "tags": []
}
''') as Map<String, dynamic>));

void main() {
  test('归档不计资产且保留余额和账单，恢复后重新计入', () {
    final store = _s();
    final account = store.account('a1')!;
    store.addRecord(
        {'type': 'expense', 'amount': 10, 'accountId': 'a1', 'ledger': '日常'});
    final before = store.accTotalIn(account);
    final count = store.records.length;
    store.updateAccount('a1', {'archived': true});
    expect(account.archived, isTrue);
    expect(account.selectable, isFalse);
    expect(store.accountTotals(ledger: '日常').net, 0);
    expect(store.accTotalIn(account), before);
    expect(store.records.length, count);
    final restored = IcostState.fromJson(
        jsonDecode(jsonEncode(store.state.raw)) as Map<String, dynamic>);
    expect(restored.accounts.firstWhere((a) => a.id == 'a1').archived, isTrue);
    store.updateAccount('a1', {'archived': false});
    expect(account.selectable, isTrue);
    expect(store.accountTotals(ledger: '日常').net, before);
    expect(store.records.length, count);
  });
  test('资产页口径：按当前账本统计，且与列表一致', () {
    final store = _s();
    final scoped = store.accountTotals(ledger: store.state.ledger);
    expect(scoped.net, 100);
    final visible = store.state.accounts
        .where((a) => !a.hidden && store.accountInLedger(a, store.state.ledger))
        .fold<double>(0, (t, a) => t + store.accTotalBase(a));
    expect(scoped.net, visible);
  });

  test('不传账本时保持全局净资产（我的页口径不变）', () {
    final store = _s();
    expect(store.accountTotals().net, 1000); // 100 + 900，隐藏账户不计
  });
}
