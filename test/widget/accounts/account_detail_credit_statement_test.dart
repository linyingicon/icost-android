import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';

AppController _controller({bool hideAmounts = false}) {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final now = DateTime.now();
  final today =
      '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  final prevMonth = DateTime(now.year, now.month - 1, 15);
  final billDate =
      '${prevMonth.year}-${prevMonth.month.toString().padLeft(2, '0')}-15';
  d['hideAmounts'] = hideAmounts;
  d['accounts'] = [
    {
      'id': 'c1',
      'name': '建设银行信用卡 (3748)',
      'type': 'credit',
      'currency': 'CNY',
      'balance': -3161.04,
      'limit': 16000,
      'dueDay': 16,
      'billDay': 5,
    },
  ];
  d['records'] = [
    {
      'id': 'r_billed',
      'type': 'expense',
      'amount': 2037.31,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'c1',
      'note': '已出账消费',
      'date': '${billDate}T10:00',
      'ledger': d['ledger'],
    },
    {
      'id': 'r_unbilled',
      'type': 'expense',
      'amount': 1123.73,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'c1',
      'note': '账单日后消费',
      'date': '${today}T10:00',
      'ledger': d['ledger'],
    },
  ];
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  testWidgets('信用卡账户详情显示本期应还、还款日与未出账金额', (tester) async {
    _size(tester);
    final c = _controller();
    final st = c.store!.creditStatement(c.store!.account('c1')!);
    expect(st?.amount, 2037.31);
    expect(st?.unbilled, 1123.73);

    await tester.pumpWidget(MaterialApp(
      home: AccountDetailPage(controller: c, account: c.store!.account('c1')!),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.textContaining('本期应还 ¥2,037.31'), findsOneWidget);
    expect(find.textContaining('未出账 ¥1,123.73（下一期）'), findsOneWidget);
    expect(find.textContaining('额度 ¥16,000.00'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: '390px 下不应溢出');
  });

  testWidgets('隐藏金额时账期信息条同样遮罩', (tester) async {
    _size(tester);
    final c = _controller(hideAmounts: true);
    await tester.pumpWidget(MaterialApp(
      home: AccountDetailPage(controller: c, account: c.store!.account('c1')!),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.textContaining('本期应还 ****'), findsOneWidget);
    expect(find.textContaining('未出账 ****'), findsOneWidget);
    expect(find.textContaining('¥2,037.31'), findsNothing);
    expect(find.textContaining('¥1,123.73'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
