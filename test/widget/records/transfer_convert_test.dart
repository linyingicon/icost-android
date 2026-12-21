import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/widgets/forms/keypad.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

Future<void> _open(WidgetTester t, Widget page) async {
  await t.pumpWidget(MaterialApp(
    home: Builder(
      builder: (ctx) => Scaffold(
        body: Center(
          child: ElevatedButton(
            child: const Text('GO'),
            onPressed: () =>
                Navigator.of(ctx).push(MaterialPageRoute(builder: (_) => page)),
          ),
        ),
      ),
    ),
  ));
  await t.pump(const Duration(milliseconds: 100));
  await t.tap(find.text('GO'));
  await t.pumpAndSettle(const Duration(milliseconds: 300));
}

Future<void> _key(WidgetTester t, String k) async {
  await t.tap(
      find.descendant(of: find.byType(Keypad).first, matching: find.text(k)));
  await t.pump(const Duration(milliseconds: 60));
}

Future<void> _saveKey(WidgetTester t) async {
  final done = find.text('完成').hitTestable().evaluate().isNotEmpty
      ? find.text('完成')
      : find.text('保存');
  await t.tap(find.descendant(of: find.byType(Keypad).first, matching: done));
  await t.pumpAndSettle(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('跨境转账：显示到账换算，按内置汇率自动落账', (t) async {
    _size(t);
    final c = _c();
    final auto = c.store!.convert(10000, 'CNY', 'HKD');
    await _open(
        t,
        EditorPage(
          controller: c,
          defaultMonth: '2026-11',
          preset: {
            'type': 'transfer',
            'accountId': 'cmb',
            'toAccountId': 'hsbc',
          },
        ));
    for (final k in ['1', '0', '0', '0', '0']) {
      await _key(t, k);
    }
    await t.pump(const Duration(milliseconds: 100));

    expect(find.text('到账换算'), findsOneWidget);
    expect(find.text('HKD ${fmtMoney(auto)}'), findsWidgets,
        reason: '应显示按汇率折算的到账金额');
    expect(find.text('1 CNY = ${(auto / 10000).toStringAsFixed(4)} HKD'),
        findsOneWidget);

    await _saveKey(t);
    final rec = c.store!.state.records.first;
    expect(rec.type, 'transfer');
    expect(rec.currency, 'CNY');
    expect(rec.toCurrency, 'HKD');
    expect(rec.toAmount!.toDouble(), closeTo(auto, 0.01));
    expect(rec.toAmountManual, isFalse);
  });

  testWidgets('跨境转账：可手动改成银行实际到账金额并落账', (t) async {
    _size(t);
    final c = _c();
    await _open(
        t,
        EditorPage(
          controller: c,
          defaultMonth: '2026-11',
          preset: {
            'type': 'transfer',
            'accountId': 'cmb',
            'toAccountId': 'hsbc',
          },
        ));
    for (final k in ['1', '0', '0', '0', '0']) {
      await _key(t, k);
    }
    await t.pump(const Duration(milliseconds: 100));

    // 点「到账」行，弹出数字键盘改成 11000
    await t.tap(find.text('到账'));
    await t.pumpAndSettle(const Duration(milliseconds: 300));
    final sheetPad = find.byType(Keypad).last;
    for (final k in ['1', '1', '0', '0', '0']) {
      await t.tap(find.descendant(of: sheetPad, matching: find.text(k)));
      await t.pump(const Duration(milliseconds: 60));
    }
    await t.tap(find.descendant(of: sheetPad, matching: find.text('保存')));
    await t.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('HKD 11,000.00'), findsWidgets);
    expect(find.text('恢复按汇率'), findsOneWidget);

    await _saveKey(t);
    final rec = c.store!.state.records.first;
    expect(rec.toCurrency, 'HKD');
    expect(rec.toAmount!.toDouble(), closeTo(11000, 0.01));
    expect(rec.toAmountManual, isTrue);
  });

  testWidgets('香港储蓄卡 / 信用卡 → 内地账户：显示到账换算并可按人民币手动修改', (t) async {
    _size(t);
    final c = _c();
    final auto = c.store!.convert(10000, 'HKD', 'CNY');
    await _open(
        t,
        EditorPage(
          controller: c,
          defaultMonth: '2026-11',
          preset: {
            'type': 'transfer',
            'accountId': 'hsbc',
            'toAccountId': 'cmb',
          },
        ));
    for (final k in ['1', '0', '0', '0', '0']) {
      await _key(t, k);
    }
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('到账换算'), findsOneWidget);
    expect(find.text('CNY ${fmtMoney(auto)}'), findsWidgets);
    expect(find.text('1 HKD = ${(auto / 10000).toStringAsFixed(4)} CNY'),
        findsOneWidget);

    // 手动改成银行实际到账 10500 人民币
    await t.tap(find.text('到账'));
    await t.pumpAndSettle(const Duration(milliseconds: 300));
    final pad = find.byType(Keypad).last;
    for (final k in ['1', '0', '5', '0', '0']) {
      await t.tap(find.descendant(of: pad, matching: find.text(k)));
      await t.pump(const Duration(milliseconds: 60));
    }
    await t.tap(find.descendant(of: pad, matching: find.text('保存')));
    await t.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('CNY 10,500.00'), findsWidgets);

    await _saveKey(t);
    final rec = c.store!.state.records.first;
    expect(rec.currency, 'HKD');
    expect(rec.toCurrency, 'CNY');
    expect(rec.toAmount!.toDouble(), closeTo(10500, 0.01));
    expect(rec.toAmountManual, isTrue);

    // 香港信用卡 → 内地账户同样出现换算
    await t.pumpWidget(const SizedBox.shrink());
    await _open(
        t,
        EditorPage(
          controller: c,
          defaultMonth: '2026-11',
          preset: {
            'type': 'transfer',
            'accountId': 'pulse',
            'toAccountId': 'cmb',
          },
        ));
    await _key(t, '1');
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('到账换算'), findsOneWidget);
  });

  testWidgets('手动选港币转出账户：转出币种跟随账户，按 HKD 折算并落账', (t) async {
    _size(t);
    final c = _c();
    final auto = c.store!.convert(1000, 'HKD', 'CNY');
    await _open(
        t,
        EditorPage(
          controller: c,
          defaultMonth: '2026-11',
          preset: {'type': 'transfer'},
        ));
    // 新转账不预选账户，手动选「汇丰香港」（HKD）作为转出账户
    await t.tap(find.text('转出账户'));
    await t.pumpAndSettle(const Duration(milliseconds: 300));
    await t.tap(find.text('汇丰香港').last);
    await t.pumpAndSettle(const Duration(milliseconds: 300));
    await t.tap(find.text('转入账户'));
    await t.pumpAndSettle(const Duration(milliseconds: 300));
    await t.tap(find.text('招商银行').last);
    await t.pumpAndSettle(const Duration(milliseconds: 300));

    for (final k in ['1', '0', '0', '0']) {
      await _key(t, k);
    }
    await t.pump(const Duration(milliseconds: 100));

    expect(find.text('到账换算'), findsOneWidget);
    expect(find.text('HKD 1,000.00'), findsWidgets, reason: '转出金额应按港币展示');
    expect(find.text('1 HKD = ${(auto / 1000).toStringAsFixed(4)} CNY'),
        findsOneWidget);

    await _saveKey(t);
    final rec = c.store!.state.records.first;
    expect(rec.currency, 'HKD');
    expect(rec.toCurrency, 'CNY');
    expect(rec.toAmount!.toDouble(), closeTo(auto, 0.01));
  });

  testWidgets('非跨境场景不显示到账换算', (t) async {
    _size(t);
    final c = _c();
    // 内地储蓄卡 → 香港信用卡（还款）
    await _open(
        t,
        EditorPage(
          controller: c,
          defaultMonth: '2026-11',
          preset: {
            'type': 'transfer',
            'accountId': 'cmb',
            'toAccountId': 'pulse',
          },
        ));
    await _key(t, '1');
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('到账换算'), findsNothing);
  });

  testWidgets('未选账户时记账币种只有人民币', (t) async {
    _size(t);
    final c = _c();
    await _open(
        t,
        EditorPage(
          controller: c,
          defaultMonth: '2026-11',
          preset: {'type': 'expense'},
        ));
    // 金额左侧货币符号：默认人民币
    await t.tap(find.text('¥').first);
    await t.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('CNY'), findsOneWidget);
    expect(find.text('HKD'), findsNothing, reason: '未选账户时不应出现账户币种');
    expect(find.text('USD'), findsNothing);
  });
}
