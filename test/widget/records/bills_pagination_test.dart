import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';

AppController _bigController(int n) {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  d['records'] = <dynamic>[
    for (var i = 0; i < n; i++)
      <String, dynamic>{
        'id': 'pg-$i',
        'type': 'expense',
        'amount': 10.0 + (i % 50),
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'cmb',
        'date':
            '2026-11-${(i % 28 + 1).toString().padLeft(2, '0')}T${(i % 24).toString().padLeft(2, '0')}:00',
        'note': '分页测试 $i',
        'ledger': '默认账本',
        'excludeFromStats': false,
        'excludeFromBudget': false,
      }
  ];
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  testWidgets('账单列表分页：默认只构建前 200 笔，加载更多逐页追加', (tester) async {
    fixedMonth = '2026-11';
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
        MaterialApp(home: BillsPage(controller: _bigController(450))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final loadMore = find.byKey(const Key('bills-load-more'));
    await tester.scrollUntilVisible(loadMore, 500,
        scrollable: find.byType(Scrollable).first, maxScrolls: 2000);
    await tester.pumpAndSettle();
    expect(loadMore, findsOneWidget);
    expect(find.textContaining('已显示 200/450 笔'), findsOneWidget);

    await tester.tap(loadMore);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.textContaining('已显示 400/450 笔'), 500,
        scrollable: find.byType(Scrollable).first, maxScrolls: 2000);
    expect(find.textContaining('已显示 400/450 笔'), findsOneWidget);

    await tester.tap(loadMore);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bills-load-more')), findsNothing);
  });
}
