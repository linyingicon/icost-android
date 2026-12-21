import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/features/dashboard/presentation/pages/review_page.dart';

Store _store() => Store(IcostState.fromJson(
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>));

Map<String, dynamic> _expense(num amount, String catId, String date,
        {String note = ''}) =>
    {
      'type': 'expense',
      'amount': amount,
      'currency': 'CNY',
      'accountId': 'cmb',
      'catId': catId,
      'date': date,
      'note': note,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('月度洞察', () {
    test('分类环比涨幅超过 30% 时生成洞察', () {
      final s = _store();
      s.state.raw['records'] = [];
      s.addRecord(_expense(1000, 'shopping', '2026-11-10T10:00'));
      s.addRecord(_expense(1500, 'shopping', '2026-12-10T10:00'));

      final insights = s.reviewInsights('2026-12');
      final cat = insights.firstWhere((x) => x.key == 'category');
      expect(cat.title, contains('购物'));
      expect(cat.title, contains('50%'));
      expect(cat.amount, 500);
    });

    test('涨幅不足 30% 或基数太小不提示', () {
      final s = _store();
      s.state.raw['records'] = [];
      s.addRecord(_expense(1000, 'shopping', '2026-11-10T10:00'));
      s.addRecord(_expense(1100, 'shopping', '2026-12-10T10:00'));
      s.addRecord(_expense(50, 'food', '2026-11-11T10:00'));
      s.addRecord(_expense(500, 'food', '2026-12-11T10:00'));

      final insights = s.reviewInsights('2026-12');
      expect(insights.where((x) => x.key == 'category'), isEmpty);
    });

    test('最大单笔超过均单笔 3 倍时提示大额支出', () {
      final s = _store();
      s.state.raw['records'] = [];
      for (var i = 0; i < 4; i++) {
        s.addRecord(_expense(100, 'food', '2026-12-0${i + 1}T10:00'));
      }
      s.addRecord(_expense(1000, 'food', '2026-12-05T10:00', note: '买手机'));

      final insights = s.reviewInsights('2026-12');
      final big = insights.firstWhere((x) => x.key == 'big_one');
      expect(big.title, contains('买手机'));
      expect(big.amount, 1000);
    });

    test('本期支出高于收入时提示收支为负', () {
      final s = _store();
      s.state.raw['records'] = [];
      s.addRecord(_expense(500, 'food', '2026-12-02T10:00'));
      s.addRecord({
        'type': 'income',
        'amount': 200,
        'currency': 'CNY',
        'accountId': 'cmb',
        'catId': 'salary',
        'date': '2026-12-03T10:00',
      });

      final insights = s.reviewInsights('2026-12');
      final deficit = insights.firstWhere((x) => x.key == 'deficit');
      expect(deficit.amount, 300);
      expect(deficit.warn, isTrue);
    });
  });

  group('最大单笔名称', () {
    testWidgets('无备注时显示分类中文名而非原始 catId', (t) async {
      // 固定月份，避免跨月运行导致用例不稳定
      fixedMonth = '2026-12';
      addTearDown(() => fixedMonth = null);

      final c = AppController();
      c.replaceState(IcostState.fromJson(
          jsonDecode(File('assets/sample_state.json').readAsStringSync())
              as Map<String, dynamic>));
      final s = c.store!;
      s.state.raw['records'] = [];
      // 两笔小额 + 一笔无备注的最大单笔（catId 为英文 id）
      s.addRecord(_expense(50, 'food', '2026-12-02T10:00'));
      s.addRecord(_expense(80, 'shopping', '2026-12-03T10:00'));
      s.addRecord(_expense(120, 'food_dinner', '2026-12-04T20:11'));

      await t.pumpWidget(MaterialApp(home: ReviewPage(controller: c)));
      await t.pumpAndSettle();

      // 回归：此前 note 为空时直接回退显示原始 catId（food_dinner）
      expect(find.text('晚餐'), findsOneWidget);
      expect(find.text('food_dinner'), findsNothing);
    });
  });

  group('回顾页模式切换', () {
    testWidgets('从按月切到按年不崩溃并显示年份', (t) async {
      final c = AppController();
      c.replaceState(IcostState.fromJson(
          jsonDecode(File('assets/sample_state.json').readAsStringSync())
              as Map<String, dynamic>));
      await t.pumpWidget(MaterialApp(home: ReviewPage(controller: c)));
      await t.pumpAndSettle();

      // 回归：此前切「按年」时期间仍为 '2026-12'，int.parse 抛异常导致灰屏
      await t.tap(find.text('按年'));
      await t.pumpAndSettle();

      expect(t.takeException(), isNull);
      expect(find.textContaining('年'), findsWidgets);
    });
  });
}
