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

Store _store() => Store(IcostState.fromJson(_rawState()));

AppController _controller() {
  final c = AppController();
  c.replaceState(IcostState.fromJson(_rawState()));
  return c;
}

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(390, 1200);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('不关联券包的独立充电转卖', () {
    test('创建无券包代充单：cut=0、自付=充电全额，无流水无余额变化', () {
      final s = _store();
      final a = s.addAccount({
        'name': '工资卡',
        'type': 'fund',
        'balance': 1000,
        'openingRecord': true,
      });
      final start = s.accTotalIn(a, s.accMain(a));

      final order = s.createBenefitSaleOrder(
        packageId: null,
        deposit: 50,
        charge: 31,
        sale: 25,
        date: '2026-06-16T10:00',
        accountId: a.id,
      );

      expect(order.pkgId, isEmpty);
      expect(order.cut, 0);
      expect(order.selfPay, 31);
      expect(order.refund, 19);
      expect(s.records.where((r) => r.isBenefitFlow), isEmpty);
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start, 0.001));
      expect(s.standaloneBenefitSaleOrders().length, 1);
    });

    test('三阶段确认与倒序撤销：流水正常、余额正确、无券包不归档', () {
      final s = _store();
      final a = s.addAccount({
        'name': '工资卡',
        'type': 'fund',
        'balance': 1000,
        'openingRecord': true,
      });
      final start = s.accTotalIn(a, s.accMain(a));
      final order = s.createBenefitSaleOrder(
        packageId: '',
        deposit: 50,
        charge: 31,
        sale: 25,
        date: '2026-06-16T10:00',
        accountId: a.id,
      );

      expect(() => s.confirmBenefitSaleStage(order.id, 'refund'),
          throwsStateError);
      s.confirmBenefitSaleStage(order.id, 'deposit');
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start - 50, 0.001));
      s.confirmBenefitSaleStage(order.id, 'refund');
      // 退款 19 回账户，charge 只统计不动余额 → 净 -31
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start - 31, 0.001));
      s.confirmBenefitSaleStage(order.id, 'collect');
      // 收款 25 入账 → 净 -6
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start - 6, 0.001));
      expect(s.isBenefitSaleOrderDone(order.id), isTrue);

      // 充电流水存在，benefitPkgId 为空，不污染任何券包
      final chargeFlows = s
          .benefitSaleFlows(order.id)
          .where((r) => r.benefitRole == 'charge')
          .toList();
      expect(chargeFlows.length, 1);
      expect(chargeFlows.first.benefitPkgId, isEmpty);
      expect(chargeFlows.first.amount, 31);

      // 倒序撤销
      s.revokeBenefitSaleStage(order.id, 'collect');
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start - 31, 0.001));
      s.revokeBenefitSaleStage(order.id, 'refund');
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start - 50, 0.001));
      s.revokeBenefitSaleStage(order.id, 'deposit');
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start, 0.001));
      expect(s.benefitSaleFlows(order.id), isEmpty);
      expect(s.isBenefitSaleOrderDone(order.id), isFalse);
    });

    test('无券包单不占用任何券包张数或成本', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '满31减30券',
        'cost': 128,
        'total': 2,
        'charge': 31,
        'cut': 30,
      });
      final order = s.createBenefitSaleOrder(
        packageId: null,
        deposit: 50,
        charge: 31,
        sale: 25,
        date: '2026-06-16T10:00',
      );
      s.confirmBenefitSaleStage(order.id, 'deposit');
      s.confirmBenefitSaleStage(order.id, 'refund');
      s.confirmBenefitSaleStage(order.id, 'collect');

      expect(s.benefitUsedCount(p.id), 0);
      expect(s.benefitRemainingCost(p), 128);
      expect(s.benefitNet(p.id), 0);
      expect(s.benefitFlows(p.id), isEmpty);
    });

    test('合并列表包含关联券包单与独立单，按时间倒序', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '满31减30券',
        'cost': 128,
        'total': 2,
        'charge': 31,
        'cut': 30,
      });
      s.createBenefitSaleOrder(
          packageId: p.id,
          deposit: 50,
          charge: 31,
          sale: 25,
          date: '2026-06-10T10:00');
      s.createBenefitSaleOrder(
          packageId: null,
          deposit: 50,
          charge: 31,
          sale: 25,
          date: '2026-06-18T10:00');
      final all = s.allBenefitSaleOrdersSorted();
      expect(all.length, 2);
      expect(all.first.date.startsWith('2026-06-18'), isTrue);
      expect(s.standaloneBenefitSaleOrders().length, 1);
      expect(s.standaloneBenefitSaleOrders().first.pkgId, isEmpty);
    });
  });

  group('充电转卖页不关联券包 UI', () {
    testWidgets('默认不关联券包，显示独立记账说明', (tester) async {
      _size(tester);
      final c = _controller();
      await tester
          .pumpWidget(MaterialApp(home: BenefitSellPage(controller: c)));
      await tester.pumpAndSettle();
      expect(find.text('券包（可不选）'), findsOneWidget);
      expect(find.text('不关联券包'), findsOneWidget);
      expect(find.textContaining('计为自付成本'), findsOneWidget);
    });

    testWidgets('券包选择弹层含「不关联券包」选项', (tester) async {
      _size(tester);
      final c = _controller();
      c.store!.addBenefit({
        'name': '满31减30券',
        'cost': 128,
        'total': 2,
        'charge': 31,
        'cut': 30,
      });
      await tester
          .pumpWidget(MaterialApp(home: BenefitSellPage(controller: c)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('不关联券包').first);
      await tester.pumpAndSettle();
      expect(find.text('独立记账 · 不占用券包，可另填满减券'), findsOneWidget);
      expect(find.text('或关联一个券包'), findsOneWidget);
    });

    testWidgets('权益页有合并代充进度入口', (tester) async {
      _size(tester);
      final c = _controller();
      await tester
          .pumpWidget(MaterialApp(home: BenefitListPage(controller: c)));
      await tester.pumpAndSettle();
      expect(find.text('代充进度'), findsOneWidget);
      expect(find.textContaining('含不关联券包的独立充电转卖'), findsOneWidget);
    });
  });
}
