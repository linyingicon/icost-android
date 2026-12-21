import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/features/assets/presentation/pages/assets_page.dart';
import 'package:youshu_app/features/benefits/presentation/pages/benefit_pages.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(390, 900);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('充电转卖页渲染：标题/金额/券包/键盘', (tester) async {
    _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: BenefitSellPage(controller: c)));
    await tester.pumpAndSettle();
    expect(find.text('充电转卖'), findsOneWidget);
    expect(find.text('充电原价（电先充）'), findsOneWidget);
    expect(find.text('券包（可不选）'), findsOneWidget);
    expect(find.text('完成'), findsOneWidget);
  });

  testWidgets('权益列表页渲染：回本总览与券包', (tester) async {
    _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: BenefitListPage(controller: c)));
    await tester.pumpAndSettle();
    expect(find.text('权益使用'), findsOneWidget);
    expect(find.text('回本总览'), findsOneWidget);
    // 示例数据里有两个券包
    expect(find.textContaining('充电券'), findsWidgets);
  });

  testWidgets('资产页有权益账户分组，但外层不再露管理入口', (tester) async {
    _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: AssetsPage(controller: c)));
    await tester.pumpAndSettle();
    // 资产页 children 走 Sliver 懒加载，权益账户在列表末尾，需滚动到底部
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -4000));
    await tester.pumpAndSettle();
    expect(find.text('权益账户'), findsOneWidget);
    // 「管理权益 / 添加券包」已移进券包详情，资产页分组内不再出现
    expect(find.text('管理权益 / 添加券包'), findsNothing);
  });

  testWidgets('没有券包时资产页不显示权益账户分组', (tester) async {
    _size(tester);
    final c = _c();
    // 清空券包与 benefit 账户，模拟未使用权益的用户
    c.store!.state.benefits.clear();
    c.store!.state.accounts.removeWhere((a) => a.type == 'benefit');
    await tester.pumpWidget(MaterialApp(home: AssetsPage(controller: c)));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -4000));
    await tester.pumpAndSettle();
    expect(find.text('权益账户'), findsNothing);
  });

  testWidgets('券包详情隐藏底部操作，编辑页提供删除确认', (tester) async {
    _size(tester);
    final c = _c();
    final pkgId = c.store!.benefitPackages.first.id;
    await tester.pumpWidget(
        MaterialApp(home: BenefitDetailPage(controller: c, pkgId: pkgId)));
    await tester.pumpAndSettle();
    expect(find.text('管理权益 / 添加券包', skipOffstage: false), findsNothing);
    expect(find.text('记一笔充电转卖', skipOffstage: false), findsNothing);
    expect(find.text('删除券包', skipOffstage: false), findsNothing);
    await tester.tap(find.byWidgetPredicate(
        (w) => w is Icon && w.icon == Icons.edit_outlined && w.size == 22));
    await tester.pumpAndSettle();
    await tester.drag(
        find.descendant(
            of: find.byType(BenefitFormPage), matching: find.byType(ListView)),
        const Offset(0, -1000));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('删除券包'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除券包'));
    await tester.pumpAndSettle();
    expect(find.textContaining('该券包没有关联账单'), findsOneWidget);
    expect(c.store!.benefit(pkgId), isNotNull);
  });

  testWidgets('权益账户详情：券包行可单独点进对应券包详情看消费', (tester) async {
    _size(tester);
    final c = _c();
    final acc =
        Account.fromJson({'id': 'ba1', 'name': '充电权益', 'type': 'benefit'});
    c.store!.state.accounts.add(acc);
    await tester.pumpWidget(
        MaterialApp(home: AccountDetailPage(controller: c, account: acc)));
    await tester.pumpAndSettle();
    expect(find.text('我的券包'), findsOneWidget);
    // 券包名在详情里以 shortName 显示（充电券 / 加油券）
    expect(find.textContaining('充电券'), findsOneWidget);
    expect(find.textContaining('加油券'), findsOneWidget);
    // 点其中一行券包，应进入该券包的详情页（有「回本分析」账单收益区块）
    await tester.tap(find.textContaining('充电券'));
    await tester.pumpAndSettle();
    expect(find.byType(BenefitDetailPage), findsOneWidget);
    expect(find.text('回本分析'), findsOneWidget);
    expect(find.textContaining('以下数字均来自本券包关联账单'), findsOneWidget);
  });

  testWidgets('券包详情顶部不再有转卖图标（入口已并入记一笔的权益用券）', (tester) async {
    _size(tester);
    final c = _c();
    final pkgId = c.store!.benefitPackages.first.id;
    await tester.pumpWidget(
        MaterialApp(home: BenefitDetailPage(controller: c, pkgId: pkgId)));
    await tester.pumpAndSettle();

    final sellAction = find.byWidgetPredicate((w) =>
        w is Icon && w.icon == Icons.receipt_long_outlined && w.size == 22);
    expect(sellAction, findsNothing);
    // 编辑入口仍在
    expect(
        find.byWidgetPredicate(
            (w) => w is Icon && w.icon == Icons.edit_outlined && w.size == 22),
        findsOneWidget);
  });

  testWidgets('权益账户详情右上角+添加的是券包表单，不是记账页', (tester) async {
    _size(tester);
    final c = _c();
    final acc =
        Account.fromJson({'id': 'ba2', 'name': '加油权益', 'type': 'benefit'});
    c.store!.state.accounts.add(acc);
    await tester.pumpWidget(
        MaterialApp(home: AccountDetailPage(controller: c, account: acc)));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    expect(find.byType(BenefitFormPage), findsOneWidget);
    expect(find.byType(EditorPage), findsNothing);
  });

  testWidgets('记账页支出分类网格含权益用券入口，点开可选自用或转卖', (tester) async {
    _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: EditorPage(controller: c, defaultMonth: '2026-06')));
    await tester.pumpAndSettle();
    expect(find.text('权益用券'), findsOneWidget);
    expect(find.text('充电转卖'), findsNothing);

    await tester.ensureVisible(find.text('权益用券'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('权益用券'));
    await tester.pumpAndSettle();
    expect(find.text('券自用'), findsOneWidget);
    expect(find.text('充电转卖'), findsOneWidget);
  });
}
