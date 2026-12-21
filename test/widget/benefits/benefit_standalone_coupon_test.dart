import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/benefits/presentation/pages/benefit_pages.dart';

Map<String, dynamic> _rawState() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  d['benefits'] = <dynamic>[];
  d['records'] = <dynamic>[];
  return d;
}

AppController _controller() {
  final c = AppController();
  c.replaceState(IcostState.fromJson(_rawState()));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('不关联券包时显示满减券入口并可进入填写', (tester) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _controller();
    await tester.pumpWidget(MaterialApp(home: BenefitSellPage(controller: c)));
    await tester.pumpAndSettle();

    expect(find.text('满减券（未登记券包可用）'), findsOneWidget);
    await tester.tap(find.text('满减券（未登记券包可用）'));
    await tester.pumpAndSettle();
    expect(find.text('满减券门槛（满多少可用）'), findsWidgets);
  });

  testWidgets('回款阶段展示券卖出价加超出满减门槛部分', (tester) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _controller();
    final order = c.store!.createBenefitSaleOrder(
      packageId: null,
      deposit: 50,
      charge: 32,
      couponThreshold: 31,
      couponCut: 30,
      date: '2026-06-16T10:00',
    );
    c.store!.confirmBenefitSaleStage(order.id, 'deposit');
    c.store!.confirmBenefitSaleStage(order.id, 'refund');
    await tester.pumpWidget(MaterialApp(
        home: BenefitSaleOrderPage(controller: c, orderId: order.id)));
    await tester.pumpAndSettle();
    expect(find.textContaining('回款 = 券卖出价 + 超出满 ¥31.00 的部分 ¥1.00'),
        findsOneWidget);
    expect(find.textContaining('自付'), findsWidgets);
  });
}
