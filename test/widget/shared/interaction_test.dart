import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/app/app_shell.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';

AppController _controller() {
  final data = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(data));
  return c;
}

Future<void> _boot(WidgetTester t, {int tab = 0}) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
  await t.pumpWidget(MaterialApp(
      home: AppShell(controller: _controller(), initialIndex: tab)));
  await t.pump(const Duration(milliseconds: 200));
}

/// 执行一个动作后，检查是否产生了异常（渲染溢出也算）
Future<String?> _act(WidgetTester t, Future<void> Function() action) async {
  try {
    await action();
    await t.pump(const Duration(milliseconds: 200));
    final ex = t.takeException();
    return ex?.toString().split('\n').first;
  } catch (e) {
    return e.toString().split('\n').first;
  }
}

void main() {
  testWidgets('默认账单页无溢出', (tester) async {
    await _boot(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('打开收支日历无溢出', (tester) async {
    await _boot(tester);
    final e = await _act(tester, () => tester.tap(find.text('收支日历')));
    expect(e, isNull, reason: '打开日历: $e');
  });

  testWidgets('打开筛选面板无溢出', (tester) async {
    await _boot(tester);
    final e = await _act(tester, () => tester.tap(find.text('筛选')));
    expect(e, isNull, reason: '打开筛选: $e');
  });

  testWidgets('切换汇总卡片无溢出', (tester) async {
    await _boot(tester);
    final e = await _act(tester, () => tester.tap(find.text('总支出')));
    expect(e, isNull, reason: '切汇总: $e');
  });

  testWidgets('点第一条账单详情无溢出', (tester) async {
    fixedMonth = '2026-11'; // 示例数据固定在 2026-11
    addTearDown(() => fixedMonth = null);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());
    final c = _controller();
    await tester.pumpWidget(MaterialApp(home: BillsPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.text('早餐').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull, reason: '账单详情无溢出');
  });

  testWidgets('搜索输入无溢出', (tester) async {
    await _boot(tester);
    final e = await _act(
        tester, () => tester.enterText(find.byType(TextField).first, '餐'));
    expect(e, isNull, reason: '搜索: $e');
  });

  testWidgets('资产页默认无溢出', (tester) async {
    await _boot(tester, tab: 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('图表页默认无溢出', (tester) async {
    await _boot(tester, tab: 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('图表切换范围无溢出', (tester) async {
    await _boot(tester, tab: 3);
    for (final label in ['周', '年', '全部']) {
      final e = await _act(tester, () => tester.tap(find.text(label)));
      expect(e, isNull, reason: '图表范围 $label: $e');
    }
  });

  testWidgets('存钱页默认无溢出', (tester) async {
    await _boot(tester, tab: 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('我的页默认无溢出', (tester) async {
    await _boot(tester);
    final e = await _act(
        tester, () => tester.tap(find.byKey(const Key('home-avatar'))));
    expect(e, isNull, reason: '我的页: $e');
  });

  testWidgets('记账编辑器默认无溢出', (tester) async {
    await _boot(tester);
    final e = await _act(tester, () => tester.tap(find.byIcon(Icons.add)));
    expect(e, isNull, reason: '编辑器: $e');
  });

  testWidgets('底栏没有「我的」，点头像进入后可返回', (tester) async {
    await _boot(tester);
    // 底栏只有 账单 / 资产 / 存钱 / 图表 + 记账
    expect(find.text('我的'), findsNothing);
    expect(find.text('记账'), findsOneWidget);

    await tester.tap(find.byKey(const Key('home-avatar')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('我的'), findsOneWidget);

    // 左上角返回
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('我的'), findsNothing);
    expect(find.byKey(const Key('home-avatar')), findsOneWidget);
  });
}
