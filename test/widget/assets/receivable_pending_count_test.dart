import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/assets/presentation/pages/assets_page.dart';
import 'package:youshu_app/features/assets/presentation/pages/receivable_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t) async {
  // 资产页用 SliverList 懒构建，视口给高一些，保证应收/应付卡已完成布局
  t.view.physicalSize = const Size(390, 3000);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  testWidgets('应收 / 应付卡只统计未结清的账户', (tester) async {
    await _size(tester);
    // 用空状态，避免样例数据里自带的应收/应付账户干扰笔数
    final c = AppController();
    c.replaceState(IcostState.fromJson(<String, dynamic>{}));
    c.store!.addAccount({'name': '待收A', 'type': 'receivable', 'balance': 500});
    c.store!.addAccount({'name': '已收齐', 'type': 'receivable', 'balance': 0});
    c.store!.addAccount({'name': '待付A', 'type': 'payable', 'balance': 300});
    c.store!.addAccount({'name': '已付清', 'type': 'payable', 'balance': 0});
    c.commit();

    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AssetsPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('1 笔待收'), findsOneWidget);
    expect(find.text('1 笔待付'), findsOneWidget);
    expect(find.text('2 笔待收'), findsNothing);
    expect(find.text('2 笔待付'), findsNothing);
  });

  testWidgets('应收 / 应付列表隐藏已结清账户', (tester) async {
    await _size(tester);
    final c = _c();
    c.store!.addAccount({'name': '待收A', 'type': 'receivable', 'balance': 500});
    c.store!.addAccount({'name': '已收齐', 'type': 'receivable', 'balance': 0});
    c.store!.addAccount({'name': '待付A', 'type': 'payable', 'balance': 300});
    c.store!.addAccount({'name': '已付清', 'type': 'payable', 'balance': 0});
    c.commit();

    await tester.pumpWidget(
        MaterialApp(home: ReceivablePage(controller: c, type: 'receivable')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('待收A'), findsOneWidget);
    expect(find.text('已收齐'), findsNothing);

    await tester.pumpWidget(
        MaterialApp(home: ReceivablePage(controller: c, type: 'payable')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('待付A'), findsOneWidget);
    expect(find.text('已付清'), findsNothing);
  });
}
