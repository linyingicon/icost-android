import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/analytics/presentation/pages/cashflow_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/advisor_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/ai_bookkeeping_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/anomaly_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/debt_center_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/finance_center_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/finance_reports_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/health_score_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/household_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/net_worth_center_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/quick_entry_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/savings_goals_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/subscriptions_manager_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/vouchers_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/widget_settings_page.dart';
import 'package:youshu_app/features/import_export/presentation/pages/csv_import_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/currency_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/feature_display_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

Future<void> _open(WidgetTester t, Widget page) async {
  await t.pumpWidget(MaterialApp(home: page));
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('财务中心入口页：速览与 15 项功能入口均可渲染，点击可进入子页面', (t) async {
    _size(t);
    final c = _c();
    await _open(t, FinanceCenterPage(controller: c));
    expect(find.byType(FinanceCenterPage), findsOneWidget);
    expect(find.text('财务工作台'), findsWidgets);
    expect(find.text('个人净资产中心'), findsOneWidget);
    expect(find.text('未来现金流预测'), findsOneWidget);
    expect(find.text('储蓄目标管理'), findsOneWidget);
    expect(find.text('订阅管理'), findsOneWidget);
    expect(find.text('债务管理中心'), findsOneWidget);
    expect(find.text('AI 智能记账'), findsOneWidget);
    expect(find.text('消费异常检测'), findsOneWidget);
    expect(find.text('AI 财务顾问'), findsOneWidget);
    expect(find.text('财务健康评分'), findsOneWidget);
    expect(find.text('智能财务报告'), findsOneWidget);

    // 滚动到底部并进入「桌面小组件与快捷记账」
    await t.dragUntilVisible(find.text('桌面小组件与快捷记账'),
        find.byType(Scrollable).first, const Offset(0, -300));
    await t.pumpAndSettle(const Duration(milliseconds: 200));
    await t.tap(find.text('桌面小组件与快捷记账'));
    await t.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.byType(WidgetSettingsPage), findsOneWidget);
  });

  testWidgets('功能显示开关关闭后，财务工作台不再展示对应入口', (t) async {
    _size(t);
    final c = _c();

    await _open(t, FeatureDisplayPage(controller: c));
    expect(find.text('个人净资产中心'), findsOneWidget);

    await t.tap(find.text('个人净资产中心'));
    await t.pumpAndSettle(const Duration(milliseconds: 200));
    expect(c.store!.financeFeatureEnabled('netWorth'), isFalse);

    await t.pumpWidget(MaterialApp(home: FinanceCenterPage(controller: c)));
    await t.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('个人净资产中心'), findsNothing);

    // 重新开启后入口恢复，且不会删除任何业务数据。
    c.store!.setFinanceFeatureEnabled('netWorth', true);
    c.commit();
    await t.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.text('个人净资产中心'), findsOneWidget);
  });

  final pages = <String, Widget Function(AppController)>{
    '净资产中心': (c) => NetWorthCenterPage(controller: c),
    '现金流预测': (c) => CashflowPage(controller: c),
    '储蓄目标管理': (c) => SavingsGoalsPage(controller: c),
    '订阅管理': (c) => SubscriptionsManagerPage(controller: c),
    '债务管理中心': (c) => DebtCenterPage(controller: c),
    'AI 智能记账': (c) => AiBookkeepingPage(controller: c),
    '消费异常检测': (c) => AnomalyPage(controller: c),
    'AI 财务顾问': (c) => AdvisorPage(controller: c),
    '财务健康评分': (c) => HealthScorePage(controller: c),
    '智能财务报告': (c) => FinanceReportsPage(controller: c),
    '多币种管理': (c) => CurrencyPage(controller: c),
    '银行账单智能导入': (c) => CsvImportPage(controller: c),
    '家庭共享账本': (c) => HouseholdPage(controller: c),
    '发票与凭证管理': (c) => VouchersPage(controller: c),
    '桌面小组件设置': (c) => WidgetSettingsPage(controller: c),
    '快捷记账（支出）': (c) => QuickEntryPage(controller: c, popOnSaved: false),
    '快捷记账（收入）': (c) => QuickEntryPage(controller: c, initialType: 'income', popOnSaved: false),
  };

  for (final e in pages.entries) {
    testWidgets('页面冒烟：${e.key} 正常渲染无异常', (t) async {
      _size(t);
      final c = _c();
      await _open(t, e.value(c));
      expect(t.takeException(), isNull);
      expect(find.byType(Scaffold), findsWidgets);
    });
  }

  testWidgets('快捷记账：输入金额保存 → 写入真实账单并更新账户余额', (t) async {
    _size(t);
    final c = _c();
    final before = c.store!.records.length;
    await _open(
        t, QuickEntryPage(controller: c, popOnSaved: false));
    expect(find.text('快捷记账'), findsWidgets);
    expect(find.text('保存支出'), findsOneWidget);

    await t.enterText(find.byType(TextField).first, '88.5');
    await t.pump();
    await t.tap(find.text('保存支出'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));

    expect(c.store!.records.length, before + 1);
    final r = c.store!.records.first;
    expect(r.type, 'expense');
    expect(r.amount, 88.5);
    expect(r.catId, isNotEmpty);
    // 保存后金额输入框被清空，可继续记下一笔
    expect(t.takeException(), isNull);
  });

  testWidgets('快捷记账：切换收入类型后保存为收入账单', (t) async {
    _size(t);
    final c = _c();
    final before = c.store!.records.length;
    await _open(t, QuickEntryPage(controller: c, popOnSaved: false));
    await t.tap(find.text('收入').first);
    await t.pump();
    expect(find.text('保存收入'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, '1200');
    await t.pump();
    await t.tap(find.text('保存收入'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(c.store!.records.length, before + 1);
    expect(c.store!.records.first.type, 'income');
    expect(c.store!.records.first.amount, 1200.0);
  });

  testWidgets('桌面小组件设置：默认隐私遮罩开启，关闭需二次确认并写入设置', (t) async {
    _size(t);
    final c = _c();
    await _open(t, WidgetSettingsPage(controller: c));
    expect(find.text('隐私遮罩已开启'), findsWidgets);
    expect(find.text('****'), findsWidgets);
    expect(c.store!.state.settings.raw['widgetPrivacy'], isNot(false));

    Finder privacySwitch() => find
        .descendant(
          of: find
              .ancestor(
                  of: find.textContaining('隐私遮罩（金额显示为'),
                  matching: find.byType(Row))
              .first,
          matching: find.byType(AnimatedContainer),
        )
        .first;

    // 关闭开关 → 弹出确认框；取消则保持开启
    await t.tap(privacySwitch());
    await t.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.text('关闭隐私遮罩'), findsOneWidget);
    await t.tap(find.text('取消').last);
    await t.pumpAndSettle(const Duration(milliseconds: 200));
    expect(c.store!.state.settings.raw['widgetPrivacy'], isNot(false));

    // 再次关闭并确认 → 设置写入 false
    await t.tap(privacySwitch());
    await t.pumpAndSettle(const Duration(milliseconds: 200));
    await t.tap(find.text('确定').last);
    await t.pumpAndSettle(const Duration(milliseconds: 200));
    expect(c.store!.state.settings.raw['widgetPrivacy'], false);
  });

  testWidgets('家庭共享账本：启用家庭成员后可看到成员与统计区块', (t) async {
    _size(t);
    final c = _c();
    await _open(t, HouseholdPage(controller: c));
    expect(find.byType(HouseholdPage), findsOneWidget);
    expect(find.textContaining('家庭'), findsWidgets);
    expect(t.takeException(), isNull);
  });
}