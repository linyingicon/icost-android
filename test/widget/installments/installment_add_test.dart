import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/automation/presentation/pages/recurring_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 1400);
  t.view.devicePixelRatio = 1.0;
  await t.pump();
}

/// 走完「点 + → 填表 → 保存」流程，返回是否成功写入一笔分期。
Future<bool> _addViaUI(
  WidgetTester tester, {
  required String tab,
  required String name,
}) async {
  // 切到目标 tab（分段控件与区块标题同名，取第一个）
  await tester.tap(find.text(tab).first);
  await tester.pumpAndSettle(const Duration(milliseconds: 200));

  // 右上角的 + （RecurringPage 的 pageAction）
  await tester.tap(find.byIcon(Icons.add).first);
  await tester.pumpAndSettle(const Duration(milliseconds: 300));

  // 新表单页：名称是第 1 个输入框，本金是第 2 个
  expect(find.text('新增分期'), findsOneWidget);
  final fields = find.byType(TextField);
  await tester.enterText(fields.at(0), name);
  await tester.enterText(fields.at(1), '12000');
  await tester.pumpAndSettle(const Duration(milliseconds: 100));

  await tester.tap(find.text('创建分期'));
  await tester.pumpAndSettle(const Duration(milliseconds: 300));
  return true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('分期新增', () {
    testWidgets('账单分期选信用卡与欠款金额，不出现分类', (tester) async {
      await _size(tester);
      final c = _c();
      await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: RecurringPage(controller: c))));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));

      await tester.tap(find.text('账单分期').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      await tester.tap(find.byIcon(Icons.add).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      expect(find.text('信用卡'), findsOneWidget);
      expect(find.text('欠款金额'), findsOneWidget);
      expect(find.text('分类'), findsNothing, reason: '账单分期不按物品分类');
      expect(find.text('扣款账户'), findsNothing);

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '招行账单分期');
      await tester.enterText(fields.at(1), '6000');
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('创建分期'));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      final items = c.store!.state.periodic
          .where((p) => '${p['name']}' == '招行账单分期')
          .toList();
      expect(items.length, 1);
      expect('${items.first['kind']}', 'bill');
      expect('${items.first['catId'] ?? ''}', '', reason: '账单分期没有分类');
      expect(
          '${items.first['accountId']}', '${items.first['liabilityAccountId']}',
          reason: '账单分期的信用卡同时作为负债账户');
      expect('${items.first['mode']}', 'accrual');
    });

    testWidgets('消费分期新增后写入 consume 类并在列表可见', (tester) async {
      await _size(tester);
      final c = _c();
      await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: RecurringPage(controller: c))));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));

      await _addViaUI(tester, tab: '消费分期', name: '电脑分期');

      final items = c.store!.state.periodic
          .where((p) => '${p['name']}' == '电脑分期')
          .toList();
      expect(items.length, 1, reason: '消费分期新增应写入一条 periodic');
      expect('${items.first['kind']}', 'consume', reason: '消费分期应归类为 consume');
      expect(find.text('电脑分期'), findsOneWidget, reason: '新增后消费分期列表应可见');
    });
  });
}
