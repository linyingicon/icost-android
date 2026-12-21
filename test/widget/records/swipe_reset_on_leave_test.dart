import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/app/app_shell.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/widgets/lists/swipe_actions.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(() => t.view.reset());
}

/// 左滑第一行的 SwipeActions，返回它的 state
Future<SwipeActionsState> _openFirst(WidgetTester t) async {
  final first = find.byType(SwipeActions).first;
  await t.drag(first, const Offset(-180, 0));
  await t.pumpAndSettle(const Duration(milliseconds: 250));
  return t.state<SwipeActionsState>(first);
}

void main() {
  fixedMonth = '2026-11'; // 示例数据固定在 2026-11
  testWidgets('左滑后触发全局复位广播 → 归位', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: BillsPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final state = await _openFirst(tester);
    expect(state.offset, lessThan(-1), reason: '前置：已左滑打开');

    resetAllSwipes();
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(state.offset, closeTo(0, 0.01), reason: '广播后应归位到未滑动状态');
  });

  testWidgets('左滑后切到别的页签再切回 → 账单行归位', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: AppShell(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final state = await _openFirst(tester);
    expect(state.offset, lessThan(-1), reason: '前置：账单行已左滑打开');

    // 切到「资产」页签
    await tester.tap(find.text('资产').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    expect(state.offset, closeTo(0, 0.01), reason: '切走页签后滑动行应归位');

    // 切回「账单」页签，行仍是关闭状态
    await tester.tap(find.text('账单').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    expect(state.offset, closeTo(0, 0.01), reason: '切回后不应残留滑动状态');
  });

  testWidgets('左滑后从底栏进入记账页（push）→ 账单行归位', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(
      navigatorObservers: [swipeRouteObserver],
      home: AppShell(controller: c),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final state = await _openFirst(tester);
    expect(state.offset, lessThan(-1), reason: '前置：账单行已左滑打开');

    // 底栏「记账」加号：_openEditor 主动广播 + 路由 observe 双保险
    await tester.tap(find.text('记账').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    expect(state.offset, closeTo(0, 0.01), reason: '打开记账页后滑动行应归位');
    expect(find.byType(EditorPage), findsOneWidget, reason: '确认已进入记账页');
  });

  testWidgets('左滑后点击顶栏头像进「我的」（push）→ 账单行归位', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(
      navigatorObservers: [swipeRouteObserver],
      home: AppShell(controller: c),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final state = await _openFirst(tester);
    expect(state.offset, lessThan(-1), reason: '前置：账单行已左滑打开');

    await tester.tap(find.byKey(const Key('home-avatar')));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    expect(state.offset, closeTo(0, 0.01), reason: '打开「我的」后滑动行应归位');
  });
}
