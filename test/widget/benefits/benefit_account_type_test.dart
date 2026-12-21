import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/features/assets/presentation/pages/assets_page.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import '../../source_reader.dart';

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
  testWidgets('隐藏权益账户不会出现在资产页', (tester) async {
    _size(tester);
    final c = _c();
    c.store!.addAccount({
      'id': 'hidden-benefit-test',
      'name': '隐藏权益账户验证',
      'type': 'benefit',
      'hidden': true
    });
    await tester.pumpWidget(MaterialApp(home: AssetsPage(controller: c)));
    await tester.pumpAndSettle();
    expect(find.text('隐藏权益账户验证', skipOffstage: false), findsNothing);
  });
  testWidgets('权益账户仅在权益分组出现一次', (tester) async {
    _size(tester);
    final c = _c();
    c.store!.addAccount({
      'id': 'benefit-unique',
      'name': '唯一权益账户测试',
      'type': 'benefit',
      'balance': 0
    });
    c.store!.addBenefit({
      'id': 'hidden-on-assets',
      'name': '不在资产页展开的券包',
      'cardId': 'benefit-unique'
    });
    await tester.pumpWidget(MaterialApp(home: AssetsPage(controller: c)));
    await tester.pumpAndSettle();
    expect(find.text('唯一权益账户测试', skipOffstage: false), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -4000));
    await tester.pumpAndSettle();
    expect(find.text('唯一权益账户测试'), findsOneWidget);
    expect(find.text('权益账户'), findsWidgets);
    expect(find.text('不在资产页展开的券包', skipOffstage: false), findsNothing);
    expect(c.store!.benefit('hidden-on-assets'), isNotNull);
  });

  testWidgets('资产页权益账户显示剩余权益成本，使用后减少', (tester) async {
    _size(tester);
    final c = _c();
    // 构造一个总体权益账户 + 挂两个券包（示例数据无 benefit 账户，需自建）
    c.store!.state.accounts.removeWhere((a) => a.type == 'benefit');
    // addAccount 会自生成 id，取返回值再关联券包
    final account = c.store!
        .addAccount({'name': '我的权益账户', 'type': 'benefit', 'balance': 0});
    final p1 = c.store!.addBenefit({
      'id': 'cost-p1',
      'name': 'A包',
      'ownerAccountId': account.id,
      'cost': 384,
      'total': 36,
      'cut': 20,
      'charge': 31,
    });
    final p2 = c.store!.addBenefit({
      'id': 'bmp2',
      'name': 'B包',
      'ownerAccountId': account.id,
      'cost': 60,
      'total': 6,
      'cut': 15,
      'charge': 25,
    });
    expect(c.store!.benefitRemainingCostOf([p1, p2]), closeTo(444, 0.01));

    await tester.pumpWidget(MaterialApp(home: AssetsPage(controller: c)));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -4000));
    await tester.pumpAndSettle();

    // 只显示一个总体账户，不逐个铺开券包
    expect(find.text('我的权益账户'), findsOneWidget);
    expect(find.text('不在资产页展开的券包'), findsNothing);
    // 账户行标注权益成本与券包数
    expect(find.textContaining('权益成本 · 共 2 个券包'), findsOneWidget);
    // 分组标题合计与账户行都显示 ¥444.00
    expect(find.text('¥444.00'), findsNWidgets(2));

    // 用掉一张后降到 444 − (384/36) ≈ 433.33
    c.store!
        .recordBenefitSelfUse(packageId: p1.id, charge: 31, date: '2026-06-16');
    c.notifyListeners();
    await tester.pumpAndSettle();
    final expected = c.store!.benefitRemainingCostOf([p1, p2]);
    expect(expected, closeTo(444 - 384 / 36, 0.01));
    expect(find.text('¥${expected.toStringAsFixed(2)}'), findsNWidgets(2));
  });

  testWidgets('隐藏金额模式下权益账户成本显示星号', (tester) async {
    _size(tester);
    final c = _c();
    c.store!.addAccount({
      'id': 'benefit-hide',
      'name': '权益账户隐藏',
      'type': 'benefit',
      'balance': 0
    });
    c.store!.addBenefit({
      'id': 'hide-pkg',
      'name': '隐藏成本包',
      'ownerAccountId': 'benefit-hide',
      'cost': 100,
      'total': 10,
      'cut': 20,
      'charge': 30
    });
    c.store!.state.raw['hideAmounts'] = true;
    await tester.pumpWidget(MaterialApp(home: AssetsPage(controller: c)));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -4000));
    await tester.pumpAndSettle();
    expect(find.text('****'), findsWidgets);
    expect(find.text('¥100.00'), findsNothing);
  });

  testWidgets('权益账户详情只展示券包且保留历史流水数据', (tester) async {
    _size(tester);
    final c = _c();
    final store = c.store!;
    final account = store.addAccount({
      'id': 'benefit-history',
      'name': '权益历史测试',
      'type': 'benefit',
      'balance': 0,
      'openingRecord': true
    });
    expect(store.records.where((r) => r.accountId == account.id), isEmpty);
    final ordinary = store.addAccount({
      'id': 'ordinary-opening',
      'name': '资金账户测试',
      'type': 'fund',
      'balance': 0,
      'openingRecord': true
    });
    expect(store.records.where((r) => r.accountId == ordinary.id), isNotEmpty);
    store.addBenefit({
      'id': 'benefit-only-pkg',
      'name': '测试券包',
      'cardId': account.id,
      'total': 2
    });
    final recordsBefore = store.records.length;
    await tester.pumpWidget(
        MaterialApp(home: AccountDetailPage(controller: c, account: account)));
    await tester.pumpAndSettle();
    expect(find.text('测试券包'), findsOneWidget);
    expect(find.text('回本总览'), findsOneWidget);
    expect(find.text('剩余权益成本'), findsOneWidget);
    expect(find.text('累计净赚'), findsOneWidget);
    expect(find.text('已回本'), findsOneWidget);
    expect(find.textContaining('账户余额'), findsNothing);
    expect(find.text('暂无流水'), findsNothing);
    expect(find.text('账户创建'), findsNothing);
    expect(store.records.length, recordsBefore);
  });
  testWidgets('权益账户直接显示本账户券包及券面信息', (tester) async {
    _size(tester);
    final c = _c();
    final store = c.store!;
    final account = store.addAccount(
        {'id': 'benefit-own', 'name': '我的权益', 'type': 'benefit', 'balance': 0});
    store.addBenefit({
      'id': 'own-pkg',
      'name': '充电券（满31减30）',
      'cardId': account.id,
      'total': 6,
      'charge': 31,
      'cut': 30
    });
    store.addBenefit({
      'id': 'other-pkg',
      'name': '其他账户券',
      'cardId': 'other-account',
      'total': 3
    });
    await tester.pumpWidget(
        MaterialApp(home: AccountDetailPage(controller: c, account: account)));
    await tester.pumpAndSettle();
    expect(find.text('充电券（满31减30）'), findsOneWidget);
    expect(find.textContaining('总计 6 张'), findsOneWidget);
    expect(find.textContaining('满 31.00 减 30.00'), findsOneWidget);
    expect(find.text('其他账户券'), findsNothing);
    expect(find.text('管理权益 / 添加券包'), findsNothing);
  });

  testWidgets('选择类型页有「权益账户」分组及三个权益类型', (tester) async {
    _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AccountTypePicker(controller: c)),
    ));
    await tester.pumpAndSettle();

    for (var i = 0; i < 12 && find.text('权益账户').evaluate().isEmpty; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
    }

    expect(find.text('权益账户'), findsOneWidget, reason: '类型选择页应出现权益账户分组');
    expect(find.text('充电权益'), findsOneWidget);
    expect(find.text('加油权益'), findsOneWidget);
    expect(find.text('其他权益'), findsOneWidget);
  });

  test('权益账户走普通账户表单，不再跳券包页', () {
    final src = readDartWithParts(
        'lib/features/accounts/presentation/pages/accounts_page.dart');
    expect(src.contains("'_gotoBenefit'"), isFalse, reason: '不应再有跳券包的特殊标记');
    // 表单里卡号只在 fund 储蓄卡 / credit 信用卡显示，benefit 天然没有
    expect(src.contains("final isDebitCard = isFund &&"), isTrue);
    expect(src.contains("_field('信用卡卡号', cardNo"), isTrue);
  });

  testWidgets('权益账户普通表单只有名称/余额等字段，无卡号与额度', (tester) async {
    _size(tester);
    final c = _c();
    // preset 为 benefit：直接进表单页
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AccountFormSheet(
          controller: c,
          preset: {
            'type': 'benefit',
            'name': '充电权益',
            'icon': 'lbadge:⚡:#F0DBFA'
          },
          fullPage: true,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('账户名称'), findsWidgets);
    expect(find.text('账户余额'), findsOneWidget);
    expect(find.text('备注'), findsWidgets);
    // 银行卡专属字段不应出现
    expect(find.text('储蓄卡卡号'), findsNothing);
    expect(find.text('信用卡卡号'), findsNothing);
    expect(find.text('总信用额度'), findsNothing);
    expect(find.text('账单日'), findsNothing);
  });

  test('资产页代码把 benefit 账户纳入权益账户分组', () {
    final src = File('lib/features/assets/presentation/pages/assets_page.dart')
        .readAsStringSync();
    // 分组归类：benefit → benefit 分组
    expect(src.contains("case 'benefit':\n        return 'benefit';"), isTrue);
    // 分组渲染：筛选 benefit 类型账户并用 _accRow 渲染（与其他账户一致，可编辑/定位）
    expect(src.contains("where((a) => a.type == 'benefit')"), isTrue);
    expect(src.contains('for (final a in manual)'), isTrue);
    expect(src.contains('_accRow(store, a,'), isTrue);
    // 类型标签
    expect(src.contains("case 'benefit':\n        return '权益账户';"), isTrue);
  });

  test('权益账户有独立金橙渐变', () {
    expect(kBenefitGradient.length, 2);
    expect(kBenefitGradient.first, isA<Color>());
  });
}
