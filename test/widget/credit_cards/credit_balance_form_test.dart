import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/shared/widgets/forms/keypad.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 1600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

/// label 是独立 Text， TextField 在其同层，按 label 定位到容器再取输入框
Future<void> _enter(WidgetTester t, String label, String text) async {
  final labelFinder = find.text(label);
  expect(labelFinder, findsOneWidget, reason: '找不到字段标签 $label');
  final container =
      find.ancestor(of: labelFinder, matching: find.byType(Container)).first;
  final field =
      find.descendant(of: container, matching: find.byType(TextField)).first;
  await t.enterText(field, text);
}

/// 拆出来的单币种信用卡账户：编辑时仍走「当前欠款 / 剩余额度」逻辑。
Account _singleCurrencyCard(AppController c, {num balance = 0, num limit = 0}) {
  return c.store!.addAccount({
    'name': '汇丰信用卡 人民币',
    'type': 'credit',
    'currency': 'CNY',
    'balance': balance,
    'limit': limit,
    'region': 'hk',
    'multiCur': false,
    'singleCurrency': true,
    'subs': [
      {'code': 'CNY', 'balance': balance, 'limit': limit}
    ],
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('单币种信用卡表单：当前欠款与剩余额度分开显示，剩余=额度-欠款', (tester) async {
    await _size(tester);
    final c = _c();
    final card = _singleCurrencyCard(c);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: AccountFormSheet(controller: c, account: card),
    )));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('当前欠款'), findsOneWidget);
    expect(find.text('剩余额度 / 各币种欠款'), findsOneWidget);

    await _enter(tester, '当前欠款', '6900');
    await _enter(tester, '总信用额度', '20000');
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    expect(find.text('剩余 13100'), findsOneWidget,
        reason: '剩余额度应等于额度 20000 - 欠款 6900 = 13100');
  });

  testWidgets('单币种信用卡表单：剩余额度随欠款变化实时刷新', (tester) async {
    await _size(tester);
    final c = _c();
    final card = _singleCurrencyCard(c);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: AccountFormSheet(controller: c, account: card),
    )));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await _enter(tester, '总信用额度', '10000');
    await _enter(tester, '当前欠款', '2500');
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.text('剩余 7500'), findsOneWidget);

    await _enter(tester, '当前欠款', '4000');
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.text('剩余 6000'), findsOneWidget);
  });

  testWidgets('单币种信用卡表单：欠款大于额度时剩余归零，不显示负数', (tester) async {
    await _size(tester);
    final c = _c();
    final card = _singleCurrencyCard(c);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: AccountFormSheet(controller: c, account: card),
    )));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await _enter(tester, '总信用额度', '5000');
    await _enter(tester, '当前欠款', '8000');
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.text('剩余 0'), findsOneWidget);
  });

  testWidgets('香港储蓄卡表单进入拆分：显示「各币种余额」，不出现剩余额度', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: AccountFormSheet(controller: c, preset: {
        'type': 'fund',
        'name': '汇丰银行(香港)储蓄卡',
        'icon': 'svg:card',
        'region': 'hk',
      }),
    )));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('各币种余额'), findsOneWidget);
    expect(find.text('剩余额度 / 各币种欠款'), findsNothing);
    expect(find.text('剩余额度'), findsNothing);
  });

  testWidgets('信用卡详情：显示当前欠款，点金额弹出计算器而非编辑表单', (tester) async {
    await _size(tester);
    final c = _c();
    final card = _singleCurrencyCard(c, balance: -3000, limit: 10000);
    await tester.pumpWidget(
        MaterialApp(home: AccountDetailPage(controller: c, account: card)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('当前欠款（CNY）'), findsOneWidget, reason: '信用卡详情标题应为当前欠款');
    expect(find.textContaining('账户余额'), findsNothing);

    // 点击大金额打开计算器
    await tester.tap(find.textContaining('3,000.00').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.byType(Keypad), findsOneWidget, reason: '应弹出计算器');
    expect(find.byType(AccountFormSheet), findsNothing, reason: '不应打开完整表单');
  });

  testWidgets('信用卡溢缴款打开计算器：以负数回显（负=溢缴款）', (tester) async {
    await _size(tester);
    final c = _c();
    // 底层正数 = 溢缴款 500
    final card = _singleCurrencyCard(c, balance: 500, limit: 10000);
    await tester.pumpWidget(
        MaterialApp(home: AccountDetailPage(controller: c, account: card)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('溢缴款（CNY）'), findsOneWidget);
    // 点击金额打开计算器
    await tester.tap(find.textContaining('500.00').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.byType(Keypad), findsOneWidget);

    // 输入框回显应为 -500（负号 + 数字），不再是正数 500
    final tf = tester.widget<TextField>(find.byType(TextField).first);
    expect(tf.controller!.text, '-500', reason: '溢缴款应以负数回显，负=溢缴款口径');
  });
}
