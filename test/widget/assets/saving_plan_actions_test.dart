import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/assets/presentation/pages/savings_page.dart';

AppController _controller() {
  final data = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(data));
  return c;
}

Future<void> _openPlanSheet(WidgetTester t, AppController c) async {
  // v1.6.7 的存钱页改为懒加载 SliverList，计划卡片在财务概览与模板网格之后。
  // 放大测试视口，保证计划卡片已进入构建范围，再用原有交互断言。
  t.view.physicalSize = const Size(390, 1600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
  await t.pumpWidget(MaterialApp(home: SavingsPage(controller: c)));
  await t.pumpAndSettle();
  await t.tap(find.text('换手机').first);
  await t.pumpAndSettle();
  expect(find.text('归档计划'), findsOneWidget);
}

void main() {
  testWidgets('存钱计划 · 归档 / 恢复真正写入', (tester) async {
    final c = _controller();
    await _openPlanSheet(tester, c);
    await tester.tap(find.text('归档计划'));
    await tester.pumpAndSettle();
    final p = c.store!.state.savingPlans.firstWhere((x) => x['id'] == 'sp1');
    expect(p['archived'], true, reason: '归档后必须写入 raw state');

    // 已归档入口恢复
    await tester.tap(find.textContaining('已归档计划'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复'));
    await tester.pumpAndSettle();
    final p2 = c.store!.state.savingPlans.firstWhere((x) => x['id'] == 'sp1');
    expect(p2['archived'], false, reason: '恢复后必须写回');
  });

  testWidgets('存钱计划 · 重命名 / 改目标真正写入', (tester) async {
    final c = _controller();
    await _openPlanSheet(tester, c);
    await tester.tap(find.text('重命名 / 改目标'));
    await tester.pumpAndSettle();
    expect(find.text('编辑存钱计划'), findsOneWidget);
    final nameField = find.widgetWithText(TextField, '名称');
    await tester.enterText(nameField, '新手机');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    final p = c.store!.state.savingPlans.firstWhere((x) => x['id'] == 'sp1');
    expect(p['name'], '新手机', reason: '重命名必须写入 raw state');
  });

  testWidgets('存钱计划 · 存入一笔生成账单并累计 saved', (tester) async {
    final c = _controller();
    await _openPlanSheet(tester, c);
    final savedBefore =
        c.store!.state.savingPlans.firstWhere((x) => x['id'] == 'sp1')['saved'];
    await tester.tap(find.text('存入一笔'));
    await tester.pumpAndSettle();
    // 标签已移到输入框外侧，弹窗内只有一个金额输入框
    await tester.enterText(find.byType(TextField).last, '100');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    final p = c.store!.state.savingPlans.firstWhere((x) => x['id'] == 'sp1');
    expect(p['saved'], savedBefore + 100, reason: '存入后 saved 必须累计');
    final deposits = (p['deposits'] as List?) ?? const [];
    expect(deposits.length, 1, reason: '必须留下一笔存入记录');
  });

  testWidgets('存钱计划 · 删除计划真正移除', (tester) async {
    final c = _controller();
    await _openPlanSheet(tester, c);
    await tester.tap(find.text('删除计划'));
    await tester.pumpAndSettle();
    expect(find.text('删除存钱计划'), findsOneWidget);
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(c.store!.state.savingPlans.any((x) => x['id'] == 'sp1'), isFalse,
        reason: '删除后计划必须从 raw state 移除');
  });
}
