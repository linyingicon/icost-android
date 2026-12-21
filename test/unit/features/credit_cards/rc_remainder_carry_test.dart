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

  test('金额零头同月跨笔累计：按整月净消费取整', () {
    final s = _store();
    // 港币本地消费只算基础积分，便于单独验证取整
    final r1 = s.addRecord({
      'type': 'expense',
      'amount': 165,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-01T10:00',
    });
    // 165 < 250 → 0 分，月内累计余 165
    expect(r1.raw['rcBasePoints'], 0);
    expect(r1.raw['rcRemainder'], closeTo(165, 1e-9));

    final r2 = s.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-02T10:00',
    });
    // 165 + 100 = 265 → 1 分，余 15
    expect(r2.raw['rcBasePoints'], 1, reason: '同月零头累计凑够 250');
    expect(r2.raw['rcRemainder'], closeTo(15, 1e-9));
  });

  test('连续 10 笔 HK\$100：同月合计 1000 → 4 基础分', () {
    final s = _store();
    final recs = <Record>[];
    for (var i = 0; i < 10; i++) {
      recs.add(s.addRecord({
        'type': 'expense',
        'amount': 100,
        'currency': 'HKD',
        'accountId': 'pulse',
        'catId': 'food',
        'date': '2026-12-${(i + 1).toString().padLeft(2, '0')}T10:00',
      }));
    }
    // 100→0(余100)、200→0(余200)、300→1(余50)、150→0(余150)、250→1(余0)…
    // 十笔合计 1000，整月取整 = 4 分
    expect(
      recs.fold<num>(0, (sum, r) => sum + (r.raw['rcBasePoints'] as num? ?? 0)),
      4,
    );
    expect(recs[2].raw['rcRemainder'], closeTo(50, 1e-9));
    expect(recs[4].raw['rcRemainder'], closeTo(0, 1e-9));
    expect(recs.last.raw['rcRemainder'], closeTo(0, 1e-9));
  });

  test('不设自动到账日期，全部手动点到账', () {
    final s = _store();
    final r = s.addRecord({
      'type': 'expense',
      'amount': 500,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-01T10:00',
    });
    expect(r.raw['rcPostDate'], isNull, reason: '不再写自动到账日期');
    expect(r.raw['rcStatus'], 'pending');
    // 自动到账不会处理无日期的记录
    expect(s.postPendingRcPoints(at: DateTime(2030, 1, 1)), 0);
    // 手动到账仍可用
    expect(s.postRcPointsNow('${r.raw['id']}'), isTrue);
  });

  test('余数按币种分开累计，港币零头不混入人民币', () {
    final s = _store();
    s.addRecord({
      'type': 'expense',
      'amount': 165,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-01T10:00',
    });
    // 人民币消费不应继承港币的 165 余数
    final cny = s.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'CNY',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-02T10:00',
    });
    // CNY 100 基础 = 0（无 carryIn），余数 100；choice/mainland 另计不影响 base
    expect(cny.raw['rcBasePoints'], 0);
    expect(cny.raw['rcRemainder'], closeTo(100, 1e-9));
  });
}
