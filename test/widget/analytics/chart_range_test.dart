import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/app/app_shell.dart';
import 'package:youshu_app/features/analytics/presentation/pages/charts_page.dart';

AppController _controller() {
  final data = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(data));
  return c;
}

Future<ChartsPageState> _bootRange(WidgetTester t, AppController c) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
  await t
      .pumpWidget(MaterialApp(home: AppShell(controller: c, initialIndex: 3)));
  await t.pumpAndSettle(const Duration(milliseconds: 300));
  // 切到「范围」tab（图表页里的分段控件）
  await t.tap(find.text('范围'));
  await t.pumpAndSettle(const Duration(milliseconds: 200));
  final state = t.state<ChartsPageState>(find.byType(ChartsPage));
  return state;
}

void main() {
  testWidgets('切到范围 tab 显示起止日期按钮（默认近 7 天）', (tester) async {
    final c = _controller();
    final state = await _bootRange(tester, c);
    // 两个日期按钮（M/d 格式）+ 波浪号
    expect(state.rangeFrom, isNotEmpty);
    expect(state.rangeTo, isNotEmpty);
    expect(tester.takeException(), isNull);
    expect(find.text('~'), findsOneWidget, reason: '起止之间应有波浪号');
    // 默认跨度为 7 天
    expect(state.rangeDays, 7, reason: '范围默认近 7 天，对齐 Web');
    // 起 <= 止
    expect(state.rangeFrom.compareTo(state.rangeTo) <= 0, isTrue);
  });

  testWidgets('改起始日期后统计只纳入范围内账单（闭区间）', (tester) async {
    final c = _controller();
    final state = await _bootRange(tester, c);

    // 直接设置一个窄范围：只取某一天，验证统计口径
    final anyDate = c.store!.state.records
        .where((r) => r.type == 'expense')
        .first
        .date
        .substring(0, 10);
    state.setRangeForTest(anyDate, anyDate);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    final inRange = state.recordsForTest();
    expect(inRange.every((r) {
      final d = r.date.substring(0, 10);
      return d.compareTo(anyDate) >= 0 && d.compareTo(anyDate) <= 0;
    }), isTrue, reason: '统计只纳入 [from,to] 闭区间内的账单');
    expect(inRange.isNotEmpty, isTrue, reason: '该日期应有账单');
  });

  testWidgets('起止日期自动纠正：起始晚于结束则对齐', (tester) async {
    final c = _controller();
    final state = await _bootRange(tester, c);
    // 把起始设为比结束更晚，应自动把结束拉到起始
    state.applyFromForTest('2099-01-01');
    await tester.pumpAndSettle(const Duration(milliseconds: 150));
    expect(state.rangeFrom, '2099-01-01');
    expect(state.rangeTo, '2099-01-01', reason: '起始 > 结束时结束应对齐到起始');
  });

  testWidgets('点击日期按钮弹出日期选择器', (tester) async {
    final c = _controller();
    await _bootRange(tester, c);
    // 点击起始日期按钮（M/d 文本），应弹出日期选择器
    // 起始按钮是 Row 里第一个可点击的 M/d 文本
    final state = tester.state<ChartsPageState>(find.byType(ChartsPage));
    final parts = state.rangeFrom.split('-');
    await tester.tap(find.text('${parts[1]}/${parts[2]}'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.byType(CupertinoDatePicker), findsOneWidget,
        reason: '点日期按钮应弹出日期滚轮');
  });

  testWidgets('左右平移保持跨度不变', (tester) async {
    final c = _controller();
    final state = await _bootRange(tester, c);
    final from0 = state.rangeFrom;
    final to0 = state.rangeTo;
    final days0 = state.rangeDays;
    state.shiftForTest(1);
    await tester.pumpAndSettle(const Duration(milliseconds: 150));
    expect(state.rangeDays, days0, reason: '平移后跨度不变');
    expect(state.rangeFrom.compareTo(from0) > 0, isTrue, reason: '右移起始日期变大');
    expect(state.rangeTo.compareTo(to0) > 0, isTrue, reason: '右移结束日期变大');
  });
}
