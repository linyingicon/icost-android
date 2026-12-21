import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

// 输入框填入的是纯数字表达式（无千分位），与 _fillAllBalance 口径一致
String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : '$v';
// 可用余额展示走 fmtMoney（带千分位）
String _fmtShown(double v) => fmtMoney(v);

void main() {
  testWidgets('转账页显示转出账户可用余额，点「全部」把余额填入金额输入框', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _c();
    final acc = c.store!.account('alipay')!;
    final balance = acc.balance.toDouble(); // 3280.4

    await tester.pumpWidget(MaterialApp(
      home: EditorPage(
        controller: c,
        defaultMonth: nowMonth(),
        preset: {
          'type': 'transfer',
          'accountId': 'alipay',
        },
      ),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 金额卡片应显示可用余额与「全部」按钮
    expect(find.text('转账金额'), findsOneWidget);
    expect(find.textContaining('可用 ¥'), findsOneWidget,
        reason: '转账页应显示转出账户可用余额');
    expect(find.text('全部'), findsOneWidget, reason: '应有「全部」按钮');

    // 点击「全部」前金额为空（0.00）
    expect(find.text('0.00'), findsOneWidget);

    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    // 金额输入框被填成账户余额
    final expected = balance == balance.roundToDouble()
        ? balance.toInt().toString()
        : '$balance';
    expect(find.text(expected), findsOneWidget,
        reason: '点「全部」应把余额 $expected 填入金额');
  });

  testWidgets('转出账户含冻结押金时，「全部」只填可消费金额（余额−押金）', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _c();
    final acc = c.store!.account('alipay')!;
    final balance = acc.balance.toDouble();
    // 模拟八达通/交通卡：卡内余额含 50 押金，押金不能转出
    acc.raw['deposit'] = 50;
    final spendable = balance - 50;

    await tester.pumpWidget(MaterialApp(
      home: EditorPage(
        controller: c,
        defaultMonth: nowMonth(),
        preset: {'type': 'transfer', 'accountId': 'alipay'},
      ),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 显示的可用余额应为扣掉押金后的金额，而不是卡内全额
    expect(find.textContaining('可用 ¥${_fmtShown(spendable)}'), findsOneWidget,
        reason: '转账可用余额应扣除冻结押金');

    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.text(_fmt(spendable)), findsOneWidget,
        reason: '点「全部」应填入可消费金额 $spendable，而非卡内余额 $balance');
  });

  testWidgets('未选转出账户时不显示「全部」按钮', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _c();
    await tester.pumpWidget(MaterialApp(
      home: EditorPage(
        controller: c,
        defaultMonth: nowMonth(),
        preset: {'type': 'transfer'},
      ),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 新转账未选账户，不应出现「全部」按钮和可用余额
    expect(find.text('全部'), findsNothing);
    expect(find.textContaining('可用 ¥'), findsNothing);
  });
}
