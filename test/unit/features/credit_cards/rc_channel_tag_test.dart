import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Store _storeNoRecords() {
  final d = jsonDecode(File('test/fixtures/state.json').readAsStringSync())
      as Map<String, dynamic>;
  d['records'] = <Map<String, dynamic>>[];
  return Store(IcostState.fromJson(d));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('手输 applepay 标签也能反推渠道并重算积分', () {
    final s = _storeNoRecords();
    // 模拟应用里已经有官方「Apple Pay」标签，用户又手输了一个 applepay 标签
    s.ensureChannelTag('applepay');
    final tag = s.addTag('applepay')!;
    final r = s.addRecord({
      'type': 'expense',
      'amount': 1000,
      'currency': 'CNY',
      'accountId': 'pulse',
      'catId': 'food',
      'channel': 'card',
      'date': '2026-12-01T10:00',
    });
    expect(r.raw['rcRate'], 2.4);
    expect(r.raw['rcMainlandPoints'], 0);

    // 模拟只回写 tagIds、没有显式 channel 的编辑路径
    s.updateRecord(r.id, <String, dynamic>{
      'type': 'expense',
      'amount': 1000,
      'currency': 'CNY',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-01T10:00',
      'tagIds': <String>[tag.id],
    });
    final n = s.state.records.firstWhere((x) => x.id == r.id);
    expect(n.raw['channel'], 'applepay');
    expect(n.raw['rcMainlandPoints'], 20);
    expect(n.raw['rcRate'], 4.4);
    expect(n.raw['rcPoints'], 44);
  });

  test('RC 按扣除优惠、加上手续费后的净额计算，并在 Rewards 里生成预计记录', () {
    final s = _storeNoRecords();
    final before = s.account('rc')!.balance;
    final r = s.addRecord({
      'type': 'expense',
      'amount': 1000,
      'currency': 'CNY',
      'accountId': 'pulse',
      'catId': 'food',
      'channel': 'applepay',
      'fee': 20,
      'discount': 50,
      'date': '2026-12-01T10:00',
    });
    // 实际入账 1000 + 20 - 50 = 970；3 基础 + 19.4 最红 + 19.4 内地
    expect(r.raw['rcSpendAmount'], 970);
    expect(r.raw['rcBasePoints'], 3);
    expect(r.raw['rcChoicePoints'], closeTo(19.4, 1e-9));
    expect(r.raw['rcMainlandPoints'], closeTo(19.4, 1e-9));
    expect(r.raw['rcPoints'], closeTo(41.8, 1e-9));

    // 预计积分立即出现在Reward+，且不动积分余额
    final credit = s.state.records
        .firstWhere((x) => '${x.raw['rcCreditOf'] ?? ''}' == r.id);
    expect(credit.accountId, 'rc');
    expect(credit.raw['rcCreditRecord'], isTrue);
    expect(credit.raw['rcPendingRecord'], isTrue);
    expect(credit.raw['noBalance'], isTrue);
    expect(credit.excludeFromStats, isTrue);
    expect(credit.amount, closeTo(41.8, 1e-9));
    expect(s.account('rc')!.balance, before, reason: '预计积分未到账前不加余额');

    // 点到账后同一条记录变为正式积分入账
    expect(s.postRcPointsNow(r.id), isTrue);
    final posted = s.state.records
        .firstWhere((x) => '${x.raw['rcCreditOf'] ?? ''}' == r.id);
    expect(posted.raw['rcPendingRecord'], isFalse);
    expect(posted.raw['rcCreditRecord'], isTrue);
    // 入账只认整数：41.8 分实际入账 41，剩余 0.8 留作下一笔的零头
    expect(posted.amount, closeTo(41, 1e-9));
    expect(s.account('rc')!.balance, closeTo(before + 41, 1e-9));
    expect(r.rcFracOut, closeTo(0.8, 1e-9));
  });
  test('补 Apple Pay 标签后按本笔渠道重算，金额零头同月继续结转', () {
    final s = _storeNoRecords();
    final tag = s.addTag('applepay')!;
    final first = s.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'channel': 'card',
      'date': '2026-12-01T10:00',
    });
    final second = s.addRecord({
      'type': 'expense',
      'amount': 150,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'channel': 'card',
      'date': '2026-12-02T10:00',
    });
    // 同月累计：100 + 150 = 250 → 1 分，余 0
    expect(second.raw['rcBasePoints'], 1);
    expect(second.raw['rcRemainder'], closeTo(0, 1e-9));
    // 把第一笔改成 50 并补标签：50 + 150 = 200 → 0 分，余 200
    s.updateRecord(first.id, <String, dynamic>{
      'type': 'expense',
      'amount': 50,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-01T10:00',
      'tagIds': <String>[tag.id],
    });
    final n2 = s.state.records.firstWhere((x) => x.id == second.id);
    expect(n2.raw['rcBasePoints'], 0, reason: '前序账单变化后，后一笔应重新结转零头');
    expect(n2.raw['rcRemainder'], closeTo(200, 1e-9));
  });
}
