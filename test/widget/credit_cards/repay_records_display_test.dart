import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/credit_cards/presentation/pages/credit_manager_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('P2 D1：creditRepayments 只返回带 repayment 标记的转账记录', () {
    final s = _c().store!;
    final cards = s.state.accounts.where((a) => a.type == 'credit').toList();
    if (cards.isEmpty) return;
    final card = cards.first;
    // 新增一条还款记录
    s.addRecord({
      'type': 'transfer',
      'amount': 500,
      'currency': 'CNY',
      'accountId': 'cmb',
      'toAccountId': card.id,
      'note': '信用卡还款',
      'date': '2026-12-01T10:00',
      'extra': {'repayment': true, 'creditAccountId': card.id},
    });
    final reps = s.creditRepayments(card.id);
    expect(reps.any((r) => r.note == '信用卡还款'), isTrue, reason: '还款记录应可查询');
    // 普通转账不算还款
    expect(
        reps.every(
            (r) => r.raw['repayment'] == true || r.extra['repayment'] == true),
        isTrue,
        reason: '还款标记可能在顶层或 extra 内');
  });

  testWidgets('P2 D1：信用卡管家页每张卡有「还款记录」入口', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());
    final c = _c();
    await tester
        .pumpWidget(MaterialApp(home: CreditManagerPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('还款记录'), findsWidgets, reason: '每张信用卡都应提供还款记录入口');
  });
}
