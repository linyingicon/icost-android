import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/stats_background.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('P2 C11：后台统计与主线程 Store.summary 口径一致', () async {
    final s = _c().store!;
    final recs = s.currentLedgerRecords();
    final stats = s.statRecords(recs);
    final sum = s.summary(stats);

    final args = StatsArgs(
      records: [for (final r in recs) Map<String, dynamic>.from(r.raw)],
      base: s.baseCurrency(),
      rates: {
        for (final e in s.state.settings.rates.entries)
          e.key: e.value.toDouble()
      },
      autoRates: {
        for (final e
            in (s.state.settings.autoRates?['rates'] as Map<String, dynamic>?)
                    ?.entries ??
                const <MapEntry<String, dynamic>>[])
          e.key: (e.value as num).toDouble()
      },
      pendingIds: s.pendingParentIds(),
    );
    final bg = await computeStatsAsync(args);

    expect(bg.expense, closeTo(sum.expense, 0.02), reason: '后台支出与主线程口径一致');
    expect(bg.income, closeTo(sum.income, 0.02), reason: '后台收入与主线程口径一致');
    expect(bg.transfer, closeTo(sum.transfer, 0.02), reason: '后台转账与主线程口径一致');
    expect(bg.balance, closeTo(sum.balance, 0.02));
  });

  test('P2 C11：后台统计排除不计收支/未到账/已退款记录', () async {
    final records = <Map<String, dynamic>>[
      {
        'type': 'expense',
        'amount': 100,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'a'
      },
      {
        'type': 'expense',
        'amount': 50,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'a',
        'excludeFromStats': true
      },
      {
        'type': 'expense',
        'amount': 200,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'a',
        'refunded': true
      },
      {
        'type': 'expense',
        'amount': 80,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'a',
        'pendingSettlement': true
      },
      {
        'type': 'income',
        'amount': 1000,
        'currency': 'CNY',
        'catId': 'salary',
        'accountId': 'a'
      },
      {
        'type': 'income',
        'amount': 30,
        'currency': 'CNY',
        'catId': 'refund',
        'accountId': 'a'
      },
    ];
    final result = computeStatsInBackground({
      'records': records,
      'base': 'CNY',
      'rates': <String, double>{},
      'pendingIds': <String>[],
    });
    expect(result.expense, 100, reason: '仅一笔有效支出');
    expect(result.income, 1000, reason: '退款收入与已退款原单抵消');
    expect(result.counted, 2);
    expect(result.byCategory['food'], 100);
  });

  test('P2 C11：后台多币种按汇率折本位币', () async {
    final records = <Map<String, dynamic>>[
      {
        'type': 'expense',
        'amount': 100,
        'currency': 'HKD',
        'catId': 'food',
        'accountId': 'a'
      },
    ];
    final result = computeStatsInBackground({
      'records': records,
      'base': 'CNY',
      'rates': <String, double>{'HKD': 0.9},
      'pendingIds': <String>[],
    });
    expect(result.expense, 90, reason: '100 HKD × 0.9 = 90 CNY');
  });
}
