import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Store _store() => Store(IcostState.fromJson(
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('金额零头同月跨笔继承：按整月净消费总额取整', () {
    final s = _store();
    // 第一笔 165 港币：不够 250，0 分，月内累计余 165
    final r1 = s.addRecord({
      'type': 'expense',
      'amount': 165,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-01T10:00',
    });
    expect(r1.raw['rcBasePoints'], 0);
    expect(r1.raw['rcRemainder'], closeTo(165, 1e-9));
    expect(r1.raw['rcCarryIn'], closeTo(0, 1e-9));

    // 第二笔 100 港币：165 + 100 = 265 → 1 分，余 15
    final r2 = s.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-02T10:00',
    });
    expect(r2.raw['rcBasePoints'], 1, reason: '上笔零头 165 + 本笔 100 凑够 250');
    expect(r2.raw['rcRemainder'], closeTo(15, 1e-9));
    expect(r2.raw['rcCarryIn'], closeTo(165, 1e-9));
    expect(r2.raw['rcCarryBonus'], 1);
  });

  test('249 + 1 同月凑成 1 分', () {
    final s = _store();
    s.addRecord({
      'type': 'expense',
      'amount': 249,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-01T10:00',
    });
    final r2 = s.addRecord({
      'type': 'expense',
      'amount': 1,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-02T10:00',
    });
    expect(r2.raw['rcBasePoints'], 1, reason: '同月 249+1=250');
    expect(r2.raw['rcRemainder'], closeTo(0, 1e-9));
  });

  test('月初归零：跨月不继承上月零头', () {
    final s = _store();
    // 12 月末笔：165 + 100 = 265 → 1 分，余 15
    s.addRecord({
      'type': 'expense',
      'amount': 165,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-30T10:00',
    });
    s.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-31T10:00',
    });
    // 1 月首笔 100：不继承 12 月的 15，独立算 0 分余 100
    final jan = s.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2027-01-01T10:00',
    });
    expect(jan.raw['rcCarryIn'], closeTo(0, 1e-9), reason: '月初零头归零');
    expect(jan.raw['rcBasePoints'], 0);
    expect(jan.raw['rcRemainder'], closeTo(100, 1e-9));
  });

  test('跨币种互不干扰：人民币账单与港币各自累计', () {
    final s = _store();
    s.addRecord({
      'type': 'expense',
      'amount': 165,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-01T10:00',
    });
    final cny = s.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'CNY',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-02T10:00',
    });
    expect(cny.raw['rcCarryIn'], closeTo(0, 1e-9), reason: '港币零头不进人民币');
    expect(cny.raw['rcRemainder'], closeTo(100, 1e-9));
  });

  test('历史迁移：按同月重算继承字段', () {
    final s = _store();
    final old = s.addRecord({
      'type': 'expense',
      'amount': 165,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-01T10:00',
    });
    // 造旧版本残留的错误继承字段（迁移只修已入账记录）
    old.raw['rcStatus'] = 'posted';
    old.raw['rcCarryIn'] = 999;
    old.raw['rcCarryBonus'] = 5;

    s.repairRcRemainderCarry();
    final fixed = s.state.records.firstWhere((r) => r.id == old.id);
    expect(fixed.raw['rcCarryIn'], closeTo(0, 1e-9));
    expect(fixed.raw['rcCarryBonus'], 0);
  });

  test('修改上一笔金额会重算下一笔的基础分', () {
    final s = _store();
    final r1 = s.addRecord({
      'type': 'expense',
      'amount': 165,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-01T10:00',
    });
    final r2 = s.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-02T10:00',
    });
    // 第一笔改成 200：200 + 100 = 300 → 1 分余 50，仍 1 分
    // 改成 149：149 + 100 = 249 → 0 分余 249
    final cur = s.state.records.firstWhere((r) => r.id == r1.id);
    s.updateRecord(r1.id, {
      ...cur.raw,
      'amount': 149,
    });
    final after = s.state.records.firstWhere((r) => r.id == r2.id);
    expect(after.raw['rcBasePoints'], 0, reason: '149+100=249 不足 250');
    expect(after.raw['rcCarryIn'], closeTo(149, 1e-9));
  });
}
