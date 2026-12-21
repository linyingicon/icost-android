import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/records/presentation/pages/record_detail_page.dart';

AppController _c() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  test('回程与去程配对：算出人民币往返损益（亏）', () {
    final s = _c().store!;
    final out = s.addRecord({
      'type': 'transfer',
      'amount': 10000,
      'currency': 'CNY',
      'catId': 'other',
      'accountId': 'cmb',
      'toAccountId': 'hsbc',
      'toCurrency': 'HKD',
      'toAmount': 10800,
      'date': '2026-12-01T10:00',
      'tagIds': <String>[],
    });
    final back = s.addRecord({
      'type': 'transfer',
      'amount': 10800,
      'currency': 'HKD',
      'catId': 'other',
      'accountId': 'hsbc',
      'toAccountId': 'cmb',
      'toCurrency': 'CNY',
      'toAmount': 9700,
      'date': '2026-12-08T10:00',
      'tagIds': <String>[],
    });
    final trip = s.crossBorderRoundTrip(back);
    expect(trip, isNotNull);
    expect(trip!.outbound.id, out.id);
    expect(trip.spentCny, closeTo(10000, 0.01));
    expect(trip.receivedCny, closeTo(9700, 0.01));
    expect(trip.diff, closeTo(-300, 0.01));
    expect(trip.diffPct, closeTo(-3, 0.01));
    expect(trip.partial, isFalse);
  });

  test('回程只转回部分港币：按港币占比折算去程投入', () {
    final s = _c().store!;
    s.addRecord({
      'type': 'transfer',
      'amount': 10000,
      'currency': 'CNY',
      'catId': 'other',
      'accountId': 'cmb',
      'toAccountId': 'hsbc',
      'toCurrency': 'HKD',
      'toAmount': 10800,
      'date': '2026-12-01T10:00',
      'tagIds': <String>[],
    });
    final back = s.addRecord({
      'type': 'transfer',
      'amount': 5400,
      'currency': 'HKD',
      'catId': 'other',
      'accountId': 'hsbc',
      'toAccountId': 'cmb',
      'toCurrency': 'CNY',
      'toAmount': 4960,
      'date': '2026-12-08T10:00',
      'tagIds': <String>[],
    });
    final trip = s.crossBorderRoundTrip(back)!;
    expect(trip.spentCny, closeTo(5000, 0.01));
    expect(trip.receivedCny, closeTo(4960, 0.01));
    expect(trip.diff, closeTo(-40, 0.01));
    expect(trip.partial, isTrue);
  });

  test('回程赚了：差额为正', () {
    final s = _c().store!;
    s.addRecord({
      'type': 'transfer',
      'amount': 10000,
      'currency': 'CNY',
      'catId': 'other',
      'accountId': 'cmb',
      'toAccountId': 'hsbc',
      'toCurrency': 'HKD',
      'toAmount': 10800,
      'date': '2026-12-01T10:00',
      'tagIds': <String>[],
    });
    final back = s.addRecord({
      'type': 'transfer',
      'amount': 10800,
      'currency': 'HKD',
      'catId': 'other',
      'accountId': 'hsbc',
      'toAccountId': 'cmb',
      'toCurrency': 'CNY',
      'toAmount': 10200,
      'date': '2026-12-08T10:00',
      'tagIds': <String>[],
    });
    final trip = s.crossBorderRoundTrip(back)!;
    expect(trip.diff, closeTo(200, 0.01));
    expect(trip.diffPct, closeTo(2, 0.01));
  });

  testWidgets('回程账单详情显示往返损益', (t) async {
    t.view.physicalSize = const Size(800, 1200);
    t.view.devicePixelRatio = 1.0;
    addTearDown(() => t.view.reset());
    final c = _c();
    final back = c.store!.addRecord({
      'type': 'transfer',
      'amount': 10800,
      'currency': 'HKD',
      'catId': 'other',
      'accountId': 'hsbc',
      'toAccountId': 'cmb',
      'toCurrency': 'CNY',
      'toAmount': 9700,
      'date': '2026-12-08T10:00',
      'tagIds': <String>[],
    });
    c.store!.addRecord({
      'type': 'transfer',
      'amount': 10000,
      'currency': 'CNY',
      'catId': 'other',
      'accountId': 'cmb',
      'toAccountId': 'hsbc',
      'toCurrency': 'HKD',
      'toAmount': 10800,
      'date': '2026-12-01T10:00',
      'tagIds': <String>[],
    });
    c.commit();
    await t.pumpWidget(
        MaterialApp(home: RecordDetailPage(controller: c, recordId: back.id)));
    await t.pumpAndSettle(const Duration(milliseconds: 250));

    expect(find.text('往返损益'), findsWidgets);
    expect(find.text('去程投入'), findsOneWidget);
    expect(find.text('本次到账'), findsOneWidget);
    expect(find.textContaining('¥300.00'), findsWidgets);
    expect(find.textContaining('3.00%'), findsWidgets);
  });
}
