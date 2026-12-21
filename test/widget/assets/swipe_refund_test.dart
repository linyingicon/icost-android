import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/widgets/lists/swipe_actions.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<AppController> _boot(WidgetTester t) async {
  fixedMonth = '2026-11'; // 示例数据固定月份，避免跨月漂移
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
  final c = _c();
  await t.pumpWidget(MaterialApp(home: BillsPage(controller: c)));
  await t.pumpAndSettle(const Duration(milliseconds: 300));
  return c;
}

void main() {
  testWidgets('支出账单左滑有统一的「报销入账」入口，可选退款或报销', (tester) async {
    final c = await _boot(tester);
    final before = c.store!.state.records.firstWhere((r) => r.id == 'r001');
    expect(before.refunded, isFalse);
    expect(before.type, 'expense');

    // 所有 SwipeActions 里应存在「报销入账」动作按钮
    final entryBtns = find.descendant(
      of: find.byType(SwipeActions),
      matching: find.text('报销入账'),
    );
    expect(entryBtns, findsWidgets, reason: '支出账单应提供统一的报销入账入口');

    // 触发该动作，应弹出退款 / 报销二选一
    final wrap = find
        .ancestor(of: entryBtns.first, matching: find.byType(SwipeActions))
        .first;
    final state = tester.state<SwipeActionsState>(wrap);
    final entryAct = state.widget.actions.firstWhere((a) => a.label == '报销入账');
    entryAct.onTap();
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('退款'), findsWidgets, reason: '入口里应能选退款');
    expect(find.text('报销'), findsWidgets, reason: '入口里应能选报销');
  });

  testWidgets('转账账单左滑不出现报销入账入口', (tester) async {
    await _boot(tester);
    final wraps = find.byType(SwipeActions);
    final entryBtns = find.descendant(of: wraps, matching: find.text('报销入账'));
    expect(entryBtns.evaluate().length, lessThan(wraps.evaluate().length),
        reason: '非支出账单（收入/转账）不该有延迟到账按钮');
  });

  testWidgets('左滑编辑与删除动作存在', (tester) async {
    await _boot(tester);
    final wraps = find.byType(SwipeActions);
    expect(wraps, findsWidgets);
    final labels = tester
        .state<SwipeActionsState>(wraps.first)
        .widget
        .actions
        .map((a) => a.label)
        .toList();
    expect(labels, contains('编辑'));
    expect(labels, contains('删除'));
  });
}
