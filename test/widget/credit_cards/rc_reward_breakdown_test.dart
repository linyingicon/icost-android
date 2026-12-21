import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/credit_cards/domain/entities/rc_rewards.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';

AppController _fixture() {
  final d = jsonDecode(File('test/fixtures/state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  AppController seeded() {
    final c = _fixture();
    final s = c.store!;
    final base = <String, dynamic>{
      'type': 'expense',
      'accountId': 'pulse',
      'catId': 'food',
      'currency': 'CNY',
      'rcAccountId': 'rc',
      'rcStatus': 'posted',
      'tagIds': <String>[],
      'ledger': s.state.ledger,
      'date': '2026-11-27T19:00',
    };
    (s.state.raw['records'] as List).insert(0, <String, dynamic>{
      ...base,
      'id': 'rc_brk_base',
      'amount': 2500,
      'note': '基础档专属消费',
      'rcBasePoints': 100,
    });
    (s.state.raw['records'] as List).insert(0, <String, dynamic>{
      ...base,
      'id': 'rc_brk_choice',
      'amount': 5000,
      'note': '最红档专属消费',
      'rcBasePoints': 100,
      'rcChoicePoints': 200,
      'rcChoiceEligible': 5000,
    });
    (s.state.raw['records'] as List).insert(0, <String, dynamic>{
      ...base,
      'id': 'rc_brk_mainland',
      'amount': 8000,
      'note': '内地档专属消费',
      'rcBasePoints': 100,
      'rcMainlandPoints': 300,
      'rcMainlandEligible': 8000,
    });
    c.commit();
    return c;
  }

  Future<void> tapRow(WidgetTester tester, String label) async {
    final hit = find.ancestor(
      of: find.text(label),
      matching: find.byType(GestureDetector),
    );
    expect(hit, findsWidgets, reason: '$label 整行应可点击');
    await tester.tap(hit.first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
  }

  testWidgets('最红一行点进明细：只看最红消费与对应 RC', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = seeded();
    await tester.pumpWidget(MaterialApp(
      home: AccountDetailPage(controller: c, account: c.store!.account('rc')!),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tapRow(tester, '最红自主奖赏 2.4%');

    expect(find.text('最红自主奖赏 2.4%'), findsOneWidget);
    expect(find.textContaining('对应消费与 RC'), findsOneWidget);
    expect(find.textContaining('最红档专属消费'), findsOneWidget);
    expect(find.text('RC +200 分'), findsOneWidget);
    expect(find.textContaining('基础档专属消费'), findsNothing);
    expect(find.textContaining('内地档专属消费'), findsNothing);
  });

  testWidgets('内地加码一行点进明细：只看内地消费与对应 RC', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = seeded();
    final label = rcMainlandTierTitle(DateTime.now().year);
    await tester.pumpWidget(MaterialApp(
      home: AccountDetailPage(controller: c, account: c.store!.account('rc')!),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tapRow(tester, label);

    expect(find.text(label), findsOneWidget);
    expect(find.textContaining('内地档专属消费'), findsOneWidget);
    expect(find.text('RC +300 分'), findsOneWidget);
    expect(find.textContaining('最红档专属消费'), findsNothing);
  });

  testWidgets('基础汇总一行点进明细：列出本账户当年全部消费及其基础 RC', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = seeded();
    await tester.pumpWidget(MaterialApp(
      home: AccountDetailPage(controller: c, account: c.store!.account('rc')!),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tapRow(tester, '基础回赠 0.4%');

    expect(find.text('基础回赠 0.4%'), findsOneWidget);
    expect(find.textContaining('基础档专属消费'), findsOneWidget);
    expect(find.textContaining('最红档专属消费'), findsOneWidget);
    expect(find.textContaining('内地档专属消费'), findsOneWidget);
    expect(find.text('RC +100 分'), findsNWidgets(3));
  });

  testWidgets('明细行可进入原消费账单详情', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = seeded();
    await tester.pumpWidget(MaterialApp(
      home: AccountDetailPage(controller: c, account: c.store!.account('rc')!),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tapRow(tester, '最红自主奖赏 2.4%');

    final row = find.ancestor(
      of: find.textContaining('最红档专属消费'),
      matching: find.byType(InkWell),
    );
    expect(row, findsWidgets);
    await tester.tap(row.first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.textContaining('最红档专属消费'), findsWidgets);
    expect(find.text('账单详情'), findsOneWidget);
  });
}
