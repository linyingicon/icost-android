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

  group('自用核销支持券包以外的独立满减券（与转卖不关联券包同口径）', () {
    test('独立满减券自用：只记实际支付，不占用任何已登记券包', () {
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

      final rec = s.recordBenefitSelfUse(
        packageId: null,
        charge: 35,
        couponThreshold: 31,
        couponCut: 30,
        date: '2026-06-16T10:00',
        accountId: a.id,
      );
      expect(rec.amount, 5);
      expect(rec.type, 'expense');
      expect(rec.catId, 'benefit_self');
      expect(rec.isBenefitFlow, isTrue);
      expect(rec.benefitRole, 'self_use');
      expect(rec.benefitPkgId, isEmpty);
      expect(rec.raw['benefitCouponThreshold'], 31);
      expect(rec.raw['benefitCouponCut'], 30);
      expect(rec.raw['benefitCharge'], 35);
      expect(rec.raw['benefitSaving'], 30);
      expect(rec.note, contains('满减券抵'));
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start - 5, 0.001));

      // 不占用、不影响已登记券包。
      expect(s.benefitUsedCount(p.id), 0);
      expect(s.benefitFlows(p.id), isEmpty);
      expect(s.benefitRemainingCost(p), 128);
    });

    test('独立满减券：charge 未超门槛按券面抵扣，大于门槛用满减抵扣', () {
      final s = _store();
      final a = s.addAccount({
        'name': '工资卡',
        'type': 'fund',
        'balance': 1000,
        'openingRecord': true,
      });
      final r1 = s.recordBenefitSelfUse(
        packageId: '',
        charge: 31,
        couponThreshold: 31,
        couponCut: 30,
        date: '2026-06-16T10:00',
        accountId: a.id,
      );
      expect(r1.amount, 1);

      final r2 = s.recordBenefitSelfUse(
        packageId: null,
        charge: 60.5,
        couponThreshold: 50,
        couponCut: 25,
        date: '2026-06-16T11:00',
        accountId: a.id,
      );
      expect(r2.amount, 35.5);
      expect(r2.raw['benefitSaving'], 25);
    });

    test('已登记券包自用行为保持不变（券抵按券面、用满自动归档）', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '满31减30',
        'cost': 128,
        'total': 2,
        'charge': 31,
        'cut': 30,
      });
      final r = s.recordBenefitSelfUse(
        packageId: p.id,
        charge: 31,
        date: '2026-06-16T10:00',
      );
      expect(r.amount, 1);
      expect(r.benefitPkgId, p.id);
      expect(s.benefitUsedCount(p.id), 1);
      s.recordBenefitSelfUse(
        packageId: p.id,
        charge: 31,
        date: '2026-06-16T11:00',
      );
      expect(s.benefitUsedCount(p.id), 2);
      expect(s.benefit(p.id)!.raw['archived'], isTrue);
    });

    test('独立满减券参数校验', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '已登记券包',
        'cost': 128,
        'total': 2,
        'charge': 31,
        'cut': 30,
      });
      expect(
        () => s.recordBenefitSelfUse(
          packageId: null,
          charge: 35,
          date: '2026-06-16T10:00',
        ),
        throwsA(isA<StateError>()),
        reason: '未选券包且未填满减券',
      );
      expect(
        () => s.recordBenefitSelfUse(
          packageId: null,
          charge: 35,
          couponThreshold: 30,
          couponCut: 31,
          date: '2026-06-16T10:00',
        ),
        throwsA(isA<StateError>()),
        reason: '抵扣大于门槛',
      );
      expect(
        () => s.recordBenefitSelfUse(
          packageId: null,
          charge: 20,
          couponThreshold: 31,
          couponCut: 30,
          date: '2026-06-16T10:00',
        ),
        throwsA(isA<StateError>()),
        reason: '未达到满减门槛',
      );
      expect(
        () => s.recordBenefitSelfUse(
          packageId: null,
          charge: 35,
          couponThreshold: 0,
          couponCut: 10,
          date: '2026-06-16T10:00',
        ),
        throwsA(isA<StateError>()),
        reason: '门槛为 0',
      );
      expect(
        () => s.recordBenefitSelfUse(
          packageId: p.id,
          charge: 35,
          couponThreshold: 31,
          couponCut: 30,
          date: '2026-06-16T10:00',
        ),
        throwsA(isA<StateError>()),
        reason: '关联券包时不能重复用满减券',
      );
      expect(
        () => s.recordBenefitSelfUse(
          packageId: 'not-exist',
          charge: 35,
          date: '2026-06-16T10:00',
        ),
        throwsA(isA<StateError>()),
      );
      expect(s.benefitUsedCount(p.id), 0);
    });
  });
}
