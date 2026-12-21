import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/app/app_shell.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';

/// 用示例数据启动，并按需覆盖设置项；验证设置真的改变了界面行为
AppController _controller(Map<String, dynamic> overrides) {
  final data = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final state = IcostState.fromJson(data);
  state.settings.raw.addAll(overrides);
  final c = AppController();
  c.replaceState(state);
  return c;
}

Future<void> _boot(WidgetTester t, Map<String, dynamic> overrides,
    {int tab = 0}) async {
  fixedMonth = '2026-11'; // 示例数据固定月份，避免跨月漂移
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
  await t.pumpWidget(MaterialApp(
      home: AppShell(controller: _controller(overrides), initialIndex: tab)));
  await t.pump(const Duration(milliseconds: 200));
}

/// 打开记账编辑器
Future<void> _openEditor(WidgetTester t) async {
  await t.tap(find.byIcon(Icons.add));
  await t.pumpAndSettle();
  expect(find.byType(EditorPage), findsOneWidget);
}

Finder _inEditor(String text) =>
    find.descendant(of: find.byType(EditorPage), matching: find.text(text));

void main() {
  testWidgets('关闭存钱后底栏不再出现「存钱」', (tester) async {
    await _boot(tester, {'savingEnabled': false});
    expect(find.text('存钱'), findsNothing);
    // 其余页签仍在
    expect(find.text('账单'), findsWidgets);
    expect(find.text('资产'), findsWidgets);
  });

  testWidgets('关闭资产后底栏不再出现「资产」，且不会落到空白页', (tester) async {
    await _boot(tester, {'assetsEnabled': false}, tab: 1);
    expect(find.text('资产'), findsNothing);
    // 停在资产页时回落到账单页
    expect(find.text('存钱'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('关闭退款后账单详情仍保留统一的报销入账入口', (tester) async {
    await _boot(tester, {'refundEnabled': false});
    await tester.tap(find.text('早餐').first);
    await tester.pumpAndSettle();
    // 退款 / 报销已经合并为一个入口，不再有单独的「申请退款」
    expect(find.text('申请退款'), findsNothing);
    expect(find.text('报销入账'), findsWidgets);
    expect(find.text('编辑'), findsOneWidget);
  });

  testWidgets('开启退款后账单详情出现报销入账入口', (tester) async {
    await _boot(tester, {'refundEnabled': true});
    await tester.tap(find.text('早餐').first);
    await tester.pumpAndSettle();
    expect(find.text('报销入账'), findsWidgets);
  });

  testWidgets('记一笔默认不选账户，需手动选择', (tester) async {
    await _boot(
        tester, {'priorityExpenseAccount': 'alipay', 'assetsEnabled': true});
    await _openEditor(tester);
    // 默认不预选账户，显示「选择账户」
    expect(_inEditor('选择账户'), findsOneWidget);
    expect(_inEditor('支付宝'), findsNothing);
    // 打开选择器后仍可正常手动选择
    await tester.tap(_inEditor('选择账户'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('支付宝').last);
    await tester.pumpAndSettle();
    expect(_inEditor('支付宝'), findsOneWidget);
  });

  testWidgets('隐藏账户默认不出现在记账选择器', (tester) async {
    await _boot(tester, {'showHiddenInEditor': false});
    await _openEditor(tester);
    await tester.tap(_inEditor('选择账户'));
    await tester.pumpAndSettle();
    expect(find.text('选择账户'), findsWidgets);
    expect(find.text('隐藏账户'), findsNothing);
  });

  testWidgets('开启「记账时可选隐藏账户」后，隐藏账户出现在选择器里', (tester) async {
    await _boot(tester, {'showHiddenInEditor': true});
    await _openEditor(tester);
    await tester.tap(_inEditor('选择账户'));
    await tester.pumpAndSettle();
    // 账户较多，隐藏账户排在末尾，先滚动到底部
    await tester.drag(find.byType(ListView).last, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('隐藏账户'), findsOneWidget);
    expect(find.text('已隐藏'), findsOneWidget);
  });

  testWidgets('关闭资产后记账可以选择「不选择账户」', (tester) async {
    await _boot(tester, {'assetsEnabled': false});
    await _openEditor(tester);
    // 打开账户选择器，多出「不选择账户」这一项
    await tester.tap(_inEditor('不选账户'));
    await tester.pumpAndSettle();
    expect(find.text('不选择账户'), findsOneWidget);
    await tester.tap(find.text('不选择账户'));
    await tester.pumpAndSettle();
    // 选完后工具行显示「不选账户」
    expect(_inEditor('不选账户'), findsOneWidget);
  });
}
