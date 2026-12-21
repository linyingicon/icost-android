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

String _ymd(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('自用券消费', () {
    test('只记实际支付支出并扣付款账户，买券成本不重复扣，节省用于回本', () {
      final s = _store();
      final a = s.addAccount({
        'id': 'cash',
        'name': '工资卡',
        'type': 'fund',
        'balance': 1000,
        'openingRecord': true,
      });
      final p = s.addBenefit({
        'name': '满31减30券',
        'cost': 128,
        'total': 3,
        'charge': 31,
        'cut': 30,
        'cardId': a.id,
      });
      s.recordBenefitPurchase(
          packageId: p.id, accountId: a.id, date: '2026-06-01');
      final start = s.accTotalIn(a, s.accMain(a));
      expect(start, closeTo(872, 0.001));

      final r = s.recordBenefitSelfUse(
          packageId: p.id,
          charge: 31,
          accountId: a.id,
          date: '2026-06-02T10:00');
      expect(r.type, 'expense');
      expect(r.amount, 1); // 31 - 30
      expect(r.excludeFromStats, isFalse);
      expect(r.benefitRole, 'self_use');
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(871, 0.001));
      expect(s.benefitUsedCount(p.id), 1);
      expect(s.benefitSelfSavingSum(p.id), 30);
      expect(s.benefitNet(p.id), 30);

      // 用完后不能再自用
      s.recordBenefitSelfUse(
          packageId: p.id,
          charge: 31,
          accountId: a.id,
          date: '2026-06-03T10:00');
      s.recordBenefitSelfUse(
          packageId: p.id,
          charge: 31,
          accountId: a.id,
          date: '2026-06-04T10:00');
      expect(s.benefitUsedCount(p.id), 3);
      expect(
          () => s.recordBenefitSelfUse(
              packageId: p.id,
              charge: 31,
              accountId: a.id,
              date: '2026-06-05T10:00'),
          throwsStateError);
    });

    test('自用原价低于抵扣时实际支付为 0 且仍占一张券；多选权益包不能走普通自用', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '券',
        'cost': 100,
        'total': 2,
        'charge': 31,
        'cut': 30,
      });
      final r = s.recordBenefitSelfUse(
          packageId: p.id, charge: 20, date: '2026-06-02');
      expect(r.amount, 0);
      expect(s.benefitUsedCount(p.id), 1);
      expect(s.benefitSelfSavingSum(p.id), 20);

      final c = s.addBenefit({
        'name': '多选权益',
        'cost': 100,
        'total': 0,
        'choiceLimit': 2,
        'choiceOptions': [
          {'name': '充电', 'threshold': 31, 'discount': 30, 'selected': false},
        ],
      });
      expect(
          () => s.recordBenefitSelfUse(
              packageId: c.id, charge: 31, date: '2026-06-02'),
          throwsStateError);
    });
  });

  group('代充分阶段确认与撤销恢复', () {
    test('预存、部分退款、收款逐步确认与倒序撤销，余额和流水一致', () {
      final s = _store();
      final a = s.addAccount({
        'name': '工资卡',
        'type': 'fund',
        'balance': 1000,
        'openingRecord': true,
      });
      final p = s.addBenefit({
        'name': '满31减30券',
        'cost': 128,
        'total': 2,
        'charge': 31,
        'cut': 30,
      });
      final start = s.accTotalIn(a, s.accMain(a));

      final order = s.createBenefitSaleOrder(
        packageId: p.id,
        deposit: 50,
        charge: 31,
        sale: 25,
        date: '2026-06-16T10:00',
        accountId: a.id,
      );
      // 仅创建代充单不产生任何流水、不改余额
      expect(s.records.where((r) => r.isBenefitFlow), isEmpty);
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start, 0.001));
      expect(s.benefitUsedCount(p.id), 0);
      expect(s.isBenefitSaleOrderDone(order.id), isFalse);

      // 不能跳过前序阶段
      expect(() => s.confirmBenefitSaleStage(order.id, 'refund'),
          throwsStateError);
      expect(() => s.confirmBenefitSaleStage(order.id, 'collect'),
          throwsStateError);

      // ① 预存：扣 50（周转，不计收支）
      s.confirmBenefitSaleStage(order.id, 'deposit');
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start - 50, 0.001));
      expect(s.benefitUsedCount(p.id), 0);
      expect(() => s.confirmBenefitSaleStage(order.id, 'collect'),
          throwsStateError);
      // 幂等：重复确认不重复扣
      s.confirmBenefitSaleStage(order.id, 'deposit');
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start - 50, 0.001));

      // ② 部分退款：退 49，自付 1；charge 只统计不再扣余额
      s.confirmBenefitSaleStage(order.id, 'refund');
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start - 1, 0.001));
      expect(s.benefitUsedCount(p.id), 1);
      expect(s.benefitSelfPaySum(p.id), 1);
      final charge =
          s.benefitFlows(p.id).firstWhere((r) => r.benefitRole == 'charge');
      expect(charge.raw['noBalance'], true);
      expect(charge.amount, 1);

      // 不能先撤销预存
      expect(() => s.revokeBenefitSaleStage(order.id, 'deposit'),
          throwsStateError);

      // ③ 对方收款：+25，净回报 24
      s.confirmBenefitSaleStage(order.id, 'collect');
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start + 24, 0.001));
      expect(s.isBenefitSaleOrderDone(order.id), true);
      expect(s.benefitNet(p.id), 24);

      // 倒序撤销：收款
      expect(() => s.revokeBenefitSaleStage(order.id, 'deposit'),
          throwsStateError);
      s.revokeBenefitSaleStage(order.id, 'collect');
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start - 1, 0.001));
      expect(s.benefitNet(p.id), -1);

      // 撤销退款（同时移除 charge 统计流水，已用张数回退）
      s.revokeBenefitSaleStage(order.id, 'refund');
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start - 50, 0.001));
      expect(s.benefitUsedCount(p.id), 0);
      expect(s.benefitSelfPaySum(p.id), 0);

      // 撤销预存
      s.revokeBenefitSaleStage(order.id, 'deposit');
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start, 0.001));
      expect(s.benefitFlows(p.id), isEmpty);

      // 重新确认后可在退款阶段改实际退款金额，整单撤销全部回滚
      s.confirmBenefitSaleStage(order.id, 'deposit');
      s.confirmBenefitSaleStage(order.id, 'refund', refund: 42);
      expect(s.benefitSaleOrder(order.id)!.selfPay, 8);
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start - 8, 0.001));
      s.confirmBenefitSaleStage(order.id, 'collect');
      expect(s.voidBenefitSaleOrder(order.id), isTrue);
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start, 0.001));
      expect(s.benefitSaleOrder(order.id), isNull);
      expect(s.benefitFlows(p.id), isEmpty);
    });

    test('退款金额不能超过预存金额，也不能为负', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '券',
        'cost': 128,
        'total': 2,
        'charge': 31,
        'cut': 30,
      });
      final o = s.createBenefitSaleOrder(
          packageId: p.id,
          deposit: 50,
          charge: 31,
          sale: 25,
          date: '2026-06-16T10:00');
      s.confirmBenefitSaleStage(o.id, 'deposit');
      expect(() => s.confirmBenefitSaleStage(o.id, 'refund', refund: 60),
          throwsStateError);
      expect(() => s.confirmBenefitSaleStage(o.id, 'refund', refund: -1),
          throwsStateError);
      expect(s.isBenefitSaleStageConfirmed(o.id, 'refund'), isFalse);
    });

    test('一次完成入口仍生成 4 条流水，并带代充单号可撤销', () {
      final s = _store();
      final a = s.addAccount({
        'name': '工资卡',
        'type': 'fund',
        'balance': 1000,
        'openingRecord': true,
      });
      final p = s.addBenefit({
        'name': '券',
        'cost': 128,
        'total': 2,
        'charge': 31,
        'cut': 30,
      });
      final start = s.accTotalIn(a, s.accMain(a));
      final flows = s.addBenefitSale(
          pkg: p,
          deposit: 50,
          charge: 31,
          sale: 25,
          date: '2026-06-16T10:00',
          accountId: a.id);
      expect(flows.length, 4);
      expect(flows.map((r) => r.benefitRole).toSet(),
          {'deposit_out', 'charge', 'deposit_in', 'sale'});
      expect(flows.every((r) => r.raw['benefitSaleId'] != null), isTrue);
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start + 24, 0.001));
      final orderId = '${flows.first.raw['benefitSaleId']}';
      expect(s.voidBenefitSaleOrder(orderId), isTrue);
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start, 0.001));
      expect(s.records.where((r) => r.isBenefitFlow), isEmpty);
    });
  });

  group('到期提醒', () {
    test('只提醒 7 天内或已过期且未用完的券包，按紧急程度排序', () {
      final s = _store();
      final now = DateTime(2026, 6, 16);
      final soon = s.addBenefit({
        'name': '快到期',
        'cost': 128,
        'total': 2,
        'charge': 31,
        'cut': 30,
        'expiresOn': '2026-06-20',
      });
      final expired = s.addBenefit({
        'name': '已过期',
        'cost': 64,
        'total': 1,
        'charge': 10,
        'cut': 5,
        'expiresOn': '2026-06-10',
      });
      final later = s.addBenefit({
        'name': '还早',
        'cost': 64,
        'total': 1,
        'charge': 10,
        'cut': 5,
        'expiresOn': '2026-07-30',
      });
      final none = s.addBenefit({
        'name': '无到期',
        'cost': 64,
        'total': 1,
        'charge': 10,
        'cut': 5,
      });

      expect(s.benefitExpiryDaysLeft(soon, today: now), 4);
      expect(s.benefitExpiryState(soon, today: now), 'expiring');
      expect(s.benefitExpiryState(expired, today: now), 'expired');
      expect(s.benefitExpiryState(later, today: now), 'active');
      expect(s.benefitExpiryState(none, today: now), 'none');
      expect(s.benefitExpiryReminders(today: now).map((p) => p.id).toList(),
          [expired.id, soon.id]);

      // 已用完的券包不再提醒
      s.recordBenefitSelfUse(
          packageId: soon.id, charge: 31, date: '2026-06-16T10:00');
      s.recordBenefitSelfUse(
          packageId: expired.id, charge: 10, date: '2026-06-16T10:01');
      s.recordBenefitSelfUse(
          packageId: soon.id, charge: 31, date: '2026-06-16T10:02');
      expect(s.benefitExpiryReminders(today: now), isEmpty);
    });

    test('每日到期通知同一天只记一次', () async {
      final c = _controller();
      final s = c.store!;
      s.addBenefit({
        'name': '即将到期券',
        'cost': 128,
        'total': 2,
        'charge': 31,
        'cut': 30,
        'expiresOn': '2026-06-18',
      });
      await c.checkBenefitExpiryOncePerDay(today: '2026-06-16');
      expect(s.state.settings.raw['lastBenefitExpiryAlertDay'], '2026-06-16');
    });
  });

  group('购买账单手动删除后的联动', () {
    test('余额退回、解除锁定，可重新登记且不重复记账', () {
      final s = _store();
      final a = s.addAccount({
        'id': 'cash',
        'type': 'fund',
        'balance': 1000,
        'openingRecord': true,
      });
      final p = s.addBenefit({
        'name': '券',
        'cost': 128,
        'total': 12,
        'charge': 31,
        'cut': 30,
        'cardId': a.id,
      });
      final rec = s.recordBenefitPurchase(
          packageId: p.id, accountId: a.id, date: '2026-06-01');
      expect(s.hasBenefitPurchase(p.id), isTrue);
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(872, 0.001));

      expect(s.deleteRecord(rec.id), isTrue);
      expect(s.hasBenefitPurchase(p.id), isFalse);
      expect(s.benefit(p.id)!.purchaseUnlinked, isTrue);
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(1000, 0.001));

      // 解除锁定后可改成本与付款账户
      s.updateBenefit(p.id, {'cost': 150, 'cardId': a.id});
      expect(s.benefit(p.id)!.cost, 150);

      // 重新登记：清除标记并按新成本扣款
      final r2 = s.recordBenefitPurchase(
          packageId: p.id, accountId: a.id, date: '2026-06-02');
      expect(r2.amount, 150);
      expect(s.benefit(p.id)!.purchaseUnlinked, isFalse);
      expect(s.hasBenefitPurchase(p.id), isTrue);
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(850, 0.001));
      expect(
          () => s.recordBenefitPurchase(
              packageId: p.id, accountId: a.id, date: '2026-06-03'),
          throwsStateError);
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(850, 0.001));
    });
  });

  group('历史数据安全迁移', () {
    test('重复券包编号重分配后不再阻塞编辑/删除，且迁移幂等', () {
      final d = _rawState();
      d['benefits'] = [
        {
          'id': 'dup',
          'name': '券A',
          'cost': 128,
          'total': 2,
          'charge': 31,
          'cut': 30
        },
        {
          'id': 'dup',
          'name': '券B',
          'cost': 128,
          'total': 2,
          'charge': 31,
          'cut': 30
        },
        {
          'id': 'ok',
          'name': '券C',
          'cost': 128,
          'total': 2,
          'charge': 31,
          'cut': 30
        },
      ];
      final s = Store(IcostState.fromJson(d));
      expect(s.migrateBenefitData(), isTrue);
      final ids = s.benefitPackages.map((p) => p.id).toList();
      expect(ids.toSet().length, 3);
      expect(ids[0], 'dup');
      expect(ids[2], 'ok');
      expect(s.benefitPackages[1].legacyId, 'dup');
      expect(s.migrateBenefitData(), isFalse);

      // 重分配后的券包可以正常编辑与删除
      final secondId = ids[1];
      s.updateBenefit(secondId, {'name': '券B改'});
      expect(s.benefit(secondId)!.name, '券B改');
      expect(s.deleteBenefit(secondId), 0);
      expect(s.benefitPackages.length, 2);
    });

    test('旧代充 charge 流水补 noBalance 并回补多扣余额，重复执行不重复加钱', () {
      final d = _rawState();
      d['benefits'] = [
        {
          'id': 'p1',
          'name': '券',
          'cost': 128,
          'total': 12,
          'charge': 31,
          'cut': 30
        },
      ];
      d['accounts'] = [
        {
          'id': 'legacy-acc',
          'name': '旧卡',
          'type': 'fund',
          'balance': 998,
          'currency': 'CNY'
        },
      ];
      Map<String, dynamic> rec(
              String id, String type, num amount, String role) =>
          {
            'id': id, 'type': type, 'amount': amount, 'currency': 'CNY',
            'catId': 'benefit_x', 'accountId': 'legacy-acc',
            'date': '2026-06-16T10:00', 'ledger': '默认账本',
            'excludeFromStats': role == 'deposit_out' || role == 'deposit_in',
            'excludeFromBudget': true,
            // addRecord 会把 extra 平铺到账单顶层，历史数据也是顶层字段。
            'benefitPkgId': 'p1', 'benefitRole': role,
          };
      d['records'] = [
        rec('r1', 'expense', 50, 'deposit_out'),
        rec('r2', 'expense', 10, 'charge'), // 旧版未标 noBalance，多扣了 10
        rec('r3', 'income', 40, 'deposit_in'),
        rec('r4', 'income', 18, 'sale'),
      ];
      final s = Store(IcostState.fromJson(d));
      final acc = s.account('legacy-acc')!;
      expect(acc.balance, 998);
      expect(s.migrateBenefitData(), isTrue);
      expect(acc.balance, 1008); // 998 + 10
      expect(
          s.records.firstWhere((r) => r.id == 'r2').raw['noBalance'], isTrue);
      expect(s.migrateBenefitData(), isFalse);
      expect(acc.balance, 1008);
    });

    test('normalizeRulesToCurrent 会执行权益迁移', () {
      final d = _rawState();
      d['benefits'] = [
        {
          'id': 'dup',
          'name': '券A',
          'cost': 128,
          'total': 2,
          'charge': 31,
          'cut': 30
        },
        {
          'id': 'dup',
          'name': '券B',
          'cost': 128,
          'total': 2,
          'charge': 31,
          'cut': 30
        },
      ];
      final s = Store(IcostState.fromJson(d));
      s.normalizeRulesToCurrent();
      expect(s.benefitPackages.map((p) => p.id).toSet().length, 2);
    });
  });

  group('界面联动', () {
    testWidgets('券包详情不再有自用入口；自用核销从记一笔进入并写入流水', (tester) async {
      _size(tester);
      final c = _controller();
      final s = c.store!;
      final pay = s.addAccount({
        'id': 'pay-self',
        'name': '工资卡',
        'type': 'fund',
        'balance': 1000,
        'openingRecord': true,
      });
      final p = s.addBenefit({
        'name': '自用测试券',
        'cost': 128,
        'total': 2,
        'charge': 31,
        'cut': 30,
        'cardId': pay.id,
      });
      await tester.pumpWidget(
          MaterialApp(home: BenefitDetailPage(controller: c, pkgId: p.id)));
      await tester.pumpAndSettle();
      // 详情页不再显示任何自用核销入口
      expect(find.text('自用核销一张'), findsNothing);
      expect(
          find.byWidgetPredicate((w) =>
              w is Icon &&
              w.icon == Icons.confirmation_number_outlined &&
              w.size == 22),
          findsNothing);

      // 从记一笔「权益用券」进入的自用页（预选券包）核销一张
      await tester.pumpWidget(MaterialApp(
          home: BenefitSelfUsePage(controller: c, presetPkgId: p.id)));
      await tester.pumpAndSettle();
      expect(find.text('自用核销'), findsOneWidget);

      await tester.ensureVisible(find.text('确认自用'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认自用'));
      await tester.pumpAndSettle();

      expect(s.benefitUsedCount(p.id), 1);
      final flow =
          s.benefitFlows(p.id).firstWhere((r) => r.benefitRole == 'self_use');
      expect(flow.amount, 1);
      expect(flow.accountId, isNotNull);
      expect(flow.accountId, isNotEmpty);
    });

    testWidgets('从记一笔进入自用页可自选券包并切换', (tester) async {
      _size(tester);
      final c = _controller();
      final s = c.store!;
      final pay = s.addAccount({
        'name': '工资卡',
        'type': 'fund',
        'balance': 1000,
        'openingRecord': true,
      });
      s.addBenefit({
        'name': '甲券',
        'cost': 100,
        'total': 5,
        'charge': 50,
        'cut': 20,
        'cardId': pay.id
      });
      final b = s.addBenefit({
        'name': '乙券',
        'cost': 200,
        'total': 5,
        'charge': 88,
        'cut': 30,
        'cardId': pay.id
      });
      // 不预选券包 → 默认选第一个，可点券包卡切换
      await tester
          .pumpWidget(MaterialApp(home: BenefitSelfUsePage(controller: c)));
      await tester.pumpAndSettle();
      expect(find.text('甲券'), findsOneWidget);
      // 点券包卡弹出选择层
      await tester.tap(find.text('甲券'));
      await tester.pumpAndSettle();
      expect(find.text('选择券包'), findsOneWidget);
      expect(find.text('乙券'), findsWidgets);
      await tester.tap(find.text('乙券').last);
      await tester.pumpAndSettle();
      // 切到乙券后消费原价重填为乙的 88
      final chargeField = find.byType(TextField);
      expect(chargeField, findsOneWidget);
      expect(tester.widget<TextField>(chargeField).controller!.text, '88');
      // 核销的是乙券
      await tester.ensureVisible(find.text('确认自用'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认自用'));
      await tester.pumpAndSettle();
      expect(s.benefitUsedCount(b.id), 1);
    });

    testWidgets('券包详情展示全部代充单，已完成单可再次进入撤销', (tester) async {
      _size(tester);
      final c = _controller();
      final s = c.store!;
      final a = s.addAccount({
        'name': '工资卡',
        'type': 'fund',
        'balance': 1000,
        'openingRecord': true,
      });
      final p = s.addBenefit({
        'name': '详情代充券',
        'cost': 128,
        'total': 2,
        'charge': 31,
        'cut': 30,
      });
      final order = s.createBenefitSaleOrder(
        packageId: p.id,
        deposit: 50,
        charge: 31,
        sale: 25,
        date: '2026-06-16T10:00',
        accountId: a.id,
      );
      s.confirmBenefitSaleStage(order.id, 'deposit');
      s.confirmBenefitSaleStage(order.id, 'refund');
      s.confirmBenefitSaleStage(order.id, 'collect');

      await tester.pumpWidget(
          MaterialApp(home: BenefitDetailPage(controller: c, pkgId: p.id)));
      await tester.pumpAndSettle();
      expect(find.text('代充进度'), findsOneWidget);
      expect(find.text('查看 / 撤销'), findsOneWidget);
      await tester.ensureVisible(find.text('查看 / 撤销'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('查看 / 撤销'));
      await tester.pumpAndSettle();
      expect(find.byType(BenefitSaleOrderPage), findsOneWidget);
      expect(find.text('已完成'), findsOneWidget);
    });

    testWidgets('多选权益包不显示自用入口', (tester) async {
      _size(tester);
      final c = _controller();
      final s = c.store!;
      final p = s.addBenefit({
        'name': '多选权益',
        'cost': 100,
        'total': 0,
        'choiceLimit': 2,
        'choiceOptions': [
          {'name': '充电', 'threshold': 31, 'discount': 30, 'selected': false},
        ],
      });
      await tester.pumpWidget(
          MaterialApp(home: BenefitDetailPage(controller: c, pkgId: p.id)));
      await tester.pumpAndSettle();
      expect(find.text('自用核销一张'), findsNothing);
      expect(
          find.byWidgetPredicate((w) =>
              w is Icon &&
              w.icon == Icons.confirmation_number_outlined &&
              w.size == 22),
          findsNothing);
    });

    testWidgets('代充进度页：确认预存后余额减少，可撤销并整单撤销', (tester) async {
      _size(tester);
      final c = _controller();
      final s = c.store!;
      final a = s.addAccount({
        'name': '工资卡',
        'type': 'fund',
        'balance': 1000,
        'openingRecord': true,
      });
      final p = s.addBenefit({
        'name': '代充测试券',
        'cost': 128,
        'total': 2,
        'charge': 31,
        'cut': 30,
      });
      final start = s.accTotalIn(a, s.accMain(a));
      final order = s.createBenefitSaleOrder(
        packageId: p.id,
        deposit: 50,
        charge: 31,
        sale: 25,
        date: '2026-06-16T10:00',
        accountId: a.id,
      );
      await tester.pumpWidget(MaterialApp(
          home: BenefitSaleOrderPage(controller: c, orderId: order.id)));
      await tester.pumpAndSettle();
      expect(find.text('代充进度'), findsOneWidget);
      expect(find.text('确认预存'), findsOneWidget);
      expect(find.text('确认部分退款'), findsOneWidget);
      expect(find.text('确认收款'), findsOneWidget);

      await tester.tap(find.text('确认预存'));
      await tester.pumpAndSettle();
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start - 50, 0.001));
      expect(find.text('已确认'), findsOneWidget);

      await tester.tap(find.text('撤销').first);
      await tester.pumpAndSettle();
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start, 0.001));
      expect(find.text('确认预存'), findsOneWidget);

      // 再次确认后整单撤销
      await tester.tap(find.text('确认预存'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('撤销整单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('撤销整单'));
      await tester.pumpAndSettle();
      // 确认对话框的“撤销整单”
      await tester.tap(find.text('撤销整单').last);
      await tester.pumpAndSettle();
      expect(s.benefitSaleOrder(order.id), isNull);
      expect(s.accTotalIn(a, s.accMain(a)), closeTo(start, 0.001));
    });

    testWidgets('到期提醒：权益列表与券包详情展示即将到期提示', (tester) async {
      _size(tester);
      final c = _controller();
      final s = c.store!;
      final soon = DateTime.now().add(const Duration(days: 3));
      final p = s.addBenefit({
        'name': '即将到期券',
        'cost': 128,
        'total': 2,
        'charge': 31,
        'cut': 30,
        'expiresOn': _ymd(soon),
      });
      await tester
          .pumpWidget(MaterialApp(home: BenefitListPage(controller: c)));
      await tester.pumpAndSettle();
      expect(find.text('到期提醒'), findsOneWidget);
      expect(find.textContaining('天后到期'), findsWidgets);

      await tester.pumpWidget(
          MaterialApp(home: BenefitDetailPage(controller: c, pkgId: p.id)));
      await tester.pumpAndSettle();
      expect(find.textContaining('到期提醒：'), findsOneWidget);
    });

    testWidgets('购买账单删除后：详情提示已解除登记，编辑页可重新开启登记', (tester) async {
      _size(tester);
      final c = _controller();
      final s = c.store!;
      final pay = s.addAccount({
        'id': 'pay-link',
        'name': '工资卡',
        'type': 'fund',
        'balance': 1000,
        'openingRecord': true,
      });
      final p = s.addBenefit({
        'name': '联动测试券',
        'cost': 128,
        'total': 2,
        'charge': 31,
        'cut': 30,
        'cardId': pay.id,
      });
      final rec = s.recordBenefitPurchase(
          packageId: p.id, accountId: pay.id, date: '2026-06-01');
      s.deleteRecord(rec.id);

      await tester.pumpWidget(
          MaterialApp(home: BenefitDetailPage(controller: c, pkgId: p.id)));
      await tester.pumpAndSettle();
      expect(find.textContaining('购买账单已从账单页删除'), findsOneWidget);

      await tester.pumpWidget(
          MaterialApp(home: BenefitFormPage(controller: c, editId: p.id)));
      await tester.pumpAndSettle();
      expect(find.textContaining('可重新开启登记'), findsOneWidget);
      final purchaseSwitch = find.descendant(
        of: find.widgetWithText(SwitchListTile, '登记购买账单'),
        matching: find.byType(Switch),
      );
      expect(tester.widget<Switch>(purchaseSwitch).value, isFalse);
    });
  });

  group('首期时间自动算到期', () {
    test('期数 = 券总数 ÷ 每月发券向上取整，到期日 = 首期 + 期数个月，月末收敛', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '月发券',
        'cost': 128,
        'total': 12,
        'perMonth': 3,
        'charge': 31,
        'cut': 30,
        'firstIssueOn': '2026-12-17',
      });
      expect(s.benefitPeriods(p), 4);
      expect(s.benefitFinalExpiryYmd(p), '2027-04-17');
      expect(
          s.benefitExpiryYmd(p, today: DateTime(2026, 12, 17)), '2027-01-17');
      expect(s.benefitExpiryDaysLeft(p, today: DateTime(2027, 4, 10)), 7);
      expect(s.benefitExpiryState(p, today: DateTime(2027, 4, 10)), 'expiring');

      // 1 月 31 日 + 3 个月 = 4 月 30 日（不溢出到 5 月）
      final p2 = s.addBenefit({
        'name': '月末券',
        'cost': 64,
        'total': 3,
        'perMonth': 1,
        'charge': 10,
        'cut': 5,
        'firstIssueOn': '2026-01-31',
      });
      expect(s.benefitPeriods(p2), 3);
      expect(s.benefitFinalExpiryYmd(p2), '2026-04-30');

      // 每月发券多于总数时仍按 1 期
      final p3 = s.addBenefit({
        'name': '单期券',
        'cost': 64,
        'total': 2,
        'perMonth': 5,
        'charge': 10,
        'cut': 5,
        'firstIssueOn': '2026-02-28',
      });
      expect(s.benefitPeriods(p3), 1);
      expect(s.benefitFinalExpiryYmd(p3), '2026-03-28');
    });

    test('每期发券后 1 个月到期，末期张数按总数补齐', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '按月到期券',
        'cost': 128,
        'total': 10,
        'perMonth': 3,
        'charge': 31,
        'cut': 30,
        'firstIssueOn': '2026-05-20',
      });
      final schedule = s.benefitIssueSchedule(p);
      expect(schedule.length, 4);
      expect(schedule.map((e) => e.issueOn),
          ['2026-05-20', '2026-06-20', '2026-07-20', '2026-08-20']);
      expect(schedule.map((e) => e.expiryOn),
          ['2026-06-20', '2026-07-20', '2026-08-20', '2026-09-20']);
      expect(schedule.map((e) => e.count), [3, 3, 3, 1]);
      expect(schedule.last.expiryOn, s.benefitExpiryYmd(p));

      final exact = s.addBenefit({
        'name': '整除券',
        'cost': 128,
        'total': 12,
        'perMonth': 3,
        'charge': 31,
        'cut': 30,
        'firstIssueOn': '2026-12-17',
      });
      expect(s.benefitIssueSchedule(exact).map((e) => e.count), [3, 3, 3, 3]);
      expect(s.benefitIssueSchedule(exact).first.expiryOn, '2027-01-17');
      expect(s.benefitIssueSchedule(exact).last.expiryOn, '2027-04-17');
    });

    testWidgets('券包详情点格子显示该张券的发券与到期日期', (tester) async {
      _size(tester);
      final c = _controller();
      final p = c.store!.addBenefit({
        'name': '分期到期券',
        'cost': 128,
        'total': 12,
        'perMonth': 3,
        'charge': 31,
        'cut': 30,
        'firstIssueOn': '2026-12-17',
      });
      await tester.pumpWidget(
          MaterialApp(home: BenefitDetailPage(controller: c, pkgId: p.id)));
      await tester.pumpAndSettle();
      // 已无独立「发券与到期」卡片，日期收进格子点击里
      expect(find.text('发券与到期'), findsNothing);
      // 点第 1 张券（第 1 期），显示其发券与到期
      final firstCell = find
          .byWidgetPredicate((w) => w is Tooltip && w.message == '第 1 张 · 生效中');
      expect(firstCell, findsOneWidget);
      await tester.ensureVisible(firstCell);
      await tester.tap(firstCell);
      await tester.pumpAndSettle();
      expect(
          find.textContaining('2026-12-17 发券 → 2027-01-17 到期'), findsOneWidget);
      expect(find.textContaining('第 1 期'), findsWidgets);
      // 再点同一张：收起日期行（toggle）
      await tester.tap(firstCell);
      await tester.pumpAndSettle();
      expect(
          find.textContaining('2026-12-17 发券 → 2027-01-17 到期'), findsNothing);
      // 再点一次重新展开
      await tester.tap(firstCell);
      await tester.pumpAndSettle();
      expect(
          find.textContaining('2026-12-17 发券 → 2027-01-17 到期'), findsOneWidget);
      // 点第 4 张券（进入第 2 期，发券日 2027-01-17 在未来，状态为未发券）
      final fourthCell = find
          .byWidgetPredicate((w) => w is Tooltip && w.message == '第 4 张 · 未发券');
      await tester.ensureVisible(fourthCell);
      await tester.tap(fourthCell);
      await tester.pumpAndSettle();
      expect(
          find.textContaining('2027-01-17 发券 → 2027-02-17 到期'), findsOneWidget);
      expect(find.textContaining('第 2 期'), findsWidgets);
    });

    test('首期优先于旧到期日，提醒按首期推算；清空两个日期后不再到期提醒', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '双日期券',
        'cost': 128,
        'total': 6,
        'perMonth': 3,
        'charge': 31,
        'cut': 30,
        'firstIssueOn': '2026-05-12',
        'expiresOn': '2026-06-20',
      });
      expect(s.benefitExpiryYmd(p), '2026-07-12');
      expect(
          s
              .benefitExpiryReminders(today: DateTime(2026, 7, 10))
              .map((e) => e.id),
          [p.id]);

      s.updateBenefit(p.id, {'firstIssueOn': '2026-06-01'});
      expect(s.benefitExpiryYmd(s.benefit(p.id)!), '2026-08-01');

      s.updateBenefit(p.id, {'firstIssueOn': null, 'expiresOn': null});
      expect(s.benefitExpiryYmd(s.benefit(p.id)!), isNull);
      expect(s.benefitExpiryState(s.benefit(p.id)!), 'none');
      expect(s.benefitExpiryReminders(today: DateTime(2026, 7, 10)), isEmpty);
    });

    test('状态与提醒按当期到期日逐月推进，末期满期另行展示', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '逐月到期券',
        'cost': 128,
        'total': 12,
        'perMonth': 3,
        'charge': 31,
        'cut': 30,
        'firstIssueOn': '2026-12-17',
      });
      final current = s.benefit(p.id)!;
      expect(s.benefitExpiryYmd(current, today: DateTime(2026, 12, 10)),
          '2027-01-17');
      expect(s.benefitFinalExpiryYmd(current), '2027-04-17');
      expect(s.benefitExpiryState(current, today: DateTime(2027, 1, 12)),
          'expiring');
      expect(
          s
              .benefitExpiryReminders(today: DateTime(2027, 1, 12))
              .map((e) => e.id),
          [p.id]);
      // 第 1 期过后自动顺延到第 2 期到期日
      expect(s.benefitExpiryYmd(current, today: DateTime(2027, 1, 18)),
          '2027-02-17');
      expect(s.benefitExpiryState(current, today: DateTime(2027, 1, 18)),
          'active');
      expect(s.benefitExpiryYmd(current, today: DateTime(2027, 4, 10)),
          '2027-04-17');
    });

    test('旧数据只有 expiresOn 时继续沿用，不受新规则影响', () {
      final s = _store();
      final p = s.addBenefit({
        'name': '旧券',
        'cost': 128,
        'total': 12,
        'perMonth': 3,
        'charge': 31,
        'cut': 30,
        'expiresOn': '2026-06-18',
      });
      expect(p.firstIssueOn, isNull);
      expect(s.benefitExpiryYmd(p), '2026-06-18');
      expect(s.benefitExpiryState(p, today: DateTime(2026, 6, 16)), 'expiring');
    });

    testWidgets('新增权益显示首期时间与自动到期预览，不再显示到期日期', (tester) async {
      _size(tester);
      final c = _controller();
      await tester
          .pumpWidget(MaterialApp(home: BenefitFormPage(controller: c)));
      await tester.pumpAndSettle();
      expect(find.text('首期时间'), findsOneWidget);
      expect(find.text('到期日期'), findsNothing);
      await tester.ensureVisible(find.text('首期时间'));
      await tester.pumpAndSettle();
      expect(find.textContaining('每期券当月有效'), findsOneWidget);
    });

    testWidgets('编辑旧数据展示沿用原到期日提示，详情显示到期日', (tester) async {
      _size(tester);
      final c = _controller();
      final s = c.store!;
      final p = s.addBenefit({
        'name': '旧到期券',
        'cost': 128,
        'total': 12,
        'perMonth': 3,
        'charge': 31,
        'cut': 30,
        'expiresOn': '2026-06-18',
      });
      await tester.pumpWidget(
          MaterialApp(home: BenefitFormPage(controller: c, editId: p.id)));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('首期时间'));
      await tester.pumpAndSettle();
      expect(find.textContaining('旧数据沿用原到期日 2026-06-18'), findsOneWidget);

      await tester.pumpWidget(
          MaterialApp(home: BenefitDetailPage(controller: c, pkgId: p.id)));
      await tester.pumpAndSettle();
      // 回本分析改为账单实际收益：不再显示单张理论推算字段
      expect(find.text('首期时间'), findsNothing);
      expect(find.text('付款账户'), findsNothing);
      expect(find.textContaining('以下数字均来自本券包关联账单'), findsOneWidget);
      expect(find.text('卖券收入'), findsOneWidget);
      expect(find.text('自用省下'), findsOneWidget);
      expect(find.text('充电自付'), findsOneWidget);
      expect(find.text('单张净赚'), findsNothing);
      expect(find.text('回本所需张数'), findsNothing);
      expect(find.text('全用完总净赚'), findsNothing);
    });

    testWidgets('回本分析按账单实际收益统计：卖券、自用节省、充电自付与累计净赚', (tester) async {
      _size(tester);
      final c = _controller();
      final s = c.store!;
      final pay = s.addAccount({
        'name': '工资卡',
        'type': 'fund',
        'balance': 1000,
        'openingRecord': true,
      });
      final p = s.addBenefit({
        'name': '收益统计券',
        'cost': 128,
        'total': 10,
        'charge': 31,
        'cut': 30,
        'cardId': pay.id,
      });
      // 自用 2 张：每张省 30 → 自用省下 60，实付各 1
      for (var i = 0; i < 2; i++) {
        s.recordBenefitSelfUse(
          packageId: p.id,
          charge: 31,
          accountId: pay.id,
          date: '2026-12-17',
        );
      }
      expect(s.benefitUsedCount(p.id), 2);
      expect(s.benefitSelfSavingSum(p.id), 60);
      expect(s.benefitSelfPaySum(p.id), 0);
      expect(s.benefitSoldSum(p.id), 0);
      expect(s.benefitNet(p.id), 60);

      await tester.pumpWidget(
          MaterialApp(home: BenefitDetailPage(controller: c, pkgId: p.id)));
      await tester.pumpAndSettle();
      // 新卡显示账单实际收益，不含单张理论字段（断言不依赖滚动可见性）
      expect(find.textContaining('以下数字均来自本券包关联账单'), findsOneWidget);
      expect(find.text('自用省下'), findsOneWidget);
      expect(find.text('卖券收入'), findsOneWidget);
      expect(find.text('充电自付'), findsOneWidget);
      expect(find.text('单张净赚'), findsNothing);
      expect(find.text('回本所需张数'), findsNothing);
      expect(find.text('全用完总净赚'), findsNothing);
    });
  });
}
