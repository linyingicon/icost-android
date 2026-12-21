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

  group('权益转卖两阶段：电先充 → 后续回款', () {
    test('建单可不填回款（sale=0）；电先充完成后回款待登记', () {
      final s = _store();
      final a = s.addAccount({
        'name': '工资卡',
        'type': 'fund',
        'balance': 1000,
        'openingRecord': true,
      });
      final start = s.accTotalIn(a, s.accMain(a));

      // 第一步：只登记电先充，回款金额暂不填。
      final order = s.createBenefitSaleOrder(
        packageId: null,
        deposit: 50,
        charge: 31,
        date: '2026-06-16T10:00',
        accountId: a.id,
      );
      expect(order.sale, 0);
      expect(order.hasSale, isFalse);
      expect(s.records.where((r) => r.isBenefitFlow), isEmpty);

      s.confirmBenefitSaleStage(order.id, 'deposit');
      s.confirmBenefitSaleStage(order.id, 'refund');
      // 预存 50 退回 19，净扣自付 31；此时尚未产生卖券收款流水。
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start - 31, 0.001));
      expect(s.benefitSaleFlows(order.id).map((r) => r.benefitRole).toSet(),
          {'deposit_out', 'deposit_in', 'charge'});
      expect(s.isBenefitSaleOrderDone(order.id), isFalse);

      // 未填回款金额不能直接确认收款。
      expect(() => s.confirmBenefitSaleStage(order.id, 'collect'),
          throwsStateError);

      // 第二步：收到回款后再登记金额。
      s.confirmBenefitSaleStage(order.id, 'collect', sale: 30);
      expect(s.benefitSaleOrder(order.id)!.sale, 30);
      expect(s.benefitSaleOrder(order.id)!.hasSale, isTrue);
      final saleFlows = s
          .benefitSaleFlows(order.id)
          .where((r) => r.benefitRole == 'sale')
          .toList();
      expect(saleFlows.length, 1);
      expect(saleFlows.first.amount, 30);
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start - 1, 0.001));
      expect(s.isBenefitSaleOrderDone(order.id), isTrue);
    });

    test('负数回款在创建与登记阶段均被拒绝', () {
      final s = _store();
      expect(
        () => s.createBenefitSaleOrder(
          packageId: null,
          deposit: 50,
          charge: 31,
          sale: -1,
          date: '2026-06-16T10:00',
        ),
        throwsA(isA<StateError>()),
      );
      final order = s.createBenefitSaleOrder(
        packageId: null,
        deposit: 50,
        charge: 31,
        date: '2026-06-16T10:00',
      );
      s.confirmBenefitSaleStage(order.id, 'deposit');
      s.confirmBenefitSaleStage(order.id, 'refund');
      expect(
        () => s.confirmBenefitSaleStage(order.id, 'collect', sale: -5),
        throwsA(isA<StateError>()),
      );
      expect(
        () => s.confirmBenefitSaleStage(order.id, 'collect', sale: 0),
        throwsA(isA<StateError>()),
      );
      expect(s.benefitSaleOrder(order.id)!.sale, 0);
    });

    test('兼容旧流程：建单时带 sale 的旧单可直接确认收款', () {
      final s = _store();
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
      expect(s.isBenefitSaleOrderDone(order.id), isTrue);
      expect(
          s
              .benefitSaleFlows(order.id)
              .firstWhere((r) => r.benefitRole == 'sale')
              .amount,
          25);
    });
  });
}
