import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/app/app_shell.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t, {double height = 844}) async {
  t.view.physicalSize = Size(390, height);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  testWidgets('账本切换弹层新建账本后不跳转，继续使用当前账本', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: AppShell(controller: c, initialIndex: 0)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final ledgerBefore = c.store!.state.ledger;
    await tester.tap(find.byIcon(Icons.swap_horiz).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('选择账本'), findsOneWidget);
    expect(find.text('新建账本'), findsOneWidget);

    await tester.tap(find.text('新建账本'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 输入名称并保存
    await tester.enterText(find.byType(TextField).last, '测试账本');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    expect(c.store!.state.ledgers.any((l) => l.name == '测试账本'), isTrue);
    // 创建后不切换：当前账本仍是原来的，弹层保持打开
    expect(c.store!.state.ledger, ledgerBefore);
    expect(find.text('选择账本'), findsOneWidget);
  });

  testWidgets('新建账户先选预设分类，表单不再有类型胶囊', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: AccountsPage(controller: c, openForm: true)));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));

    expect(find.text('选择类型'), findsOneWidget);
    // 原版样式：分组标题 + 展开的预设列表，一进来就能看到资金账户的第一项
    expect(find.text('资金账户'), findsOneWidget);
    expect(find.text('现金钱包'), findsOneWidget);

    await tester.tap(find.text('支付宝'));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));

    // 表单顶部：所选账户 + 大类
    expect(find.text('支付宝'), findsWidgets);
    expect(find.text('资金账户'), findsOneWidget);
    // 旧版横排类型胶囊已移除
    expect(find.text('信用卡'), findsNothing);
    // 常用字段仍在
    expect(find.text('账户名称'), findsOneWidget);
    // 支付宝是资金账户模板：余额标签「账户余额」；卡等级已移除
    expect(find.text('账户余额'), findsOneWidget);
    expect(find.text('卡等级（储蓄卡）'), findsNothing);
    expect(find.text('一类卡'), findsNothing);
  });

  testWidgets('七个预设分组都在，且默认展开', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: AccountsPage(controller: c, openForm: true)));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));

    final scrollable = find.byType(Scrollable).last;
    for (final t in ['信用账户', '充值账户', '理财账户', '积分账户', '应收账户', '应付账户']) {
      await tester.scrollUntilVisible(find.text(t), 400,
          scrollable: scrollable);
      expect(find.text(t), findsWidgets, reason: '缺少大类：$t');
    }
    // 展开状态下能看到该组内容
    await tester.scrollUntilVisible(find.text('其他应付'), 300,
        scrollable: scrollable);
    expect(find.text('其他应付'), findsOneWidget);
  });

  testWidgets('点分组标题可折叠，再点展开', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: AccountsPage(controller: c, openForm: true)));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));

    expect(find.text('现金钱包'), findsOneWidget);
    await tester.tap(find.text('资金账户'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.text('现金钱包'), findsNothing);

    await tester.tap(find.text('资金账户'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.text('现金钱包'), findsOneWidget);
  });

  testWidgets('资产页点 + 直接进「选择类型」，不经过账户管理', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: AppShell(controller: c, initialIndex: 1)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const Key('assets-add')));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    expect(find.text('选择类型'), findsOneWidget);
    expect(find.text('账户管理'), findsNothing);
    expect(find.text('资金账户'), findsOneWidget);
  });

  testWidgets('资产页点 + 选类型后可直接保存新增账户', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: AppShell(controller: c, initialIndex: 1)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const Key('assets-add')));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    await tester.tap(find.text('现金钱包'));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));

    expect(find.text('添加账户'), findsOneWidget);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle(const Duration(milliseconds: 600));

    expect(c.store!.state.accounts.any((a) => a.name == '现金钱包'), isTrue);
  });

  testWidgets('资产页点账户行直接进账户详情', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: AppShell(controller: c, initialIndex: 1)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.text('招商银行').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 500));

    expect(find.text('账户详情'), findsOneWidget);
    expect(find.textContaining('账户余额'), findsOneWidget);
    // 不再落到账户管理列表
    expect(find.text('账户管理'), findsNothing);
  });
}
