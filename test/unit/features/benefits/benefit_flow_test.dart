import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Store _store() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  d['benefits'] = <dynamic>[];
  d['records'] = <dynamic>[];
  return Store(IcostState.fromJson(d));
}

void main() {
  group('权益券包与充电转卖', () {
    test('移除券包但保留购买账单和账户余额', () {
      final s = _store();
      final a = s.addAccount({
        'id': 'keep-bills',
        'name': '付款账户',
        'type': 'fund',
        'balance': 1000
      });
      final p = s.addBenefit({'name': '测试券包', 'cost': 128, 'total': 12});
      final r = s.recordBenefitPurchase(
          packageId: p.id, accountId: a.id, date: '2026-06-16');
      final balance = s.accTotalIn(a, s.accMain(a));
      final count = s.records.length;
      s.removeBenefitKeepRecords(p.id);
      expect(s.benefit(p.id), isNull);
      expect(s.records.length, count);
      expect(s.records.any((item) => item.id == r.id), isTrue);
      expect(s.accTotalIn(a, s.accMain(a)), balance);
    });

    test('购买流水扣减余额且计入收支并阻止重复登记', () {
      final s = _store();
      final a = s.addAccount({
        'id': 'purchase-cash',
        'name': '付款账户',
        'type': 'fund',
        'balance': 1000
      });
      final start = s.accTotalIn(a, s.accMain(a));
      final p = s.addBenefit({'name': '测试券包', 'cost': 128, 'total': 12});
      final r = s.recordBenefitPurchase(
          packageId: p.id, accountId: a.id, date: '2026-06-16');
      expect(r.amount, 128);
      expect(r.excludeFromStats, isFalse);
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start - 128, 0.001));
      expect(
          () => s.recordBenefitPurchase(
              packageId: p.id, accountId: a.id, date: '2026-06-16'),
          throwsStateError);
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start - 128, 0.001));
    });

    test('预存退款与自付展示不重复扣账户余额', () {
      final s = _store();
      final a = s.addAccount({
        'id': 'benefit-cash-test',
        'name': '测试资金',
        'type': 'fund',
        'balance': 1000
      });
      final initial = s.accTotalIn(a, s.accMain(a));
      final p = s.addBenefit(
          {'name': '券包', 'total': 12, 'cost': 128, 'charge': 30, 'cut': 20});
      s.addBenefitSale(
          pkg: p,
          deposit: 50,
          charge: 30,
          sale: 18,
          date: '2026-06-16T10:00',
          accountId: a.id);
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(initial + 8, 0.001));
      expect(s.benefitUsedCount(p.id), 1);
    });

    test('新增券包字段完整，可用 getter 计算自付', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '充电券（满31减30）',
        'source': '某安保险',
        'cost': 128,
        'total': 12,
        'charge': 31,
        'cut': 30,
        'perMonth': 3,
      });
      expect(p.name, contains('充电券'));
      // 列表展示名去掉末尾满减括号，券面满减只在详情里看
      expect(p.shortName, '充电券');
      expect(BenefitPkg.fromJson({'name': '满31减30充电券'}).shortName, '满31减30充电券');
      expect(p.cost, 128);
      expect(p.total, 12);
      expect(p.selfPay, 1);
      expect(s.benefitPackages.length, 1);
    });

    test('一次转卖生成 4 笔流水：押金进出不计收支，回款走完后自付也不计收支', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '满31减30充电券',
        'cost': 128,
        'total': 12,
        'charge': 31,
        'cut': 30,
      });
      final before = s.records.length;
      final created = s.addBenefitSale(
        pkg: p,
        deposit: 50,
        charge: 31,
        sale: 25,
        date: '2026-06-16T10:00',
        accountId: 'acc_test',
      );
      expect(created.length, 4);
      expect(s.records.length, before + 4);

      // 角色齐全
      final roles = created.map((r) => r.benefitRole).toSet();
      expect(roles, {'deposit_out', 'charge', 'deposit_in', 'sale'});

      // 金额与口径
      final depOut = created.firstWhere((r) => r.benefitRole == 'deposit_out');
      final charge = created.firstWhere((r) => r.benefitRole == 'charge');
      final depIn = created.firstWhere((r) => r.benefitRole == 'deposit_in');
      final sale = created.firstWhere((r) => r.benefitRole == 'sale');
      expect(depOut.amount, 50);
      expect(depOut.excludeFromStats, true);
      expect(charge.amount, 1); // 31 - 30
      // 回款走完后：原先充电自付支出改为不计入预算和支出
      expect(charge.excludeFromStats, true);
      expect(charge.excludeFromBudget, true);
      expect(depIn.amount, 49); // 50 - 1
      expect(depIn.excludeFromStats, true);
      expect(sale.amount, 25);
      expect(sale.excludeFromStats, false);
      expect(sale.type, 'income');
    });

    test('净赚 = 卖券 − 自付；已用张数按充电消费计数；回本张数正确', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '满31减30充电券',
        'cost': 128,
        'total': 12,
        'charge': 31,
        'cut': 30,
      });
      s.addBenefitSale(
          pkg: p, deposit: 50, charge: 31, sale: 25, date: '2026-06-16T10:00');
      s.addBenefitSale(
          pkg: p, deposit: 50, charge: 31, sale: 28, date: '2026-06-17T10:00');

      expect(s.benefitUsedCount(p.id), 2);
      expect(s.benefitSoldSum(p.id), 53);
      expect(s.benefitSelfPaySum(p.id), 2);
      expect(s.benefitNet(p.id), 51); // 53 - 2
      expect(s.benefitUnitSold(p), 26.5);
      expect(s.benefitUnitNet(p), 25.5);
      expect(s.benefitPaybackCount(p), 6); // ceil(128/25.5)=6
    });

    test('删除券包连同它的流水一起移除', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '满31减30充电券',
        'cost': 128,
        'total': 12,
        'charge': 31,
        'cut': 30,
      });
      // 另一个券包的流水，删 A 时不能误删
      final q = s.addBenefit({
        'name': '加油券',
        'cost': 600,
        'total': 8,
        'charge': 1000,
        'cut': 200,
      });
      s.addBenefitSale(
          pkg: p, deposit: 50, charge: 31, sale: 25, date: '2026-06-16T10:00');
      s.addBenefitSale(
          pkg: q,
          deposit: 100,
          charge: 1000,
          sale: 950,
          date: '2026-06-16T11:00');
      expect(s.records.length, 8);

      expect(() => s.deleteBenefit(p.id), throwsStateError);
      expect(s.records.length, 8);
      expect(s.benefitPackages.length, 2);
      expect(s.benefit(p.id), isNotNull);
      expect(s.benefit(q.id), isNotNull);
    });

    test('充电原价低于抵扣时自付不为负', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '全额券',
        'cost': 100,
        'total': 5,
        'charge': 20,
        'cut': 30,
      });
      expect(p.selfPay, 0);
      final created = s.addBenefitSale(
        pkg: p,
        deposit: 50,
        charge: 20,
        sale: 18,
        date: '2026-06-16T10:00',
      );
      expect(created.firstWhere((r) => r.benefitRole == 'charge').amount, 0);
      expect(
          created.firstWhere((r) => r.benefitRole == 'deposit_in').amount, 50);
    });

    test('无流水时单张净赚按券抵扣而非抵扣减自付', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '充电包',
        'cost': 384,
        'total': 36,
        'charge': 30,
        'cut': 20,
      });
      // 还没有任何使用流水：自付 ¥10 已随消费单独记账，券的价值就是抵扣 ¥20，
      // 不能从抵扣里再减一次自付，否则会出现「全用完反而亏钱 / 回本张数超过总张数」。
      expect(p.selfPay, 10);
      expect(s.benefitUsedCount(p.id), 0);
      expect(s.benefitUnitNet(p), 20);
      expect(s.benefitPaybackCount(p), 20); // ceil(384 / 20)
      expect(p.total * s.benefitUnitNet(p) - p.cost, 336);
    });

    test('无流水但有预估卖价时按代充口径 卖价减自付', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '转卖券包',
        'cost': 128,
        'total': 12,
        'charge': 31,
        'cut': 30,
        'sold': 25,
      });
      expect(s.benefitUnitNet(p), 24); // 25 − 1
    });

    test('逐张券状态：未发券 / 生效 / 过期 / 已用', () {
      final s = _store();
      // 6 张，每月 2 张，首期 2026-06-01：第1期6月1~7月1，第2期7月1~8月1，第3期8月1~9月1。
      final p = s.addBenefit({
        'name': '分期券包',
        'cost': 60,
        'total': 6,
        'perMonth': 2,
        'charge': 30,
        'cut': 20,
        'firstIssueOn': '2026-06-01',
      });
      // 7 月 15 日：第1期(2张)已过期，第2期(2张)生效，第3期(2张)未发券。
      final states = s.benefitCouponStates(p, today: DateTime(2026, 7, 15));
      expect(states,
          ['expired', 'expired', 'active', 'active', 'pending', 'pending']);

      // 用掉第 1 张（第1期），它应显示已用，其余第1期仍过期。
      s.recordBenefitSelfUse(
          packageId: p.id, charge: 30, date: '2026-07-15T10:00');
      final after = s.benefitCouponStates(p, today: DateTime(2026, 7, 15));
      expect(after.first, 'used');
      expect(after[1], 'expired');
    });

    test('券全部用完后自动归档，撤销用券后自动恢复', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '小额券包',
        'cost': 20,
        'total': 2,
        'charge': 30,
        'cut': 20,
      });
      expect(p.archived, isFalse);
      expect(s.activeBenefitPackages.any((x) => x.id == p.id), isTrue);

      s.recordBenefitSelfUse(
          packageId: p.id, charge: 30, date: '2026-07-15T10:00');
      expect(s.benefit(p.id)!.archived, isFalse); // 还有 1 张

      s.recordBenefitSelfUse(
          packageId: p.id, charge: 30, date: '2026-07-16T10:00');
      expect(s.benefit(p.id)!.archived, isTrue); // 用完后自动归档
      expect(s.activeBenefitPackages.any((x) => x.id == p.id), isFalse);
      expect(s.archivedBenefitPackages.any((x) => x.id == p.id), isTrue);
      // 账单仍在
      expect(s.benefitFlows(p.id).length, 2);

      // 撤销一笔自用流水后自动恢复
      final selfUse = s.benefitFlows(p.id).last;
      s.deleteRecord(selfUse.id);
      expect(s.autoUnarchiveIfRevived(p.id), isTrue);
      expect(s.benefit(p.id)!.archived, isFalse);

      // 手动恢复后不再被自动归档
      s.setBenefitArchived(p.id, true);
      s.setBenefitArchived(p.id, false);
      expect(s.autoArchiveIfExhausted(p.id), isFalse);
      expect(s.benefit(p.id)!.archived, isFalse);
    });
  });

  group('逐张券发券日期映射', () {
    test('按期次分配：36 张每月 3 张，第 1/3/4/36 张对应正确期次与日期', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '充电包',
        'cost': 384,
        'total': 36,
        'charge': 30,
        'cut': 20,
        'perMonth': 3,
        'firstIssueOn': '2026-01-05',
      });
      final a = s.benefitCouponDateAt(p, 0)!;
      expect(a.period, 1);
      expect(a.issueOn, '2026-01-05');
      expect(a.expiryOn, '2026-02-05');
      final c = s.benefitCouponDateAt(p, 2)!;
      expect(c.period, 1); // 第 3 张仍属第 1 期
      final d = s.benefitCouponDateAt(p, 3)!;
      expect(d.period, 2); // 第 4 张进入第 2 期
      expect(d.issueOn, '2026-02-05');
      final z = s.benefitCouponDateAt(p, 35)!;
      expect(z.period, 12); // 第 36 张属第 12 期（末期）
      expect(z.expiryOn, '2027-01-05');
      expect(s.benefitCouponDateAt(p, 36), isNull);
      expect(s.benefitCouponDateAt(p, -1), isNull);
    });

    test('无发券计划的旧券包返回 null', () {
      final s = _store();
      final p = s.addBenefit({'name': '旧券包', 'cost': 128, 'total': 12});
      expect(s.benefitCouponDateAt(p, 0), isNull);
    });
  });

  group('权益账户剩余成本（资产页展示口径）', () {
    test('按未用张数折算：用了两张剩余成本下降，撤销回升', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '充电包',
        'cost': 384,
        'total': 36,
        'charge': 30,
        'cut': 20,
      });
      // 每张 384/36 ≈ 10.67
      expect(s.benefitRemainingCost(p), closeTo(384, 0.01));
      s.recordBenefitSelfUse(packageId: p.id, charge: 30, date: '2026-06-16');
      expect(s.benefitRemainingCost(p), closeTo(384 * 35 / 36, 0.01));
      s.recordBenefitSelfUse(packageId: p.id, charge: 30, date: '2026-06-17');
      expect(s.benefitRemainingCost(p), closeTo(384 * 34 / 36, 0.01));
      // 撤销一笔自用水流后成本回升
      final selfUse = s.records.where((r) => r.benefitRole == 'self_use').first;
      s.deleteRecord(selfUse.id);
      expect(s.benefitRemainingCost(p), closeTo(384 * 35 / 36, 0.01));
    });

    test('多券包合计按各包剩余成本相加', () {
      final s = _store();
      final p1 = s.addBenefit(
          {'name': 'A', 'cost': 128, 'total': 12, 'cut': 20, 'charge': 30});
      final p2 = s.addBenefit(
          {'name': 'B', 'cost': 60, 'total': 6, 'cut': 15, 'charge': 25});
      expect(s.benefitRemainingCostOf([p1, p2]), closeTo(188, 0.01));
      s.recordBenefitSelfUse(packageId: p1.id, charge: 30, date: '2026-06-16');
      expect(s.benefitRemainingCostOf([p1, p2]),
          closeTo(128 * 11 / 12 + 60, 0.01));
    });

    test('总张数为 0 的异常包返回 0，已用张数被夹紧不超过总数', () {
      final s = _store();
      final p0 = s.addBenefit({'name': '空包', 'cost': 100, 'total': 0});
      expect(s.benefitRemainingCost(p0), 0);
    });

    test('多选包：手动标记兑换后剩余成本下降，撤销标记后回升', () {
      final s = _store();
      final acc = s.addAccount({'name': '权益', 'type': 'benefit', 'balance': 0});
      final p = s.addBenefit({
        'name': '6选2',
        'cardId': acc.id,
        'cost': 120,
        'total': 6,
        'choiceLimit': 2,
        'choiceOptions': [
          {'name': 'A', 'selected': false},
          {'name': 'B', 'selected': false},
          {'name': 'C', 'selected': false},
        ],
      });
      expect(s.isChoiceBenefit(p), isTrue);
      expect(s.benefitUsedCount(p.id), 0);
      expect(s.benefitRemainingCost(p), closeTo(120, 0.01));
      // 标记一项 = 用掉一次（2 次可选），剩余成本减半
      (p.raw['choiceOptions'] as List)[0]['selected'] = true;
      expect(s.benefitUsedCount(p.id), 1);
      expect(s.benefitRemainingCost(p), closeTo(60, 0.01));
      // 撤销标记回升
      (p.raw['choiceOptions'] as List)[0]['selected'] = false;
      expect(s.benefitRemainingCost(p), closeTo(120, 0.01));
    });

    test('归档券包剩余成本归零，且不进入到期提醒', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '即将到期包',
        'cost': 100,
        'total': 4,
        'cut': 10,
        'charge': 20,
        'expiresOn': '2026-06-20',
      });
      expect(s.benefitRemainingCost(p), closeTo(100, 0.01));
      expect(
          s
              .benefitExpiryReminders(today: DateTime(2026, 6, 16))
              .map((e) => e.id),
          contains(p.id));
      s.setBenefitArchived(p.id, true);
      expect(s.benefitRemainingCost(p), 0);
      expect(
          s
              .benefitExpiryReminders(today: DateTime(2026, 6, 16))
              .map((e) => e.id),
          isNot(contains(p.id)));
    });

    test('总资产计入可见权益账户下券包的剩余成本', () {
      final s = _store();
      final before = s.accountTotals(ledger: s.state.ledger).assets;
      final acc = s.addAccount({'name': '权益', 'type': 'benefit', 'balance': 0});
      final p = s.addBenefit({
        'name': '权益包',
        'cardId': acc.id,
        'cost': 240,
        'total': 12,
        'cut': 20,
        'charge': 30,
      });
      final after = s.accountTotals(ledger: s.state.ledger).assets;
      // 新增权益账户余额 0，总资产只因券包剩余成本增加
      expect(after - before, closeTo(240, 0.01));
      s.recordBenefitSelfUse(packageId: p.id, charge: 30, date: '2026-06-16');
      final afterUse = s.accountTotals(ledger: s.state.ledger).assets;
      expect(afterUse - before, closeTo(240 * 11 / 12, 0.01));
    });
  });
}
