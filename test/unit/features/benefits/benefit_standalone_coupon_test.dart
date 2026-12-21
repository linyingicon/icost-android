import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Map<String, dynamic> _rawState() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  d['benefits'] = <dynamic>[];
  d['records'] = <dynamic>[];
  return d;
}

Store _store() => Store(IcostState.fromJson(_rawState()));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('不关联券包的独立转卖支持满减券', () {
    test('满减券抵扣计入自付，且不占用已登记券包', () {
      final s = _store();
      final a = s.addAccount({
        'name': '工资卡',
        'type': 'fund',
        'balance': 1000,
        'openingRecord': true,
      });
      final p = s.addBenefit({
        'name': '已登记券包',
        'cost': 128,
        'total': 2,
        'charge': 31,
        'cut': 30,
      });
      final start = s.accTotalIn(a, s.accMain(a));

      final order = s.createBenefitSaleOrder(
        packageId: null,
        deposit: 50,
        charge: 31.15,
        couponThreshold: 31,
        couponCut: 30,
        date: '2026-06-16T10:00',
        accountId: a.id,
      );
      expect(order.pkgId, isEmpty);
      expect(order.cut, 30);
      expect(order.couponThreshold, 31);
      expect(order.hasCoupon, isTrue);
      expect(order.selfPay, 1.15);
      expect(order.refund, closeTo(48.85, 0.001));

      s.confirmBenefitSaleStage(order.id, 'deposit');
      s.confirmBenefitSaleStage(order.id, 'refund');
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start - 1.15, 0.001));
      final chargeFlow = s
          .benefitSaleFlows(order.id)
          .firstWhere((r) => r.benefitRole == 'charge');
      expect(chargeFlow.amount, closeTo(1.15, 0.001));
      expect(chargeFlow.note, contains('满减券抵扣'));

      // 未登记券包满减券不会占用任何已登记券包。
      expect(s.benefitUsedCount(p.id), 0);
      expect(s.benefitRemainingCost(p), 128);
      expect(s.benefitFlows(p.id), isEmpty);
    });

    test('存押金50充32用满31减30：自付2退48，回款=券卖出价+超出31部分', () {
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
        charge: 32,
        couponThreshold: 31,
        couponCut: 30,
        date: '2026-06-16T10:00',
        accountId: a.id,
      );
      expect(order.cut, 30);
      expect(order.selfPay, 2);
      expect(order.refund, 48);
      expect(order.couponThreshold, 31);
      expect(s.benefitSaleExcess(order), 1);

      // 电先充完成立即生效：预存 50、退回 48，净扣自付 2。
      s.confirmBenefitSaleStage(order.id, 'deposit');
      s.confirmBenefitSaleStage(order.id, 'refund');
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start - 2, 0.001));

      // 后续回款：券卖出价 25 + 超出满31部分 1 = 26。
      s.confirmBenefitSaleStage(order.id, 'collect', salePrice: 25);
      final doneOrder = s.benefitSaleOrder(order.id)!;
      expect(doneOrder.salePrice, 25);
      expect(doneOrder.sale, 26);
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start + 24, 0.001));
    });

    test('关联已登记券包同样按券面门槛计算超出部分', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '满31减30券',
        'cost': 128,
        'total': 2,
        'charge': 31,
        'cut': 30,
      });
      final order = s.createBenefitSaleOrder(
        packageId: p.id,
        deposit: 50,
        charge: 32,
        date: '2026-06-16T10:00',
      );
      expect(order.cut, 30);
      expect(order.selfPay, 2);
      expect(order.refund, 48);
      expect(order.couponThreshold, 31);
      expect(s.benefitSaleExcess(order), 1);
      s.confirmBenefitSaleStage(order.id, 'deposit');
      s.confirmBenefitSaleStage(order.id, 'refund');
      s.confirmBenefitSaleStage(order.id, 'collect', salePrice: 20);
      expect(s.benefitSaleOrder(order.id)!.sale, 21);
      expect(
          s
              .benefitSaleFlows(order.id)
              .firstWhere((r) => r.benefitRole == 'sale')
              .amount,
          21);
    });

    test('满减券参数校验：门槛、抵扣上限与关联券包互斥', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '已登记券包',
        'cost': 128,
        'total': 2,
        'charge': 31,
        'cut': 30,
      });
      expect(
        () => s.createBenefitSaleOrder(
          packageId: null,
          deposit: 50,
          charge: 31,
          couponThreshold: 30,
          couponCut: 31,
          date: '2026-06-16T10:00',
        ),
        throwsA(isA<StateError>()),
      );
      expect(
        () => s.createBenefitSaleOrder(
          packageId: null,
          deposit: 50,
          charge: 20,
          couponThreshold: 31,
          couponCut: 30,
          date: '2026-06-16T10:00',
        ),
        throwsA(isA<StateError>()),
      );
      expect(
        () => s.createBenefitSaleOrder(
          packageId: null,
          deposit: 50,
          charge: 31,
          couponThreshold: 31,
          couponCut: -1,
          date: '2026-06-16T10:00',
        ),
        throwsA(isA<StateError>()),
      );
      expect(
        () => s.createBenefitSaleOrder(
          packageId: p.id,
          deposit: 50,
          charge: 31,
          couponThreshold: 31,
          couponCut: 30,
          date: '2026-06-16T10:00',
        ),
        throwsA(isA<StateError>()),
      );
    });
  });
}
