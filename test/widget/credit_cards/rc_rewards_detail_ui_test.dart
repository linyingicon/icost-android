import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/features/records/presentation/pages/record_detail_page.dart';

AppController _fixture() {
  final d = jsonDecode(File('test/fixtures/state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  testWidgets('积分奖励只留在Reward+：账单详情移除，Rewards 显示汇总与逐笔明细', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _fixture();
    final s = c.store!;
    // 一笔待到账 100 分（11 月）+ 一笔已到账 200 分（12 月，含档位与到账明细）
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
      'rcBasePoints': 100,
      'rcRate': 0.4,
      'tagIds': <String>[],
      'ledger': s.state.ledger,
    });
    (s.state.raw['records'] as List).insert(0, <String, dynamic>{
      'id': 'rc_ui_posted',
      'type': 'expense',
      'amount': 8000,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'pulse',
      'note': '已到账消费',
      'date': '2026-11-28T19:00',
      'rcAccountId': 'rc',
      'rcPoints': 200,
      'rcStatus': 'posted',
      'rcSubCurrency': 'CNY',
      'rcBasePoints': 200,
      'rcRate': 0.4,
      'rcPostLogs': [
        {'at': '2026-12-01T10:00', 'points': 200},
      ],
      'tagIds': <String>[],
      'ledger': s.state.ledger,
    });
    s.relinkLegacyRcCreditRecords();
    c.commit();

    // 1) 账单详情不再有「积分奖励」整行
    await tester.pumpWidget(MaterialApp(
      home: RecordDetailPage(controller: c, recordId: 'rc_ui_pending'),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('积分奖励'), findsNothing);

    // 2) Reward+ 详情：顶部汇总
    await tester.pumpWidget(MaterialApp(
      home: AccountDetailPage(controller: c, account: s.account('rc')!),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('积分总览'), findsOneWidget);
    expect(find.text('已到账'), findsWidgets);
    expect(find.text('预计到账'), findsOneWidget);
    // 已到账 200 分，预计到账 100 分（汇总口径，与源消费单一致）
    expect(find.text('200 分'), findsWidgets);
    expect(find.text('100 分'), findsWidgets);

    // 3) 逐笔明细：12 月已到账那笔只显示到账状态与流水，
    // 不再显示「预计 +X 分」的档位拆分（预计入账不在积分详情里）
    expect(find.textContaining('预计 +'), findsNothing);
    // 流水下方展开的到账明细块已隐藏，改从账单详情查看 / 修改
    expect(find.text('到账明细'), findsNothing);
    expect(find.text('修改积分'), findsNothing);
    expect(find.text('已到账'), findsWidgets);

    // 4) 待到账积分不再出现在 Reward+ 流水列表（改从「预计到账」格子进入查看）
    expect(find.text('RC 预计积分'), findsNothing);
    // 已到账的积分入账流水仍保留
    expect(find.text('RC 积分入账'), findsWidgets);
  });

  testWidgets('点击「预计到账」格子进入 RC 待到账明细页', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _fixture();
    final s = c.store!;
    (s.state.raw['records'] as List).insert(0, <String, dynamic>{
      'id': 'rc_tap_pending',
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
      'rcBasePoints': 100,
      'rcRate': 0.4,
      'tagIds': <String>[],
      'ledger': s.state.ledger,
    });
    s.relinkLegacyRcCreditRecords();
    c.commit();

    await tester.pumpWidget(MaterialApp(
      home: AccountDetailPage(controller: c, account: s.account('rc')!),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 点「预计到账」标签所在格子（gesture 区域）
    final cell = find.ancestor(
      of: find.text('预计到账'),
      matching: find.byType(GestureDetector),
    );
    expect(cell, findsWidgets);
    await tester.tap(cell.first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 跳转到 RC 待到账页：标题与「待入账积分」汇总可见
    expect(find.text('RC 待到账'), findsOneWidget);
    expect(find.text('待入账积分'), findsOneWidget);
  });

  testWidgets('部分到账时：账户页预计到账、待入账汇总、逐条明细三处口径一致', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _fixture();
    final s = c.store!;
    // 一笔待入账 100 分，已登记到账 40 分，剩余 60 分
    (s.state.raw['records'] as List).insert(0, <String, dynamic>{
      'id': 'rc_partial_ui',
      'type': 'expense',
      'amount': 4915,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'pulse',
      'note': '部分到账消费',
      'date': '2026-11-27T19:00',
      'rcAccountId': 'rc',
      'rcPoints': 100,
      'rcStatus': 'pending',
      'rcSubCurrency': 'CNY',
      'rcArrivedPoints': 40,
      'rcPostLogs': [
        {'at': '2026-11-30T10:00', 'points': 40},
      ],
      'tagIds': <String>[],
      'ledger': s.state.ledger,
    });
    s.relinkLegacyRcCreditRecords();
    c.commit();

    await tester.pumpWidget(MaterialApp(
      home: AccountDetailPage(controller: c, account: s.account('rc')!),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 账户页「预计到账」格子 = 剩余 60 分（不是全额 100）
    expect(find.text('60 分'), findsWidgets);

    // 点进「预计到账」格子
    final cell = find.ancestor(
      of: find.text('预计到账'),
      matching: find.byType(GestureDetector),
    );
    await tester.tap(cell.first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('RC 待到账'), findsOneWidget);
    // 顶部「待入账积分」汇总与逐条明细都只算剩余 60 分（明细页用两位小数），
    // 不能把已到账的 40 分重复计入（修复前顶部会显示 100.00 分）。
    expect(find.text('60.00 分'), findsNWidgets(2));
    expect(find.text('100.00 分'), findsNothing);
  });

  testWidgets('RC 积分入账账单详情：一列显示总积分/已获得积分，并可跳原消费', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _fixture();
    final s = c.store!;
    (s.state.raw['records'] as List).insert(0, <String, dynamic>{
      'id': 'rc_detail_src',
      'type': 'expense',
      'amount': 5000,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'pulse',
      'note': '源消费订单',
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
    expect(s.postRcPointsNow('rc_detail_src', points: 100), isTrue);
    c.commit();

    // 找到挂到源单的展示账单 id
    final credit = s.state.records.firstWhere((x) =>
        x.raw['rcCreditOf'] == 'rc_detail_src' &&
        x.raw['rcCreditRecord'] == true);

    await tester.pumpWidget(MaterialApp(
      home: RecordDetailPage(controller: c, recordId: credit.id),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 一列显示：总积分 300、已获得积分 100
    expect(find.text('积分概览'), findsOneWidget);
    expect(find.text('总积分'), findsOneWidget);
    expect(find.text('已获得积分'), findsOneWidget);
    expect(find.text('300 分'), findsWidgets);
    expect(find.text('100 分'), findsWidgets);
    // 关联消费可跳转：点击后进原消费账单详情，显示原消费备注
    expect(find.text('关联消费'), findsOneWidget);
    await tester.tap(find.text('关联消费'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('源消费订单'), findsWidgets);
  });
}
