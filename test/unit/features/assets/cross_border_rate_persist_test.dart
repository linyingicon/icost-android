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
  Record outHub(Store s, double cny, double hkd, String date) {
    return s.addRecord({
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

  test('多笔去程整体汇率自动落库：回程记录与全局状态都保存', () {
    final s = _c().store!;
    // 两笔去程汇率不同：1:1 与 190:200
    outHub(s, 1000, 1000, '2026-12-01T10:00');
    outHub(s, 190, 200, '2026-12-03T10:00');
    final bk = back(s, 1200, 1100, '2026-12-08T10:00');

    final trip = s.crossBorderRoundTrip(bk)!;
    expect(trip.multi, isTrue);
    expect(trip.outRate, closeTo(1200 / 1190, 0.000001));

    // 回程记录上落库整体汇率快照
    expect(bk.raw['xborderTripOutRate'], isA<num>());
    expect((bk.raw['xborderTripOutRate'] as num).toDouble(),
        closeTo(1200 / 1190, 0.000001));
    expect(
        (bk.raw['xborderTripSpentCny'] as num).toDouble(), closeTo(1190, 0.01));
    expect((bk.raw['xborderTripOutIds'] as List).length, 2);
    expect(bk.raw['xborderTripSavedAt'], isNotEmpty);

    // 全局最近汇率落库
    final saved = s.savedTripRate()!;
    expect(
        (saved['outRate'] as num).toDouble(), closeTo(1200 / 1190, 0.000001));
    expect(saved['backId'], bk.id);
    expect(s.savedCrossBorderTripRate(), closeTo(1200 / 1190, 0.000001));
  });

  test('去程记录删除后，新回程复用已保存整体汇率继续计算损益', () {
    final s = _c().store!;
    final o1 = outHub(s, 1000, 1000, '2026-12-01T10:00');
    final o2 = outHub(s, 190, 200, '2026-12-03T10:00');
    final bk1 = back(s, 1200, 1100, '2026-12-08T10:00');
    final trip1 = s.crossBorderRoundTrip(bk1)!;
    final savedRate = trip1.outRate; // ~1.0084 HKD / CNY

    // 模拟去程记录被删除：仍有已保存的整体汇率可复用
    expect(s.deleteRecord(o1.id), isTrue);
    expect(s.deleteRecord(o2.id), isTrue);

    final bk2 = back(s, 1000, 900, '2026-12-15T10:00');
    final trip2 = s.crossBorderRoundTrip(bk2)!;
    expect(trip2.fromSaved, isTrue, reason: '无可匹配去程时应复用已保存汇率');
    expect(trip2.savedAt, isNotEmpty);
    expect(trip2.spentCny, closeTo(1000 / savedRate, 0.01),
        reason: '投入人民币 = 港币 / 已保存整体汇率');
    expect(trip2.receivedCny, closeTo(900, 0.01));
    expect(trip2.diff, closeTo(900 - 1000 / savedRate, 0.02));
  });

  test('单笔去程也会落库整体汇率（回归）', () {
    final s = _c().store!;
    outHub(s, 10000, 10800, '2026-12-01T10:00');
    final bk = back(s, 10800, 9700, '2026-12-08T10:00');
    final trip = s.crossBorderRoundTrip(bk)!;
    expect(trip.multi, isFalse);
    expect(trip.fromSaved, isFalse);
    expect(s.savedTripRate(), isNotNull);
    expect((bk.raw['xborderTripOutRate'] as num).toDouble(),
        closeTo(trip.outRate, 0.000001));
  });

  test('预览用的临时记录不触发落库，不污染全局状态', () {
    final s = _c().store!;
    outHub(s, 1000, 1000, '2026-12-01T10:00');
    final preview = Record({
      'id': '__preview__',
      'type': 'transfer',
      'accountId': 'hsbc',
      'toAccountId': 'cmb',
      'currency': 'HKD',
      'toCurrency': 'CNY',
      'amount': 1000,
      'toAmount': 900,
      'date': '2026-12-08T10:00',
    });
    final trip = s.crossBorderRoundTrip(preview)!;
    expect(trip.fromSaved, isFalse);
    expect(s.savedTripRate(), isNull, reason: '临时预览记录不应写入全局汇率');
  });
}
