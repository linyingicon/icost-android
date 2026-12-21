import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/features/records/presentation/pages/record_detail_page.dart';
import 'package:youshu_app/features/automation/presentation/pages/tracking_page.dart';

AppController _fixture() {
  final d = jsonDecode(File('test/fixtures/state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  testWidgets('待到账明细：剩余为 0 的 RC 积分不显示', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _fixture();
    final s = c.store!;
    // 一笔 pending 但已全部到账（剩余 0），不应出现在待到账明细
    (s.state.raw['records'] as List).insert(0, <String, dynamic>{
      'id': 'rc_zero',
      'type': 'expense',
      'amount': 4915,
      'currency': 'CNY',
      'accountId': 'pulse',
      'note': '零分待到账',
      'date': '2026-11-27T19:00',
      'rcAccountId': 'rc',
      'rcPoints': 100,
      'rcStatus': 'pending',
      'rcSubCurrency': 'CNY',
      'rcArrivedPoints': 100,
      'tagIds': <String>[],
      'ledger': s.state.ledger,
    });
    c.commit();

    await tester.pumpWidget(MaterialApp(
      home: TrackingPage(controller: c, kind: 'rc'),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('零分待到账'), findsNothing);
  });

  testWidgets('已到账积分改少后，差额回到待到账明细', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _fixture();
    final s = c.store!;
    (s.state.raw['records'] as List).insert(0, <String, dynamic>{
      'id': 'rc_edit',
      'type': 'expense',
      'amount': 4915,
      'currency': 'CNY',
      'accountId': 'pulse',
      'note': '减少后退回',
      'date': '2026-11-27T19:00',
      'rcAccountId': 'rc',
      'rcPoints': 300,
      'rcStatus': 'posted',
      'rcSubCurrency': 'CNY',
      'rcArrivedPoints': 300,
      'rcPostLogs': [
        {'at': '2026-12-01T10:00', 'points': 300},
      ],
      'tagIds': <String>[],
      'ledger': s.state.ledger,
    });
    s.relinkLegacyRcCreditRecords();
    c.commit();

    // 在 Reward+ 详情把已到账积分从 300 改少到 100
    expect(s.setRcArrivedPoints('rc_edit', 100), isTrue);
    c.commit();

    final rec = s.state.records.firstWhere((r) => r.id == 'rc_edit');
    expect(rec.rcArrivedPoints, closeTo(100, 1e-9));
    expect(rec.rcStatus, 'pending');

    await tester.pumpWidget(MaterialApp(
      home: TrackingPage(controller: c, kind: 'rc'),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 差额 200 应出现在待到账明细
    expect(find.text('减少后退回'), findsOneWidget);
    expect(find.text('200.00 分'), findsWidgets);
  });

  testWidgets('部分登记入账后，已到账积分出现在 Reward+ 外部流水', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _fixture();
    final s = c.store!;
    (s.state.raw['records'] as List).insert(0, <String, dynamic>{
      'id': 'rc_outside',
      'type': 'expense',
      'amount': 4915,
      'currency': 'CNY',
      'accountId': 'pulse',
      'note': '外面显示消费',
      'date': '2026-11-27T19:00',
      'rcAccountId': 'rc',
      'rcPoints': 300,
      'rcStatus': 'pending',
      'rcSubCurrency': 'CNY',
      'tagIds': <String>[],
      'ledger': s.state.ledger,
    });
    s.relinkLegacyRcCreditRecords();
    c.commit();

    // 只登记 100 分（部分入账）
    expect(s.postRcPointsNow('rc_outside', points: 100), isTrue);
    c.commit();

    await tester.pumpWidget(MaterialApp(
      home: AccountDetailPage(controller: c, account: s.account('rc')!),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 已到账的 100 分作为「RC 积分入账」出现在外部流水（不再空白）
    expect(find.text('RC 积分入账'), findsWidgets);
    expect(find.text('+100 分'), findsWidgets);
    expect(find.text('流入：100 分'), findsWidgets);
    // 未到账的 200 分不在外部流水显示
    expect(find.text('RC 预计积分'), findsNothing);
  });

  testWidgets('RC 待到账条目点标题：打开对应的原消费账单详情', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _fixture();
    final s = c.store!;
    (s.state.raw['records'] as List).insert(0, <String, dynamic>{
      'id': 'rc_src_bill',
      'type': 'expense',
      'amount': 6881,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'dining',
      'note': '原消费账单',
      'date': '2026-12-10T12:00',
      'rcAccountId': 'rc',
      'rcPoints': 302,
      'rcStatus': 'pending',
      'rcSubCurrency': 'HKD',
      'tagIds': <String>[],
      'ledger': s.state.ledger,
    });
    c.commit();

    await tester.pumpWidget(MaterialApp(
      home: TrackingPage(controller: c, kind: 'rc'),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 待到账条目显示源消费标题
    expect(find.text('原消费账单'), findsOneWidget);

    // 点标题：应打开原消费账单详情
    await tester.tap(find.text('原消费账单'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(find.byType(RecordDetailPage), findsOneWidget,
        reason: '点 RC 待到账条目标题应跳转到原消费账单详情');
  });
}
