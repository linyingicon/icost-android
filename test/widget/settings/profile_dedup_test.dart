import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/finance_center_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/profile_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t, [Size s = const Size(390, 844)]) async {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  testWidgets('我的页：资产管理只有一个入口，不再有重复的资产管理设置行', (tester) async {
    // 使用模式分组置顶后列表更长，放大视口确保行都被构建
    await _size(tester, const Size(390, 2600));
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ProfilePage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    // 「资产管理」这一行仍然存在（账户管理入口），且副标题已包含显示偏好
    expect(find.text('资产管理'), findsOneWidget);
    expect(find.textContaining('显示偏好'), findsOneWidget);
    // 原来重复的「资产管理设置」独立行已移除
    expect(find.text('资产管理设置'), findsNothing);
  });

  testWidgets('我的页：财务工具并入资产与存钱分组并可进入工作台', (tester) async {
    await _size(tester, const Size(390, 2600));
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ProfilePage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('财务工具'), findsOneWidget);
    await tester.tap(find.text('财务工具'));
    await tester.pumpAndSettle();

    expect(find.byType(FinanceCenterPage), findsOneWidget);
    expect(find.text('财务速览'), findsOneWidget);
  });

  testWidgets('账户管理页：偏好四项已整页并入（无二级入口）', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: AccountsPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    // 偏好内容直接平铺在账户页
    expect(find.text('显示与记账偏好'), findsOneWidget);
    expect(find.text('资产'), findsOneWidget);
    expect(find.text('记账时可选隐藏账户'), findsOneWidget);
    expect(find.text('优先支出账户'), findsOneWidget);
    expect(find.text('优先收入账户'), findsOneWidget);
  });

  testWidgets('我的页：所有列表行都带前置图标（无图标行已补齐）', (tester) async {
    await _size(tester, const Size(390, 2600));
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ProfilePage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    const labels = [
      '账本管理',
      '分类管理',
      '图表管理',
      '预算管理',
      '记账模板',
      '分期管理',
      '周期管理',
      '标签管理',
      '资产管理',
      '货币与汇率',
      '存钱设置',
      '财务工具',
      '备份与同步',
      '密码保护',
      '数据与系统',
      '外观',
      '记账提醒',
      '关于有数',
    ];
    for (final label in labels) {
      final row =
          find.ancestor(of: find.text(label), matching: find.byType(Row)).first;
      // 每行应有 2 个图标：前置分类图标 + 右侧 chevron 箭头
      expect(find.descendant(of: row, matching: find.byType(Icon)),
          findsNWidgets(2),
          reason: '$label 这一行应带前置图标');
    }
  });

  testWidgets('账户管理页：不再显示重复的账户分类统计列表', (tester) async {
    await _size(tester);
    final c = _c();
    expect(c.store!.state.accounts.isNotEmpty, isTrue, reason: '示例数据应有账户');
    await tester.pumpWidget(MaterialApp(home: AccountsPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    // 底部资产页已有的账户分类列表（资产账户·N / 信用卡账户·N / 应收·N ...）已移除
    expect(find.textContaining('资产账户 ·'), findsNothing);
    expect(find.textContaining('信用卡账户 ·'), findsNothing);
    expect(find.textContaining('应收账户 ·'), findsNothing);
    expect(find.textContaining('应付账户 ·'), findsNothing);
    expect(find.textContaining('积分账户 ·'), findsNothing);
    // 偏好区仍在
    expect(find.text('显示与记账偏好'), findsOneWidget);
  });
}
