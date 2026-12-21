import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t, [Size s = const Size(390, 844)]) async {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  testWidgets('信用账户模板：欠款标签 + 额度/账单日/还款日', (tester) async {
    await _size(tester);
    final c = _c();
    // 直接用信用卡预设构造表单，避免类型页滚动定位
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: AccountFormSheet(controller: c, preset: {
        'type': 'credit',
        'name': '信用卡',
        'icon': 'svg:card',
      }),
    )));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('当前欠款'), findsOneWidget);
    expect(find.text('总信用额度'), findsOneWidget);
    expect(find.text('账单日'), findsOneWidget);
    expect(find.text('还款日期'), findsOneWidget);
    expect(find.text('卡等级（储蓄卡）'), findsNothing);
    // 名称占位符区分信用模板
    expect(find.text('如：建设银行信用卡 6688'), findsOneWidget);
  });

  testWidgets('储蓄账户模板：卡等级已移除，余额标签保留', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: AccountFormSheet(controller: c, preset: {
        'type': 'fund',
        'name': '储蓄卡',
        'icon': 'svg:card',
      }),
    )));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('账户余额'), findsOneWidget);
    expect(find.text('例如：交通银行储蓄卡'), findsOneWidget);
    expect(find.text('卡等级（储蓄卡）'), findsNothing);
    expect(find.text('一类卡'), findsNothing);
    expect(find.text('二类卡'), findsNothing);
    expect(find.text('三类卡'), findsNothing);
  });

  testWidgets('记账页类型切换是一行平铺按钮，非滑块', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: EditorPage(controller: c, defaultMonth: nowMonth())));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    // 三个类型按钮都在，且可切换
    expect(find.text('支出'), findsOneWidget);
    expect(find.text('收入'), findsOneWidget);
    expect(find.text('转账'), findsOneWidget);
    await tester.tap(find.text('收入'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('选择收入分类'), findsOneWidget);
    await tester.tap(find.text('转账'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('转账金额'), findsOneWidget);
  });
}
