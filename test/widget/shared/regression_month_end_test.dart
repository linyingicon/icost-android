import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/shared/widgets/charts/charts.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  // ============ ① TrendChart 标签行溢出 ============
  testWidgets('TrendChart 窄屏多标签不溢出', (tester) async {
    // 320 宽（最小常见屏宽）下塞 8 个日期标签，修复前 Row+spaceBetween 横向溢出 33px
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 320,
            child: TrendChart(
              values: const [1, 2, 3, 2, 4, 3, 5, 4],
              labels: const [
                '2026-04-30',
                '2026-05-31',
                '2026-06-30',
                '2026-07-31',
                '2026-08-31',
                '2026-09-30',
                '2026-10-31',
                '2026-11-30',
              ],
              area: true,
              height: 150,
              color: Colors.blue,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('TrendChart 单标签/双标签也正常', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 320,
            child: TrendChart(
              values: const [1, 2],
              labels: const ['2026-11-01', '2026-11-30'],
              height: 150,
              color: Colors.blue,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  // ============ ② 周期账单「月末最后一天」语义 ============
  group('周期账单月末语义', () {
    test('addPeriodicBill 不再把 30 钳成 28', () {
      final s = _c().store!;
      final p = s.addPeriodicBill({
        'name': '房租',
        'amount': 3000,
        'catId': 'house',
        'accountId': 'cmb',
        'freq': 'month',
        'day': 30,
        'interval': 1,
        'startDate': '2026-01-01',
      });
      expect(p['day'], 30);
    });

    test('day=30：30 号命中，2 月取月末最后一天', () {
      final s = _c().store!;
      final p = <String, dynamic>{
        'freq': 'month',
        'day': 30,
        'interval': 1,
        'startDate': '2026-01-01'
      };
      expect(s.periodicBillMatches(p, DateTime(2026, 11, 30)), isTrue);
      expect(s.periodicBillMatches(p, DateTime(2026, 11, 29)), isFalse);
      expect(s.periodicBillMatches(p, DateTime(2026, 12, 30)), isTrue);
      // 2027 年 2 月只有 28 天 → 28 号命中
      expect(s.periodicBillMatches(p, DateTime(2027, 2, 28)), isTrue);
      expect(s.periodicBillMatches(p, DateTime(2027, 2, 27)), isFalse);
    });

    test('day=31：每月都是月末最后一天', () {
      final s = _c().store!;
      final p = <String, dynamic>{
        'freq': 'month',
        'day': 31,
        'interval': 1,
        'startDate': '2026-01-01'
      };
      expect(
          s.periodicBillMatches(p, DateTime(2026, 11, 30)), isTrue); // 11 月最后一天
      expect(s.periodicBillMatches(p, DateTime(2026, 12, 31)), isTrue);
      expect(
          s.periodicBillMatches(p, DateTime(2027, 2, 28)), isTrue); // 2 月最后一天
      expect(s.periodicBillMatches(p, DateTime(2027, 4, 30)), isTrue);
      expect(s.periodicBillMatches(p, DateTime(2026, 12, 30)), isFalse);
    });

    test('day=28 的原行为不回归', () {
      final s = _c().store!;
      final p = <String, dynamic>{
        'freq': 'month',
        'day': 28,
        'interval': 1,
        'startDate': '2026-01-01'
      };
      expect(s.periodicBillMatches(p, DateTime(2026, 11, 28)), isTrue);
      expect(s.periodicBillMatches(p, DateTime(2026, 11, 30)), isFalse);
    });

    test('30 日房租在月末当天自动落账', () {
      final s = _c().store!;
      s.addPeriodicBill({
        'name': '房租',
        'amount': 3000,
        'catId': 'house',
        'accountId': 'cmb',
        'freq': 'month',
        'day': 30,
        'interval': 1,
        'startDate': '2026-01-01',
      });
      final before = s.state.records.length;
      // 2026-11-30 是月末（11 月 30 天）→ 命中
      expect(s.runPeriodic(at: DateTime(2026, 11, 30)), 1);
      expect(s.state.records.length, before + 1);
      expect(s.runPeriodic(at: DateTime(2026, 11, 30)), 0); // 同日不重复
    });

    test('31 日房租在 2 月按月末最后一天落账', () {
      final s = _c().store!;
      s.addPeriodicBill({
        'name': '月末房租',
        'amount': 3000,
        'catId': 'house',
        'accountId': 'cmb',
        'freq': 'month',
        'day': 31,
        'interval': 1,
        'startDate': '2026-01-01',
      });
      // 2 月 27 不落，2 月 28 落
      expect(s.runPeriodic(at: DateTime(2027, 2, 27)), 0);
      expect(s.runPeriodic(at: DateTime(2027, 2, 28)), 1);
    });

    test('updatePeriodicBill 支持改到 31', () {
      final s = _c().store!;
      final p = s.addPeriodicBill({
        'name': '房租',
        'amount': 3000,
        'catId': 'house',
        'accountId': 'cmb',
        'freq': 'month',
        'day': 15,
        'interval': 1,
        'startDate': '2026-01-01',
      });
      s.updatePeriodicBill('${p['id']}', {'day': 31});
      final now = s.periodicBillList.firstWhere((x) => x['id'] == p['id']);
      expect(now['day'], 31);
    });
  });
}
