import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/assets/presentation/pages/assets_page.dart';

AppController _controller() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  d['records'] = <dynamic>[];
  d['benefits'] = <dynamic>[];
  d['accounts'] = [
    {
      'id': 'fund1',
      'name': '工资卡',
      'type': 'fund',
      'currency': 'CNY',
      'balance': 10000,
    },
    {
      'id': 'benefit1',
      'name': '充电权益',
      'type': 'benefit',
      'currency': 'CNY',
      'balance': 0,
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

void _createDoneOrder(AppController c, String date) {
  final s = c.store!;
  final o = s.createBenefitSaleOrder(
    packageId: '',
    deposit: 50,
    charge: 31,
    sale: 25,
    date: date,
    accountId: 'fund1',
  );
  s.confirmBenefitSaleStage(o.id, 'deposit');
  s.confirmBenefitSaleStage(o.id, 'refund');
  s.confirmBenefitSaleStage(o.id, 'collect');
}

void main() {
  testWidgets('全部代充单已完成时资产页不再显示代充进度入口', (tester) async {
    _size(tester);
    final c = _controller();
    _createDoneOrder(c, '2026-12-20T10:00');
    _createDoneOrder(c, '2026-12-21T10:00');
    _createDoneOrder(c, '2026-12-22T10:00');
    c.commit();

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: AssetsPage(controller: c))),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('代充进度'), findsNothing);
    expect(find.textContaining('3 单'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('仅统计进行中单；已完成记录仍在详情页可见', (tester) async {
    _size(tester);
    final c = _controller();
    _createDoneOrder(c, '2026-12-20T10:00');
    _createDoneOrder(c, '2026-12-21T10:00');
    _createDoneOrder(c, '2026-12-22T10:00');
    final open = c.store!.createBenefitSaleOrder(
      packageId: '',
      deposit: 50,
      charge: 31,
      sale: 25,
      date: '2026-12-22T12:00',
      accountId: 'fund1',
    );
    c.store!.confirmBenefitSaleStage(open.id, 'deposit');
    c.commit();

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: AssetsPage(controller: c))),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('代充进度'), findsOneWidget);
    expect(find.text('1 单进行中'), findsOneWidget);
    expect(find.text('3 单'), findsNothing);

    await tester.tap(find.text('代充进度'));
    await tester.pumpAndSettle();
    expect(find.text('全部代充单'), findsOneWidget);
    expect(find.text('4 单'), findsOneWidget);
    expect(find.text('已完成'), findsNWidgets(3));
  });
}
