import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/benefits/presentation/pages/benefit_pages.dart';

AppController _controller() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  d['benefits'] = <dynamic>[];
  d['records'] = <dynamic>[];
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(390, 1200);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

Finder _hint(String hint) => find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == hint,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('券包归属账户与付款账户分开保存，编辑迁移归属不覆盖付款账户', () {
    final c = _controller();
    final s = c.store!;
    final owner =
        s.addAccount({'id': 'owner-a', 'name': '充电权益', 'type': 'benefit'});
    final pay = s.addAccount(
        {'id': 'pay-a', 'name': '工资卡', 'type': 'fund', 'balance': 1000});

    final p = s.addBenefit({
      'name': '测试券包',
      'cost': 128,
      'total': 12,
      'ownerAccountId': owner.id,
      'cardId': pay.id,
    });
    expect(p.ownerAccountId, owner.id);
    expect(p.cardId, pay.id);
    expect(p.linkedAccountId, owner.id);

    final restored = IcostState.fromJson(
        jsonDecode(jsonEncode(s.state.raw)) as Map<String, dynamic>);
    final saved = restored.benefits.single;
    expect(saved.ownerAccountId, owner.id);
    expect(saved.cardId, pay.id);

    s.updateBenefit(p.id, {'ownerAccountId': null, 'cardId': pay.id});
    expect(s.benefit(p.id)!.ownerAccountId, isNull);
    // 老数据回退仍按付款账户关联，不丢历史归属。
    expect(s.benefit(p.id)!.linkedAccountId, pay.id);
  });

  test('购买账单已登记后，成本和付款账户不能被改到与账单不一致', () {
    final c = _controller();
    final s = c.store!;
    final pay = s.addAccount({'name': '工资卡', 'type': 'fund', 'balance': 1000});
    final other =
        s.addAccount({'name': '另一张卡', 'type': 'fund', 'balance': 500});
    final p = s.addBenefit({
      'name': '已买券包',
      'cost': 128,
      'total': 12,
      'charge': 31,
      'cut': 30,
      'cardId': pay.id,
    });
    s.recordBenefitPurchase(
        packageId: p.id, accountId: pay.id, date: '2026-06-16');

    expect(() => s.updateBenefit(p.id, {'cost': 200}), throwsStateError);
    expect(() => s.updateBenefit(p.id, {'cardId': other.id}), throwsStateError);
    expect(s.benefit(p.id)!.cost, 128);
    expect(s.benefit(p.id)!.cardId, pay.id);
  });

  testWidgets('新增券包登记购买账单，扣付款账户余额且计入收支', (tester) async {
    _size(tester);
    final c = _controller();
    final s = c.store!;
    final owner =
        s.addAccount({'id': 'owner-ui', 'name': '充电权益', 'type': 'benefit'});
    final pay = s.addAccount({
      'id': 'pay-ui',
      'name': '工资卡',
      'type': 'fund',
      'balance': 1000,
    });
    final start = s.accTotalIn(pay, s.accMain(pay));

    await tester.pumpWidget(MaterialApp(
        home: BenefitFormPage(
      controller: c,
      presetCardId: owner.id,
    )));
    await tester.pumpAndSettle();

    expect(find.text('登记购买账单'), findsOneWidget);
    final purchaseSwitch = find.descendant(
      of: find.widgetWithText(SwitchListTile, '登记购买账单'),
      matching: find.byType(Switch),
    );
    expect(tester.widget<Switch>(purchaseSwitch).value, isTrue);
    expect(find.text('付款账户'), findsOneWidget);
    expect(find.text('所属权益账户'), findsOneWidget);

    await tester.enterText(_hint('输入优惠券包名称'), '128元充电券包');
    await tester.enterText(_hint('128'), '128');
    await tester.enterText(_hint('12'), '12');
    await tester.enterText(_hint('31'), '31');
    await tester.enterText(_hint('30'), '30');

    await tester.tap(find.text('付款账户'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('工资卡'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(s.benefitPackages.length, 1);
    final p = s.benefitPackages.single;
    expect(p.name, '128元充电券包');
    expect(p.ownerAccountId, owner.id);
    expect(p.cardId, pay.id);

    final purchase =
        s.benefitFlows(p.id).where((r) => r.benefitRole == 'purchase');
    expect(purchase.length, 1);
    expect(purchase.single.amount, 128);
    expect(purchase.single.excludeFromStats, isFalse);
    expect(purchase.single.excludeFromBudget, isTrue);
    expect(purchase.single.note, contains('购买券包'));
    expect(s.accTotalIn(pay, s.accMain(pay)), closeTo(start - 128, 0.001));
  });

  testWidgets('已有购买流水时再次编辑保存不会重复记账', (tester) async {
    _size(tester);
    final c = _controller();
    final s = c.store!;
    final pay = s.addAccount({'name': '付款卡', 'type': 'fund', 'balance': 1000});
    final p = s.addBenefit({
      'name': '已买券包',
      'cost': 128,
      'total': 12,
      'charge': 31,
      'cut': 30,
      'cardId': pay.id,
    });
    s.recordBenefitPurchase(
        packageId: p.id, accountId: pay.id, date: '2026-06-16');

    await tester.pumpWidget(MaterialApp(
        home: BenefitFormPage(
      controller: c,
      editId: p.id,
    )));
    await tester.pumpAndSettle();

    final purchaseSwitch = find.descendant(
      of: find.widgetWithText(SwitchListTile, '登记购买账单'),
      matching: find.byType(Switch),
    );
    expect(tester.widget<Switch>(purchaseSwitch).value, isTrue);
    expect(tester.widget<Switch>(purchaseSwitch).onChanged, isNull);
    expect(find.text('已登记购买流水，成本与付款账户不可修改'), findsOneWidget);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(
        s.benefitFlows(p.id).where((r) => r.benefitRole == 'purchase').length,
        1);
    expect(s.benefitPackages.length, 1);
  });

  testWidgets('编辑无购买账单的旧券包，选择付款账户后自动登记扣款', (tester) async {
    _size(tester);
    final c = _controller();
    final s = c.store!;
    final pay = s.addAccount({'name': '工资卡', 'type': 'fund', 'balance': 1000});
    // 旧券包没有购买流水，编辑页「登记购买账单」默认关闭。
    final p = s.addBenefit({
      'name': '旧券包',
      'cost': 128,
      'total': 12,
      'charge': 31,
      'cut': 30,
    });
    expect(s.hasBenefitPurchase(p.id), isFalse);

    await tester.pumpWidget(MaterialApp(
        home: BenefitFormPage(
      controller: c,
      editId: p.id,
    )));
    await tester.pumpAndSettle();

    final purchaseSwitch = find.descendant(
      of: find.widgetWithText(SwitchListTile, '登记购买账单'),
      matching: find.byType(Switch),
    );
    expect(tester.widget<Switch>(purchaseSwitch).value, isFalse);

    // 选择付款账户 => 自动开启记账开关
    await tester.ensureVisible(find.text('付款账户'));
    await tester.tap(find.text('付款账户'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('工资卡'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(purchaseSwitch).value, isTrue);

    final start = s.accTotalIn(pay, s.accMain(pay));
    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final purchase =
        s.benefitFlows(p.id).where((r) => r.benefitRole == 'purchase');
    expect(purchase.length, 1);
    expect(purchase.single.amount, 128);
    expect(s.accTotalIn(pay, s.accMain(pay)), closeTo(start - 128, 0.001));
  });
}
