import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/automation/presentation/pages/arrivals_page.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(390, 1400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  group('arrivalUrgencyOf 状态判定', () {
    final today = DateTime(2026, 12, 17);
    test('空日期视为手动到账', () {
      expect(arrivalUrgencyOf('', today), ArrivalUrgency.anytime);
    });
    test('今天及之前的日期视为已到期', () {
      expect(arrivalUrgencyOf('2026-12-17', today), ArrivalUrgency.overdue);
      expect(arrivalUrgencyOf('2026-12-16', today), ArrivalUrgency.overdue);
    });
    test('3 天内为临近，超过 3 天为未来', () {
      expect(arrivalUrgencyOf('2026-12-18', today), ArrivalUrgency.soon);
      expect(arrivalUrgencyOf('2026-12-20', today), ArrivalUrgency.soon);
      expect(arrivalUrgencyOf('2026-12-21', today), ArrivalUrgency.future);
    });
  });

  group('arrivalDueTextOf 文案', () {
    final today = DateTime(2026, 12, 17);
    test('已过期 / 今天 / 明天 / N 天', () {
      expect(arrivalDueTextOf('2026-12-15', today), '已过期 2 天');
      expect(arrivalDueTextOf('2026-12-17', today), '今天到账');
      expect(arrivalDueTextOf('2026-12-18', today), '明天到账');
      expect(arrivalDueTextOf('2026-12-22', today), '还有 5 天');
      expect(arrivalDueTextOf('', today), '待手动到账');
    });
  });

  group('buildArrivalItems 构造在途项', () {
    test('退款 / 报销 / 转账 / 收支待入账都被聚合', () {
      final c = _c();
      final s = c.store!;
      final ledger = s.state.ledger;
      // 退款
      final r1 = s.addRecord({
        'type': 'expense',
        'amount': 100,
        'currency': 'CNY',
        'date': '2026-12-10',
        'ledger': ledger,
        'catId': 'food',
      });
      s.setRefundTracking(r1.id, expectedAt: '2026-12-19', target: '京东');
      // 报销
      final r2 = s.addRecord({
        'type': 'expense',
        'amount': 200,
        'currency': 'CNY',
        'date': '2026-12-11',
        'ledger': ledger,
        'catId': 'food',
      });
      s.setClaimTracking(r2.id,
          expectedAt: '2026-12-20', accountId: r2.accountId, target: '公司');
      // 转账在途（需要有效的转出/转入账户）
      final accs = s.state.accounts.where((a) => !a.hidden).toList();
      final from = accs.first;
      final to = accs.length > 1 ? accs[1] : accs.first;
      s.addRecord({
        'type': 'transfer',
        'amount': 300,
        'currency': from.currency,
        'date': '2026-12-12',
        'ledger': ledger,
        'accountId': from.id,
        'toAccountId': to.id,
        'pendingTransfer': true,
        'transferExpectedAt': '2026-12-22',
      });
      final items = buildArrivalItems(s);
      final kinds = items.map((e) => e.kind).toSet();
      expect(kinds.contains('refund'), isTrue);
      expect(kinds.contains('claim'), isTrue);
      expect(kinds.contains('transfer'), isTrue);
      // 按到账日升序
      final dues = items.map((e) => e.due).toList();
      final sorted = [...dues]..sort();
      expect(dues, sorted);
    });

    test('剩余金额 = 总额 - 已到账', () {
      final c = _c();
      final s = c.store!;
      final r = s.addRecord({
        'type': 'expense',
        'amount': 500,
        'currency': 'CNY',
        'date': '2026-12-10',
        'ledger': s.state.ledger,
        'catId': 'food',
      });
      s.setRefundTracking(r.id, expectedAt: '2026-12-19');
      s.settleRefund(r.id, amount: 120);
      final items =
          buildArrivalItems(s).where((e) => e.kind == 'refund').toList();
      expect(items, isNotEmpty);
      final it = items.firstWhere((e) => e.rec.id == r.id);
      expect(it.total, 500);
      expect(it.arrived, 120);
      expect(it.remain, 380);
      expect(it.partial, isTrue);
    });
  });

  testWidgets('待到账页显示合计与在途条目', (tester) async {
    _size(tester);
    final c = _c();
    final s = c.store!;
    final r = s.addRecord({
      'type': 'expense',
      'amount': 888,
      'currency': 'CNY',
      'date': '2026-12-10',
      'ledger': s.state.ledger,
      'catId': 'food',
      'note': '待回收的垫付款',
    });
    s.setRefundTracking(r.id, expectedAt: '2026-12-25');
    await tester.pumpWidget(MaterialApp(home: ArrivalsPage(controller: c)));
    await tester.pumpAndSettle();
    expect(find.text('待到账'), findsWidgets);
    expect(find.byKey(const Key('arrivals-total')), findsOneWidget);
    expect(find.textContaining('待回收的垫付款'), findsWidgets);
  });

  testWidgets('账单页有待到账入口', (tester) async {
    _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: BillsPage(controller: c)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('arrivals-entry')), findsOneWidget);
    await tester.tap(find.byKey(const Key('arrivals-entry')));
    await tester.pumpAndSettle();
    expect(find.byType(ArrivalsPage), findsOneWidget);
  });
}
