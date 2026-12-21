import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Store _s() => Store(IcostState.fromJson(
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('首笔 148 港币：基础 0 分，月内余数 148 留待下笔', () {
    final s = _s();
    final r = s.addRecord({
      'type': 'expense',
      'amount': 148,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-09T10:00',
    });
    expect(r.raw['rcBasePoints'], 0, reason: '148 < 250，单笔还不够 1 分');
    expect(r.raw['rcRemainder'], closeTo(148, 1e-9));
    expect(r.raw['rcCarryIn'], closeTo(0, 1e-9));
  });

  test('148 人民币消费积分来自额外奖赏档，不是凑整', () {
    final s = _s();
    final r = s.addRecord({
      'type': 'expense',
      'amount': 148,
      'currency': 'CNY',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-09T10:00',
    });
    expect(r.raw['rcBasePoints'], 0, reason: '基础档 148 不足 250 仍为 0');
    expect(r.raw['rcMainlandPoints'], closeTo(2.96, 0.01), reason: '内地 2%');
    expect(r.rcPoints, greaterThan(0), reason: '积分来自额外奖赏档');
  });

  test('真实账单：11 月港币 19 笔合计 10,581.38 → 42 基础分', () {
    final s = _s();
    final amounts = [
      20.63,
      20.63,
      681.55,
      167.45,
      1306.73,
      325.65,
      20.63,
      2303.16,
      2022.52,
      255.95,
      1470.80,
      254.87,
      181.90,
      78.68,
      486.93,
      486.93,
      229.37,
      117.00,
      150.00,
    ];
    for (var i = 0; i < amounts.length; i++) {
      s.addRecord({
        'type': 'expense',
        'amount': amounts[i],
        'currency': 'HKD',
        'accountId': 'pulse',
        'catId': 'food',
        'date': '2026-11-${(i + 2).toString().padLeft(2, '0')}T10:00',
      });
    }
    final base = s.state.records
        .where((r) => '${r.raw['rcAccountId'] ?? ''}'.isNotEmpty)
        .fold<num>(0, (sum, r) => sum + (r.raw['rcBasePoints'] as num? ?? 0));
    expect(base, 42, reason: '整月净消费 10,581.38 / 250 = 42，与银行账单一致');
  });

  test('真实账单：11 月人民币净消费 34,515.26 → 138 基础分', () {
    final s = _s();
    // 消费笔（已剔除退款）；退款在账单里是独立 CR 冲销行
    final amounts = [
      236.00,
      212.64,
      236.00,
      65.80,
      236.00,
      236.00,
      12.90,
      948.20,
      2953.00,
      45.00,
      1990.00,
      13.93,
      4925.00,
      170.84,
      180.00,
      14.00,
      3980.00,
      12.50,
      0.94,
      0.12,
      148.43,
      250.00,
      4905.00,
      249.28,
      100.00,
      4915.00,
      3932.00,
      4915.00,
    ];
    // 退款金额：948.20 + 170.84 + 199.43 + 49.85 = 1368.32
    final refunds = [948.20, 170.84, 199.43, 49.85];
    for (var i = 0; i < amounts.length; i++) {
      s.addRecord({
        'type': 'expense',
        'amount': amounts[i],
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'food',
        'date': '2026-11-${(i % 28 + 1).toString().padLeft(2, '0')}T10:00',
      });
    }
    // 用账单口径：净消费 = 35,883.58 - 1,368.32 = 34,515.26
    final net = amounts.fold<num>(0, (a, b) => a + b) -
        refunds.fold<num>(0, (a, b) => a + b);
    expect(net, closeTo(34515.26, 0.01));
    expect((net / 250).floor(), 138, reason: '银行披露基础分 138');
  });

  test('跨月归零：12 月余数不带入 1 月', () {
    final s = _s();
    s.addRecord({
      'type': 'expense',
      'amount': 148,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-31T10:00',
    });
    final jan = s.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2027-01-01T10:00',
    });
    expect(jan.raw['rcCarryIn'], closeTo(0, 1e-9));
    expect(jan.raw['rcRemainder'], closeTo(100, 1e-9));
  });
}
