import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Store _store() => Store(IcostState.fromJson(
    jsonDecode(File('assets/sample_state.json').readAsStringSync())
        as Map<String, dynamic>));

/// 账单列表逐行渲染时，用 build 阶段预算的两个集合判定从属关系。
/// 这里锁定这两个集合与「每行全量扫描」等价，防止性能优化改变显示口径。
Set<String> _pendingParentIds(Store s) => {
      for (final r in s.records)
        if (r.pendingTransfer || r.pendingSettlement) r.id
    };
Set<String> _hasCompanionIds(Store s) => {
      for (final r in s.records)
        if (r.companionOf != null && r.companionOf!.isNotEmpty) r.companionOf!
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('待到账主单集合：延迟到账转账/收支进入，普通消费不进入', () {
    final s = _store();
    s.state.raw['records'] = [];
    final main = s.addRecord({
      'type': 'transfer',
      'amount': 100,
      'currency': 'CNY',
      'accountId': 'pulse',
      'toAccountId': 'cmb',
      'catId': 'transfer',
      'date': '2026-12-07T10:00',
      'pendingTransfer': true,
      'transferExpectedAt': '2026-12-09',
    });
    s.addRecord({
      'type': 'expense',
      'amount': 20,
      'currency': 'CNY',
      'accountId': 'cmb',
      'catId': 'food',
      'date': '2026-12-07T11:00',
    });
    expect(_pendingParentIds(s), contains(main.id));
    expect(_pendingParentIds(s).length, 1);
  });

  test('到账后主单移出待到账集合，从属标注随之消失', () {
    final s = _store();
    s.state.raw['records'] = [];
    final main = s.addRecord({
      'type': 'expense',
      'amount': 20,
      'currency': 'CNY',
      'accountId': 'cmb',
      'catId': 'food',
      'date': '2026-12-07T10:00',
      'pendingSettlement': true,
      'settlementExpectedAt': '2026-12-09',
    });
    expect(_pendingParentIds(s), contains(main.id));
    s.confirmSettlementArrival(main.id);
    expect(_pendingParentIds(s), isNot(contains(main.id)));
  });

  test('有从属账单的主单 id 集合：拆出的手续费/优惠账单登记其主单', () {
    final s = _store();
    s.state.raw['records'] = [];
    final main = s.addRecord({
      'type': 'transfer',
      'amount': 100,
      'currency': 'CNY',
      'accountId': 'pulse',
      'toAccountId': 'cmb',
      'catId': 'transfer',
      'date': '2026-12-07T10:00',
      'fee': 5,
      'discount': 8.8,
    });
    final set = _hasCompanionIds(s);
    expect(set, contains(main.id));
  });

  test('缓存 records 与 state.records 在增删改后内容一致', () {
    final s = _store();
    s.state.raw['records'] = [];
    s.addRecord({
      'type': 'expense',
      'amount': 42,
      'currency': 'CNY',
      'accountId': 'cmb',
      'catId': 'food',
      'date': '2026-12-07T10:00',
    });
    expect(s.records.length, s.state.records.length);
    expect(s.records.map((r) => r.id).toSet(),
        s.state.records.map((r) => r.id).toSet());
    // 就地改金额后缓存不失效，但 Record 包同一 map 引用，能读到最新值
    final first = s.records.first;
    first.raw['amount'] = 99;
    expect(s.records.first.amount, 99);
  });

  test('缓存命中：无数据变化时重复访问复用同一索引对象', () {
    final s = _store();
    expect(identical(s.records, s.records), isTrue);
  });
}
