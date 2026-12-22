import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/app/app_shell.dart';
import 'package:youshu_app/features/assets/presentation/pages/assets_page.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';
import 'package:youshu_app/features/analytics/presentation/pages/charts_page.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/features/settings/presentation/pages/profile_page.dart';
import 'package:youshu_app/features/automation/presentation/pages/recurring_page.dart';
import 'package:youshu_app/features/assets/presentation/pages/savings_page.dart';
import 'package:youshu_app/features/finance_center/presentation/finance_feature_registry.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/finance_center_page.dart';
import 'package:youshu_app/features/records/presentation/pages/tags_page.dart';
import 'package:youshu_app/features/records/presentation/pages/template_page.dart';
import 'package:youshu_app/features/automation/presentation/pages/tracking_page.dart';

AppController _controller() {
  final data = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(data));
  return c;
}

/// 用真机尺寸渲染；页面直接作为 home（不额外嵌套，避免二次压缩宽度）。
/// 只有返回 Container 而非 Scaffold 的页面才补一层 Scaffold 提供 Material 祖先。
Future<void> _render(WidgetTester tester, Widget page,
    {bool wrapScaffold = false}) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(
    home: wrapScaffold ? Scaffold(body: page) : page,
  ));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('存钱页能正常渲染（不抛异常）', (tester) async {
    await _render(tester, SavingsPage(controller: _controller()));
    expect(find.text('存钱'), findsOneWidget, reason: '存钱标题应可见');
  });

  testWidgets('存钱首页直接展示融合财务概览与高频工具', (tester) async {
    await _render(tester, SavingsPage(controller: _controller()));

    expect(find.text('财务概览'), findsOneWidget);
    // 顶部概览标签和下方工具宫格各有一个「净资产」。
    expect(find.text('净资产'), findsNWidgets(2));
    expect(find.text('现金流'), findsOneWidget);
    expect(find.text('订阅'), findsOneWidget);
    expect(find.text('债务'), findsOneWidget);
    expect(find.text('全部'), findsOneWidget);

    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    expect(find.byType(FinanceCenterPage), findsOneWidget);
  });

  testWidgets('财务功能全部关闭时，存钱首页不显示融合区', (tester) async {
    final c = _controller();
    for (final feature in kFinanceFeatures) {
      c.store!.setFinanceFeatureEnabled(feature.id, false);
    }
    c.commit();

    await _render(tester, SavingsPage(controller: c));

    expect(find.text('财务概览'), findsNothing);
    expect(find.text('全部工具'), findsNothing);
  });

  testWidgets('存钱页已归档计划弹层：空状态完整可见', (tester) async {
    await _render(tester, SavingsPage(controller: _controller()));
    await tester.tap(find.textContaining('已归档计划'));
    await tester.pumpAndSettle();
    expect(find.text('还没有归档的计划'), findsOneWidget, reason: '空归档应显示完整空状态');
    expect(find.text('已归档计划'), findsWidgets);
    // 面板高度合理，空状态文案在屏幕内可见（不被底栏遮挡）
    final rect = tester.getRect(find.text('还没有归档的计划'));
    expect(rect.top, greaterThan(0));
    expect(rect.bottom, lessThan(844));
  });

  testWidgets('存钱页待办清单分段能渲染并可新建', (tester) async {
    await _render(tester, SavingsPage(controller: _controller()));
    // 切到「待办清单」分段
    await tester.tap(find.text('待办清单'));
    await tester.pumpAndSettle();
    expect(find.text('新建'), findsOneWidget, reason: '新建按钮应可见');
    // 进度 Hero 与空状态引导 CTA
    expect(find.text('待办进度'), findsOneWidget, reason: '进度 Hero 应显示');
    expect(find.text('完成率'), findsOneWidget, reason: '环形完成率应显示');
    expect(find.text('新建第一个待办'), findsOneWidget, reason: '空状态应给出明确的引导按钮');
    // 弹窗能打开
    await tester.tap(find.text('新建'));
    await tester.pumpAndSettle();
    expect(find.text('新建待办'), findsOneWidget, reason: '新建待办弹窗应打开');
  });

  testWidgets('待办清单有数据时进度 Hero 正常渲染、元素不溢出', (tester) async {
    final c = _controller();
    final st = IcostState.fromJson(
        jsonDecode(File('assets/sample_state.json').readAsStringSync())
            as Map<String, dynamic>);
    st.raw['todos'] = <dynamic>[
      {
        'id': 't1',
        'title': '还信用卡',
        'due': '2026-12-04',
        'amount': 3800,
        'done': false,
        'remind': true,
        'createdAt': '2026-12-01',
        'note': ''
      },
      {
        'id': 't2',
        'title': '交房租',
        'due': '2026-12-06',
        'amount': 2000,
        'done': false,
        'remind': true,
        'createdAt': '2026-12-01',
        'note': ''
      },
      {
        'id': 't3',
        'title': '存应急金',
        'due': '',
        'amount': 0,
        'done': true,
        'remind': false,
        'createdAt': '2026-11-30',
        'note': ''
      },
    ];
    c.replaceState(st);
    await _render(tester, SavingsPage(controller: c));
    await tester.tap(find.text('待办清单'));
    await tester.pumpAndSettle();

    // 完成率 = 1/3 ≈ 33%
    expect(find.text('33%'), findsOneWidget, reason: '环形完成率应反映真实数据');
    expect(find.text('还信用卡'), findsOneWidget);
    expect(find.text('1 / 3'), findsOneWidget, reason: '已完成/全部统计应显示');
    // Hero 不溢出屏幕
    final hero = tester.getRect(find.text('待办进度'));
    expect(hero.top, greaterThan(0));
    expect(hero.right, lessThan(390));
  });

  testWidgets('账单页能正常渲染', (tester) async {
    await _render(tester, BillsPage(controller: _controller()));
  });

  testWidgets('资产页能正常渲染', (tester) async {
    await _render(tester, AssetsPage(controller: _controller()));
  });

  testWidgets('图表页能正常渲染', (tester) async {
    await _render(tester, ChartsPage(controller: _controller()));
  });

  testWidgets('我的页能正常渲染', (tester) async {
    await _render(tester, ProfilePage(controller: _controller()),
        wrapScaffold: true);
  });

  testWidgets('记账编辑器能正常渲染', (tester) async {
    await _render(tester,
        EditorPage(controller: _controller(), defaultMonth: nowMonth()));
  });

  testWidgets('追踪汇总页能正常渲染', (tester) async {
    await _render(tester, TrackingPage(controller: _controller()));
  });

  testWidgets('分期周期页能正常渲染', (tester) async {
    await _render(tester, RecurringPage(controller: _controller()));
  });

  testWidgets('标签 / 模板页能正常渲染', (tester) async {
    final c = _controller();
    await _render(tester, TagsPage(controller: c));
    await _render(tester, TemplatePage(controller: c));
  });

  testWidgets('存钱页愿望清单分段能渲染并可新建', (tester) async {
    await _render(tester, SavingsPage(controller: _controller()));
    // 切到「愿望清单」分段
    await tester.tap(find.text('愿望清单'));
    await tester.pumpAndSettle();
    expect(find.text('愿望总目标'), findsOneWidget, reason: '愿望清单应内嵌在存钱页');
    expect(find.text('可用余额'), findsOneWidget, reason: '应显示资产侧可用余额');
    expect(find.text('新建'), findsOneWidget, reason: '新建按钮应可见');
    // 弹窗能打开
    await tester.tap(find.text('新建'));
    await tester.pumpAndSettle();
    expect(find.text('新建愿望'), findsOneWidget, reason: '新建愿望弹窗应打开');
  });

  testWidgets('AppShell 四个 Tab 都能正常渲染', (tester) async {
    final c = _controller();
    for (var i = 0; i < 4; i++) {
      await tester.pumpWidget(
          MaterialApp(home: AppShell(controller: c, initialIndex: i)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  });
}
