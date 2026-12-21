import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/features/benefits/presentation/pages/benefit_pages.dart';
import 'package:youshu_app/features/records/presentation/widgets/record_face.dart';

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

  test('独立转卖流水按名称生成图标与标签，不再全部显示餐饮', () {
    final s = Store(IcostState.fromJson(_rawState()));
    final a = s.addAccount({
      'name': '工资卡',
      'type': 'fund',
      'balance': 1000,
      'openingRecord': true,
    });
    final order = s.createBenefitSaleOrder(
      packageId: null,
      deposit: 50,
      charge: 31,
      couponThreshold: 31,
      couponCut: 30,
      date: '2026-06-16T10:00',
      accountId: a.id,
    );
    s.confirmBenefitSaleStage(order.id, 'deposit');
    s.confirmBenefitSaleStage(order.id, 'refund');
    s.confirmBenefitSaleStage(order.id, 'collect', salePrice: 25);

    final faces =
        s.benefitSaleFlows(order.id).map((r) => recordFace(s, r)).toList();
    expect(faces.map((f) => f.name).toSet(), {'押金充值', '押金退回', '充电消费', '卖券收款'});
    for (final f in faces) {
      expect(f.name, isNot('餐饮'));
      expect(f.icon, isNot(contains('food')));
    }
  });

  test('分类缺失的自动流水按备注名称生成图标与标签', () {
    final s = Store(IcostState.fromJson(_rawState()));
    final a = s.addAccount({
      'name': '工资卡',
      'type': 'fund',
      'balance': 1000,
      'openingRecord': true,
    });
    final claim = s.addRecord({
      'type': 'income',
      'amount': 20,
      'catId': 'claim',
      'accountId': a.id,
      'note': '报销 · 午餐',
      'date': '2026-06-16T10:00',
    });
    final face = recordFace(s, claim);
    expect(face.name, isNot('餐饮'));
    expect(face.icon, contains('🧾'));
  });

  test('备注名称自动匹配分类：打车/午餐/房租按名称选图标与标签', () {
    final s = Store(IcostState.fromJson(_rawState()));
    expect(s.autoCategoryIdFor('expense', '滴滴打车回家'), 'transport_taxi');
    expect(s.autoCategoryIdFor('expense', '和同事吃午餐'), 'food_lunch');
    expect(s.autoCategoryIdFor('expense', '7月房租'), 'house_rent');
    expect(s.autoCategoryIdFor('expense', '地铁通勤'), 'transport_metro');
    expect(s.autoCategoryIdFor('income', '6月工资'), 'salary');
    expect(s.autoCategoryIdFor('income', '报销差旅费'), isNotNull);
  });

  testWidgets('权益账户详情可重新进入代充进度并登记后续回款', (tester) async {
    final c = _controller();
    final s = c.store!;
    final acc = s.addAccount({
      'name': '权益账户',
      'type': 'benefit',
      'balance': 0,
    });
    final cash = s.addAccount({
      'name': '工资卡',
      'type': 'fund',
      'balance': 1000,
      'openingRecord': true,
    });
    final order = s.createBenefitSaleOrder(
      packageId: null,
      deposit: 50,
      charge: 32,
      couponThreshold: 31,
      couponCut: 30,
      date: '2026-06-16T10:00',
      accountId: cash.id,
    );
    s.confirmBenefitSaleStage(order.id, 'deposit');
    s.confirmBenefitSaleStage(order.id, 'refund');
    c.commit();

    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());
    await tester.pumpWidget(
      MaterialApp(home: AccountDetailPage(controller: c, account: acc)),
    );
    await tester.pumpAndSettle();

    expect(find.text('代充进度'), findsOneWidget);
    await tester.tap(find.text('代充进度'));
    await tester.pumpAndSettle();
    expect(find.byType(BenefitSaleOrdersPage), findsOneWidget);
    expect(find.textContaining('回款待登记'), findsOneWidget);

    await tester.tap(find.textContaining('回款待登记'));
    await tester.pumpAndSettle();
    expect(find.byType(BenefitSaleOrderPage), findsOneWidget);
    expect(find.text('登记回款'), findsOneWidget);
    await tester.tap(find.text('登记回款'));
    await tester.pumpAndSettle();
    expect(find.text('券卖出价（回款另加超出满减门槛部分）'), findsWidgets);
  });
}
