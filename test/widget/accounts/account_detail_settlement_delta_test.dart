import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';

AppController _c() {
  final d = jsonDecode(File('test/fixtures/state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Account _fresh(Store s, String name) => s.addAccount({
      'name': name,
      'type': 'fund',
      'currency': 'CNY',
      'balance': 0,
    });

Future<void> _pump(WidgetTester tester, AppController c, Account acc) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  await tester.pumpWidget(MaterialApp(
    home: AccountDetailPage(controller: c, account: acc),
  ));
  await tester.pumpAndSettle(const Duration(milliseconds: 250));
}

void main() {
  testWidgets('延迟到账支出：记账即扣原卡、明细与流出立即体现，到账不重复扣',
      (tester) async {
    addTearDown(() => tester.view.reset());
    final c = _c();
    final s = c.store!;
    final acc = _fresh(s, '延迟到账测试');
    final rec = s.addRecord({
      'type': 'expense',
      'amount': 200,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': acc.id,
      'date': '2026-12-01T10:00',
      'pendingSettlement': true,
      'settlementExpectedAt': '2026-12-26',
      'settlementAccountId': acc.id,
      'tagIds': <String>[],
      'ledger': s.state.ledger,
    });
    c.commit();

    // 未到账即扣原卡，明细与流出立即体现 -200
    expect(s.accTotalIn(s.account(acc.id)!), closeTo(-200, 0.001));
    await _pump(tester, c, s.account(acc.id)!);
    expect(find.text('-¥200.00'), findsWidgets);
    expect(find.text('流出：¥200.00'), findsOneWidget);

    // 部分到账 80：余额与明细不变，不重复扣
    expect(s.confirmSettlementArrival(rec.id, amount: 80), isTrue);
    c.commit();
    expect(s.accTotalIn(s.account(acc.id)!), closeTo(-200, 0.001));
    await _pump(tester, c, s.account(acc.id)!);
    expect(find.text('流出：¥200.00'), findsOneWidget);

    // 全额到账 120：仍不重复扣
    expect(s.confirmSettlementArrival(rec.id, amount: 120), isTrue);
    c.commit();
    expect(s.accTotalIn(s.account(acc.id)!), closeTo(-200, 0.001));
    await _pump(tester, c, s.account(acc.id)!);
    expect(find.text('流出：¥200.00'), findsOneWidget);
  });

  testWidgets('延迟到账支出改选到账卡：原支付卡已扣，到账卡不重复扣',
      (tester) async {
    addTearDown(() => tester.view.reset());
    final c = _c();
    final s = c.store!;
    final from = _fresh(s, '原支付卡');
    final to = _fresh(s, '到账卡');
    final rec = s.addRecord({
      'type': 'expense',
      'amount': 60,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': from.id,
      'date': '2026-12-01T10:00',
      'pendingSettlement': true,
      'settlementExpectedAt': '2026-12-26',
      'settlementAccountId': from.id,
      'tagIds': <String>[],
      'ledger': s.state.ledger,
    });
    expect(s.confirmSettlementArrival(rec.id, accountId: to.id), isTrue);
    c.commit();

    expect(s.accTotalIn(s.account(from.id)!), closeTo(-60, 0.001));
    expect(s.accTotalIn(s.account(to.id)!), closeTo(0, 0.001));

    await _pump(tester, c, s.account(from.id)!);
    expect(find.text('流出：¥60.00'), findsOneWidget);
    await _pump(tester, c, s.account(to.id)!);
    expect(find.text('暂无流水'), findsOneWidget);
  });
}
