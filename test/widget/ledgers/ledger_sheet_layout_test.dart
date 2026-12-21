import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';
import 'package:youshu_app/features/ledgers/presentation/pages/ledgers_page.dart';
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
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

/// 打开账单页的「选择账本」弹层
Future<void> _openSheet(WidgetTester tester, AppController c) async {
  await tester.pumpWidget(MaterialApp(home: BillsPage(controller: c)));
  await tester.pumpAndSettle(const Duration(milliseconds: 300));
  await tester.tap(find.byIcon(Icons.swap_horiz).first);
  await tester.pumpAndSettle(const Duration(milliseconds: 300));
  expect(find.text('选择账本'), findsOneWidget);
}

void main() {
  testWidgets('选择账本弹层是干净布局：账本行无滑动删除、可直接点击切换', (tester) async {
    await _size(tester);
    final c = _c();
    await _openSheet(tester, c);

    // 弹层内账本行不再被 SwipeActions 包裹，不会有红色删除块与对勾叠加
    final travelWrap = find.ancestor(
      of: find.text('旅行账本').first,
      matching: find.byType(SwipeActions),
    );
    expect(travelWrap, findsNothing, reason: '账本行不应有滑动删除');

    // 当前账本仍有对勾标记（Web 的 check）
    expect(find.byIcon(Icons.check_circle), findsOneWidget);

    // 直接点非当前账本即可切换并关闭弹层
    final ledgerBefore = c.store!.state.ledger;
    await tester.tap(find.text('旅行账本').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(c.store!.state.ledger, isNot(ledgerBefore), reason: '点击非当前账本应切换');
  });

  testWidgets('删除账本入口保留在账本管理页（对齐 Web）', (tester) async {
    await _size(tester);
    final c = _c();
    // 直接进入账本管理页（profile 里的入口），确认删除能力仍在
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: Builder(
          builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => LedgersPage(controller: c))),
                child: const Text('go'),
              )),
    )));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('账本管理'), findsOneWidget);
    // 找到账本行的「更多」入口
    expect(find.byIcon(Icons.more_horiz), findsWidgets,
        reason: '账本管理页每行应有更多菜单（含删除）');
  });

  testWidgets('创建账本后仍停留在弹层且当前账本不变', (tester) async {
    await _size(tester);
    final c = _c();
    await _openSheet(tester, c);

    final ledgerBefore = c.store!.state.ledger;
    await tester.tap(find.text('新建账本'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField).last, '新账本A');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    expect(c.store!.state.ledgers.any((l) => l.name == '新账本A'), isTrue);
    expect(c.store!.state.ledger, ledgerBefore, reason: '创建后不跳转');
    expect(find.text('选择账本'), findsOneWidget, reason: '弹层保持打开');
    expect(find.text('新账本A'), findsOneWidget, reason: '新账本出现在列表');
  });
}
