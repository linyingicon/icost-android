import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

AppController _fixtureController() {
  final d = jsonDecode(File('test/fixtures/state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  testWidgets('账户详情：余额、流入流出、逐笔余额与账单口径一致', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _c();
    final s = c.store!;
    final other = s.account('cmb')!;
    final acc = s.addAccount({
      'name': '测试账户',
      'type': 'fund',
      'currency': 'CNY',
      'balance': 0,
    });

    // 支出 100 + 手续费 2 - 优惠 10，收入 50，转出 30
    s.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': acc.id,
      'date': '2026-12-01T10:00',
      'fee': 2,
      'discount': 10,
      'excludeFromStats': false,
      'excludeFromBudget': false,
    });
    s.addRecord({
      'type': 'income',
      'amount': 50,
      'currency': 'CNY',
      'catId': 'salary',
      'accountId': acc.id,
      'date': '2026-12-02T10:00',
    });
    s.addRecord({
      'type': 'transfer',
      'amount': 30,
      'currency': 'CNY',
      'accountId': acc.id,
      'toAccountId': other.id,
      'toCurrency': 'CNY',
      'date': '2026-12-03T10:00',
    });
    c.commit();

    // 数据层：余额 = -100 -2 +10 +50 -30 = -72
    final live = s.account(acc.id)!;
    expect(s.accTotalIn(live, s.accMain(live)), closeTo(-72, 0.001));

    await tester.pumpWidget(MaterialApp(
      home: AccountDetailPage(controller: c, account: live),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 头部余额
    expect(find.text('-¥72.00'), findsOneWidget);
    // 12 月流入流出：流入 50 + 优惠 10；流出 100 + 手续费 2 + 转账 30
    expect(find.text('流出：¥132.00'), findsOneWidget);
    expect(find.text('流入：¥60.00'), findsOneWidget);
  });

  testWidgets('Reward+ 详情：预计积分 / 积分入账行显示积分，不再显示 0 分', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _fixtureController();
    final s = c.store!;
    (s.state.raw['records'] as List).insert(0, <String, dynamic>{
      'id': 'rc_ui_pending',
      'type': 'expense',
      'amount': 4915,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'pulse',
      'note': '美团百惠',
      'date': '2026-11-27T19:00',
      'rcAccountId': 'rc',
      'rcPoints': 100,
      'rcStatus': 'pending',
      'rcSubCurrency': 'CNY',
      'tagIds': <String>[],
      'ledger': s.state.ledger,
    });
    // 只重建积分展示账单，不触发规则重算（保持测试里的 100 分）
    s.relinkLegacyRcCreditRecords();
    c.commit();

    final rc = s.account('rc')!;
    await tester.pumpWidget(MaterialApp(
      home: AccountDetailPage(controller: c, account: rc),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 待到账展示账单不出现在 Reward+ 流水列表（改从总览「预计到账」进入查看）
    expect(find.text('RC 预计积分'), findsNothing);
    expect(find.text('+0 分'), findsNothing);

    // 到账后积分入账行显示正确分数
    expect(s.postRcPointsNow('rc_ui_pending', points: 100), isTrue);
    c.commit();
    await tester.pumpWidget(MaterialApp(
      home: AccountDetailPage(controller: c, account: s.account('rc')!),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('RC 积分入账'), findsOneWidget);
    expect(find.text('+100 分'), findsOneWidget);
    expect(find.text('+0 分'), findsNothing);
  });
}
