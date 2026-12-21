import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

AppController _c() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  Record outHub(Store s, String id, double cny, double hkd, String date) {
    return s.addRecord({
      'id': id,
      'type': 'transfer',
      'amount': cny,
      'currency': 'CNY',
      'catId': 'other',
      'accountId': 'cmb',
      'toAccountId': 'hsbc',
      'toCurrency': 'HKD',
      'toAmount': hkd,
      'date': date,
      'tagIds': <String>[],
    });
  }

  Record back(Store s, double hkd, double cny, String date) {
    return s.addRecord({
      'type': 'transfer',
      'amount': hkd,
      'currency': 'HKD',
      'catId': 'other',
      'accountId': 'hsbc',
      'toAccountId': 'cmb',
      'toCurrency': 'CNY',
      'toAmount': cny,
      'date': date,
      'tagIds': <String>[],
    });
  }

  test('多笔去程不同汇率、一次转回：整体计算投入与损益', () {
    final s = _c().store!;
    // 第一笔：1000 CNY → 1000 HKD（汇率 1:1）
    outHub(s, 'out1', 1000, 1000, '2026-12-01T10:00');
    // 第二笔：190 CNY → 200 HKD（汇率 0.95）
    outHub(s, 'out2', 190, 200, '2026-12-03T10:00');
    // 回程：1200 HKD → 1100 CNY（一次汇率 0.9167）
    final bk = back(s, 1200, 1100, '2026-12-08T10:00');

    final trip = s.crossBorderRoundTrip(bk)!;
    expect(trip.multi, isTrue, reason: '应识别为多笔去程');
    expect(trip.outbounds.length, 2);
    expect(trip.outHkd, closeTo(1200, 0.01));
    expect(trip.spentCny, closeTo(1190, 0.01), reason: '投入应为两笔合计 1000 + 190');
    expect(trip.receivedCny, closeTo(1100, 0.01));
    expect(trip.diff, closeTo(-90, 0.01), reason: '1100 - 1190 = -90');
    expect(trip.partial, isFalse);
  });

  test('多笔去程 + 部分回程：按港币占比折算每笔投入', () {
    final s = _c().store!;
    outHub(s, 'out1', 1000, 1000, '2026-12-01T10:00');
    outHub(s, 'out2', 200, 200, '2026-12-03T10:00');
    // 只转回 600 HKD：先吃掉最早的 1000 港币那笔的 60%，投入 600 CNY
    final bk = back(s, 600, 560, '2026-12-08T10:00');

    final trip = s.crossBorderRoundTrip(bk)!;
    expect(trip.multi, isFalse, reason: '只回程 600 港币，仅用到第一笔去程');
    expect(trip.outHkd, closeTo(1000, 0.01), reason: '参与的第一笔去程为 1000 港币');
    expect(trip.spentCny, closeTo(600, 0.01),
        reason: '1000 港币那笔按 60% 折算投入 600');
    expect(trip.partial, isTrue, reason: '参与去程 1000，只回程 600');
  });

  test('多笔去程跨过回程金额：最后一笔按比例计入', () {
    final s = _c().store!;
    outHub(s, 'out1', 1000, 1000, '2026-12-01T10:00');
    outHub(s, 'out2', 200, 200, '2026-12-03T10:00');
    // 回程 1100 HKD：吃完第一笔 1000 + 第二笔 200 的一半(100)，
    // 投入 = 1000 + 200*0.5 = 1100
    final bk = back(s, 1100, 1050, '2026-12-08T10:00');

    final trip = s.crossBorderRoundTrip(bk)!;
    expect(trip.outbounds.length, 2);
    expect(trip.spentCny, closeTo(1100, 0.01));
    expect(trip.receivedCny, closeTo(1050, 0.01));
    expect(trip.diff, closeTo(-50, 0.01));
  });

  test('单笔去程行为保持不变（回归）', () {
    final s = _c().store!;
    final out = outHub(s, 'out1', 10000, 10800, '2026-12-01T10:00');
    final bk = back(s, 10800, 9700, '2026-12-08T10:00');
    final trip = s.crossBorderRoundTrip(bk)!;
    expect(trip.multi, isFalse);
    expect(trip.outbound.id, out.id);
    expect(trip.spentCny, closeTo(10000, 0.01));
    expect(trip.diff, closeTo(-300, 0.01));
  });

  test('换汇盈亏总账：汇总多笔回程的投入、到账与累计盈亏', () {
    final s = _c().store!;
    // 第一次往返：投 1000 → 回 1100（赚 100）
    outHub(s, 'out1', 1000, 1000, '2026-11-01T10:00');
    back(s, 1000, 1100, '2026-11-08T10:00');
    // 第二次往返：投 1000 → 回 900（亏 100）
    outHub(s, 'out2', 1000, 1000, '2026-12-01T10:00');
    back(s, 1000, 900, '2026-12-08T10:00');

    final ledger = s.crossBorderPnlLedger();
    expect(ledger.trips.length, 2, reason: '应有两笔回程');
    expect(ledger.spentCny, closeTo(2000, 0.01));
    expect(ledger.receivedCny, closeTo(2000, 0.01));
    expect(ledger.diff, closeTo(0, 0.01), reason: '赚 100 与亏 100 抵消');
    // 按回程日期倒序：12-08 在前
    expect(ledger.trips.first.inbound.date.startsWith('2026-12-08'), isTrue);
  });

  test('换汇盈亏总账：无回程时为空', () {
    final s = _c().store!;
    outHub(s, 'out1', 1000, 1000, '2026-12-01T10:00'); // 只有去程
    final ledger = s.crossBorderPnlLedger();
    expect(ledger.isEmpty, isTrue);
  });
}
