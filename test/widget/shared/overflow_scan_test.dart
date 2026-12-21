import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/app/app_shell.dart';
import 'package:youshu_app/features/budgets/presentation/pages/budget_page.dart';
import 'package:youshu_app/features/budgets/presentation/pages/budget_setting_page.dart';
import 'package:youshu_app/features/analytics/presentation/pages/chart_manage_page.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/health_page.dart';
import 'package:youshu_app/features/analytics/presentation/pages/net_trend_page.dart';
import 'package:youshu_app/features/categories/presentation/pages/categories_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/currency_page.dart';
import 'package:youshu_app/features/import_export/presentation/pages/data_center_page.dart';
import 'package:youshu_app/features/ledgers/presentation/pages/ledgers_page.dart';
import 'package:youshu_app/features/records/presentation/pages/tags_page.dart';
import 'package:youshu_app/features/records/presentation/pages/template_page.dart';
import 'package:youshu_app/features/automation/presentation/pages/tracking_page.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/sync_page.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/features/automation/presentation/pages/recurring_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/profile_page.dart';
import 'package:youshu_app/features/dashboard/presentation/pages/review_page.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';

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

/// 抓取排队中的所有异常，只保留「布局溢出」类，避免交互产生的导航异常干扰
List<String> _overflows(WidgetTester t) {
  final out = <String>[];
  while (true) {
    final e = t.takeException();
    if (e == null) break;
    final s = e.toString();
    if (s.contains('overflowed by') || s.contains('RenderFlex')) {
      out.add(s.split('\n').first);
    }
  }
  return out;
}

void main() {
  // 1) 四个主 Tab
  for (final entry in {'账单': 0, '资产': 1, '存钱': 2, '图表': 3}.entries) {
    testWidgets('主Tab ${entry.key} 无布局溢出', (tester) async {
      _size(tester);
      await tester.pumpWidget(MaterialApp(
          home: AppShell(controller: _c(), initialIndex: entry.value)));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(_overflows(tester), isEmpty,
          reason: '${entry.key}: ${_overflows(tester)}');
    });
  }

  // 2) 二级页面（push 打开）
  final cases = <String, Widget Function(AppController c)>{
    '预算管理': (c) => BudgetPage(controller: c),
    '预算设置入口': (c) => BudgetSettingPage(controller: c),
    '分类管理': (c) => CategoriesPage(controller: c),
    '货币与汇率': (c) => CurrencyPage(controller: c),
    '数据中心': (c) => DataCenterPage(controller: c),
    '账本管理': (c) => LedgersPage(controller: c),
    '标签管理': (c) => TagsPage(controller: c),
    '记账模板': (c) => TemplatePage(controller: c),
    '报销退款追踪': (c) => TrackingPage(controller: c),
    '跨设备同步': (c) => SyncPage(controller: c),
    '账户管理': (c) => AccountsPage(controller: c),
    '分期周期': (c) => RecurringPage(controller: c),
    '我的': (c) => ProfilePage(controller: c),
    '月度回顾': (c) => ReviewPage(controller: c),
    '数据体检': (c) => HealthPage(controller: c),
    '净值趋势': (c) => NetTrendPage(controller: c),
    '图表管理': (c) => ChartManagePage(controller: c),
    '记账编辑器': (c) => EditorPage(
        controller: c,
        defaultMonth:
            '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}'),
  };
  for (final entry in cases.entries) {
    testWidgets('${entry.key} 无布局溢出', (tester) async {
      _size(tester);
      await tester.pumpWidget(MaterialApp(
          home: Builder(
              builder: (ctx) => Scaffold(
                    body: Center(
                        child: ElevatedButton(
                      child: const Text('GO'),
                      onPressed: () => Navigator.of(ctx).push(
                          MaterialPageRoute(builder: (_) => entry.value(_c()))),
                    )),
                  ))));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('GO'));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(_overflows(tester), isEmpty,
          reason: '${entry.key}: ${_overflows(tester)}');
    });
  }

  // 3) 关键交互展开态
  testWidgets('资产页展开全部分组无溢出', (tester) async {
    _size(tester);
    await tester.pumpWidget(
        MaterialApp(home: AppShell(controller: _c(), initialIndex: 1)));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    // 点击所有可折叠分组标题，展开后检查
    final arrows = find.byIcon(Icons.keyboard_arrow_down);
    for (var i = 0; i < arrows.evaluate().length; i++) {
      try {
        await tester.tap(arrows.at(i), warnIfMissed: false);
      } catch (_) {}
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(_overflows(tester), isEmpty, reason: '资产展开: ${_overflows(tester)}');
  });

  testWidgets('账单页日历视图无溢出', (tester) async {
    _size(tester);
    await tester.pumpWidget(
        MaterialApp(home: AppShell(controller: _c(), initialIndex: 0)));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    final cal = find.text('收支日历');
    if (cal.evaluate().isNotEmpty) {
      await tester.tap(cal.first, warnIfMissed: false);
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
    }
    expect(_overflows(tester), isEmpty, reason: '日历: ${_overflows(tester)}');
  });
}
