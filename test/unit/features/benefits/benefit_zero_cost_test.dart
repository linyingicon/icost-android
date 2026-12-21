import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/core/errors/app_exception.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/repositories/repositories.dart';
import 'package:youshu_app/data/datasources/store.dart';

Map<String, dynamic> _raw() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  d['benefits'] = <dynamic>[];
  d['records'] = <dynamic>[];
  d['accounts'] = <dynamic>[];
  d['categories'] = <dynamic>[];
  d['ledgers'] = [
    {'id': 'default', 'name': '默认账本'}
  ];
  d['ledger'] = '默认账本';
  return d;
}

Store _store() => Store(IcostState.fromJson(_raw()));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('权益账户买券成本允许为 0', () {
    test('Store：成本 0 的券包可保存并登记 0 元购买账单，回本计算不异常', () {
      final s = _store();
      final a = s.addAccount({
        'id': 'cash',
        'name': '工资卡',
        'type': 'fund',
        'balance': 100,
        'openingRecord': true,
      });
      final p = s.addBenefit({
        'name': '免费领券包',
        'cost': 0,
        'total': 2,
        'charge': 31,
        'cut': 20,
        'cardId': a.id,
      });
      expect(p.cost, 0);
      final rec = s.recordBenefitPurchase(
          packageId: p.id, accountId: a.id, date: '2026-06-01');
      expect(rec.amount, 0);
      expect(rec.type, 'expense');
      expect(rec.benefitRole, 'purchase');
      expect(s.hasBenefitPurchase(p.id), isTrue);
      expect(s.benefitRemainingCost(p), 0);
      expect(s.benefitNet(p.id), 0);
      // 付款账户余额不因 0 元购买而变化
      expect(s.account(a.id)!.balance, 100);
    });

    test('Store：负的买券成本仍然被拒绝', () {
      final s = _store();
      final a = s.addAccount(
          {'id': 'cash', 'name': '工资卡', 'type': 'fund', 'balance': 100});
      final p = s.addBenefit({
        'id': 'neg-pkg',
        'name': '负成本券',
        'cost': -1,
        'total': 2,
        'charge': 31,
        'cut': 20,
      });
      expect(
        () => s.recordBenefitPurchase(
            packageId: p.id, accountId: a.id, date: '2026-06-01'),
        throwsA(
            isA<StateError>().having((e) => e.message, 'message', '购买金额不能为负数')),
      );
      expect(s.benefitFlows(p.id), isEmpty);
    });

    test('Repository：成本 0 的券包可正常创建；负数成本映射为校验异常', () {
      final s = _store();
      final repos = AppRepositories(storeProvider: () => s);
      final a = s.addAccount(
          {'id': 'cash', 'name': '工资卡', 'type': 'fund', 'balance': 100});
      final p = repos.benefits.create({
        'name': '零成本券包',
        'cost': 0,
        'total': 1,
        'charge': 31,
        'cut': 20,
      });
      expect(p.cost, 0);
      final rec = repos.benefits
          .recordPurchase(packageId: p.id, accountId: a.id, date: '2026-06-01');
      expect(rec.amount, 0);

      final neg = s.addBenefit({
        'id': 'neg2',
        'name': '负成本',
        'cost': -2,
        'total': 1,
        'charge': 31,
        'cut': 20,
      });
      expect(
        () => repos.benefits.recordPurchase(
            packageId: neg.id, accountId: a.id, date: '2026-06-01'),
        throwsA(isA<ValidationException>()),
      );
    });
  });
}
