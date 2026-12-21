import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/widgets/forms/keypad.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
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

Future<void> _save(WidgetTester t) async {
  final done = find.text('完成').hitTestable().evaluate().isNotEmpty
      ? find.text('完成')
      : find.text('保存');
  await t.tap(find.descendant(of: find.byType(Keypad).first, matching: done));
  await t.pumpAndSettle(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('转账页可交换转入/转出账户，币种与到账金额同步换向', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1.0;
    addTearDown(() => t.view.reset());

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

    expect(find.text('招商银行'), findsWidgets);
    expect(find.text('汇丰香港'), findsWidgets);
    final swap = find.byTooltip('交换转入转出账户');
    expect(swap, findsOneWidget);

    await t.tap(swap);
    await t.pumpAndSettle(const Duration(milliseconds: 200));

    await _key(t, '1');
    await _key(t, '0');
    await _key(t, '0');
    await _save(t);

    final rec = c.store!.state.records.first;
    expect(rec.type, 'transfer');
    expect(rec.accountId, 'hsbc', reason: '转出卡应变成原转入卡');
    expect(rec.toAccountId, 'cmb', reason: '转入卡应变成原转出卡');
    expect(rec.currency, 'HKD', reason: '转出币种应跟随新转出卡');
    expect(rec.toCurrency, 'CNY', reason: '到账币种应跟随新转入卡');
    expect(rec.toAmount!.toDouble(),
        closeTo(c.store!.convert(100, 'HKD', 'CNY'), 0.01));
  });
}
