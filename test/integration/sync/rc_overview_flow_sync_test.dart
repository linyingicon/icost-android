import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

AppController _fixture() {
  final d = jsonDecode(File('test/fixtures/state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

/// 账户页「积分总览 - 已到账」格子的口径（与 accounts_page.dart 一致）。
num overviewArrived(AppController c) {
  final s = c.store!;
  final acc = s.account('rc')!;
  num arrived = 0;
  for (final r in s.state.records) {
    if ('${r.raw['rcAccountId'] ?? ''}' != acc.id) continue;
    if (r.raw['rcCreditRecord'] == true) continue;
    final pts = r.rcPostPoints;
    if (pts <= 0) continue;
    final rawArrived = num.tryParse('${r.raw['rcArrivedPoints'] ?? 0}') ?? 0;
    final posted = r.rcStatus == 'posted';
    arrived += posted && rawArrived <= 0 ? pts : rawArrived;
  }
  return arrived;
}

/// 外部流水所有可见「RC 积分入账」展示账单金额合计。
num flowArrived(AppController c) {
  return c.store!.state.records
      .where((r) =>
          r.raw['rcCreditRecord'] == true && r.raw['rcPendingRecord'] != true)
      .fold<num>(0, (t, r) => t + r.amount);
}

void seed(AppController c, String id,
    {required num rcPoints,
    required String status,
    num? arrivedPoints,
    List<Map<String, dynamic>>? logs}) {
  final s = c.store!;
  final raw = <String, dynamic>{
    'id': id,
    'type': 'expense',
    'amount': 4915,
    'currency': 'CNY',
    'catId': 'food',
    'accountId': 'pulse',
    'note': id,
    'date': '2026-11-27T19:00',
    'rcAccountId': 'rc',
    'rcPoints': rcPoints,
    'rcStatus': status,
    'rcSubCurrency': 'CNY',
    'tagIds': <String>[],
    'ledger': s.state.ledger,
  };
  if (arrivedPoints != null) raw['rcArrivedPoints'] = arrivedPoints;
  if (logs != null) raw['rcPostLogs'] = logs;
  (s.state.raw['records'] as List).insert(0, raw);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('posted 全额到账：总览已到账 = 外部流水金额', () {
    final c = _fixture();
    seed(c, 'rc_s1',
        rcPoints: 300,
        status: 'posted',
        arrivedPoints: 300,
        logs: [
          {'at': '2026-12-01T10:00', 'points': 300}
        ]);
    c.store!.relinkLegacyRcCreditRecords();
    c.commit();
    expect(overviewArrived(c), closeTo(flowArrived(c), 1e-9));
  });

  test('老数据 posted 无登记值但明细不全：总览已到账 = 外部流水金额', () {
    final c = _fixture();
    seed(c, 'rc_s2', rcPoints: 300, status: 'posted', logs: [
      {'at': '2026-12-01T10:00', 'points': 100}
    ]);
    c.store!.relinkLegacyRcCreditRecords();
    c.commit();
    // 老数据 posted 且明细不全：两处都应按可入账全额 300 分，不能一处 300 一处 100。
    expect(overviewArrived(c), closeTo(300, 1e-9));
    expect(overviewArrived(c), closeTo(flowArrived(c), 1e-9));
  });

  test('pending 部分到账：总览已到账 = 外部流水金额', () {
    final c = _fixture();
    seed(c, 'rc_s3', rcPoints: 300, status: 'pending', arrivedPoints: 100);
    c.store!.relinkLegacyRcCreditRecords();
    c.commit();
    expect(overviewArrived(c), closeTo(flowArrived(c), 1e-9));
  });
}
