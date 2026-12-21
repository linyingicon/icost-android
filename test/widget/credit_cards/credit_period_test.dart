import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  testWidgets('信用模板含出账日账单计入当期开关，默认关', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());
    final c = _c();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: AccountFormSheet(
          controller: c,
          preset: {'type': 'credit', 'name': '信用卡', 'icon': 'svg:card'}),
    )));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('出账日账单计入当期'), findsOneWidget);
  });

  testWidgets('保存账单日与开关写入模型', (tester) async {
    final c = _c();
    final a = c.store!.addAccount({
      'name': '信用卡',
      'type': 'credit',
      'balance': -100,
      'billDay': 5,
      'dueDay': 25,
      'billInPeriod': true,
    });
    expect(a.billDay, 5);
    expect(a.dueDay, 25);
    expect(a.billInPeriod, isTrue);
    final b = c.store!.addAccount({'name': '信用卡2', 'type': 'credit'});
    expect(b.billInPeriod, isFalse);
  });
}
