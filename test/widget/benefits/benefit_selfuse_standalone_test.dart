import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/benefits/presentation/pages/benefit_pages.dart';
import 'package:youshu_app/shared/widgets/forms/keypad.dart';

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

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(390, 1600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

Future<void> _typeNumber(WidgetTester t, String value) async {
  // 金额弹层输入框 readOnly，通过弹层内数字键盘键入。
  final clear = find.byIcon(Icons.cancel_outlined);
  if (clear.evaluate().isNotEmpty) {
    await t.tap(clear.last);
    await t.pump(const Duration(milliseconds: 20));
  }
  for (final ch in value.split('')) {
    await t
        .tap(find.descendant(of: find.byType(Keypad), matching: find.text(ch)));
    await t.pump(const Duration(milliseconds: 20));
  }
}

Future<void> _fillCoupon(WidgetTester t, String threshold, String cut) async {
  await t.tap(find.text('满减券（未登记券包可用）'));
  await t.pumpAndSettle();
  expect(find.text('满减券门槛（满多少可用）'), findsWidgets);
  await _typeNumber(t, threshold);
  await t.tap(find.text('保存'));
  await t.pumpAndSettle();
  expect(find.text('满减券抵扣金额（减多少）'), findsWidgets);
  await _typeNumber(t, cut);
  await t.tap(find.text('保存'));
  await t.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('没有已登记券包时，自用页可直接用券包以外的满减券并保存', (tester) async {
    _size(tester);
    final c = _controller();
    final s = c.store!;
    final pay = s.addAccount({
      'name': '工资卡',
      'type': 'fund',
      'balance': 1000,
      'openingRecord': true,
    });

    await tester
        .pumpWidget(MaterialApp(home: BenefitSelfUsePage(controller: c)));
    await tester.pumpAndSettle();

    expect(find.text('不关联券包（满减券）'), findsOneWidget);
    expect(find.text('满减券（未登记券包可用）'), findsOneWidget);

    await _fillCoupon(tester, '31', '30');
    expect(find.text('满减券：满 ¥31.00 减 ¥30.00'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '35');
    await tester.pumpAndSettle();
    expect(find.text('¥5.00'), findsOneWidget, reason: '实用支付 = 35 - 30');

    // 指定付款账户为刚创建的工资卡
    await tester.tap(find.text('付款账户'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('工资卡').last);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('确认自用'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认自用'));
    await tester.pumpAndSettle();

    final recs = s.records.where((r) => r.benefitRole == 'self_use').toList();
    expect(recs.length, 1);
    expect(recs.single.amount, 5);
    expect(recs.single.benefitPkgId, isEmpty);
    expect(recs.single.raw['benefitCouponThreshold'], 31);
    expect(recs.single.raw['benefitCouponCut'], 30);
    expect(s.accTotalIn(pay, s.accMain(pay)), closeTo(995, 0.001));
  });

  testWidgets('有券包时也可切换为「不关联券包」用满减券，且不占用券包', (tester) async {
    _size(tester);
    final c = _controller();
    final s = c.store!;
    s.addAccount({
      'name': '工资卡',
      'type': 'fund',
      'balance': 1000,
      'openingRecord': true,
    });
    final p = s.addBenefit({
      'name': '甲券',
      'cost': 100,
      'total': 5,
      'charge': 50,
      'cut': 20,
    });

    await tester
        .pumpWidget(MaterialApp(home: BenefitSelfUsePage(controller: c)));
    await tester.pumpAndSettle();
    expect(find.text('甲券'), findsOneWidget);

    // 打开券包选择层，切到「不关联券包」
    await tester.tap(find.text('甲券'));
    await tester.pumpAndSettle();
    expect(find.text('选择券包'), findsOneWidget);
    await tester.tap(find.text('不关联券包'));
    await tester.pumpAndSettle();
    expect(find.text('不关联券包（满减券）'), findsOneWidget);
    expect(find.text('满减券（未登记券包可用）'), findsOneWidget);

    await _fillCoupon(tester, '31', '30');
    await tester.enterText(find.byType(TextField).first, '31');
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('确认自用'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认自用'));
    await tester.pumpAndSettle();

    expect(s.benefitUsedCount(p.id), 0, reason: '独立满减券不占用已登记券包');
    expect(s.benefitFlows(p.id), isEmpty);
    final rec = s.records.firstWhere((r) => r.benefitRole == 'self_use');
    expect(rec.amount, 1);
    expect(rec.benefitPkgId, isEmpty);
  });
}
