import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/budgets/presentation/pages/budget_page.dart';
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

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<String?> _openAndTap(WidgetTester t, Widget page, String label) async {
  // 用一个带按钮的 home，点击后 push 目标页（真实入口路径）
  await t.pumpWidget(MaterialApp(
      home: Builder(
          builder: (ctx) => Scaffold(
                body: Center(
                    child: ElevatedButton(
                  child: Text('GO'),
                  onPressed: () => Navigator.of(ctx)
                      .push(MaterialPageRoute(builder: (_) => page)),
                )),
              ))));
  await t.pump(const Duration(milliseconds: 100));
  await t.tap(find.text('GO'));
  await t.pumpAndSettle(const Duration(milliseconds: 400));
  final e1 = t.takeException();
  if (e1 != null) return '$label 打开: ${e1.toString().split("\n").first}';
  // 点击页面内第一个可交互行，验证交互反馈无异常
  final inks = find.byType(InkWell);
  if (inks.evaluate().isNotEmpty) {
    try {
      await t.tap(inks.first);
      await t.pumpAndSettle(const Duration(milliseconds: 300));
      final e2 = t.takeException();
      if (e2 != null) return '$label 点击行: ${e2.toString().split("\n").first}';
    } catch (e) {
      return '$label 点击行抛异常: ${e.toString().split("\n").first}';
    }
  }
  return null;
}

void main() {
  final cases = <String, Widget Function(AppController c)>{
    '预算管理': (c) => BudgetPage(controller: c),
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
  };
  for (final entry in cases.entries) {
    testWidgets('push 打开+点击: ${entry.key}', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.reset());
      final err = await _openAndTap(tester, entry.value(_c()), entry.key);
      expect(err, isNull, reason: err ?? '');
    });
  }
}
