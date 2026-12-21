import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/app/app_shell.dart';
import 'package:youshu_app/features/assets/presentation/pages/assets_page.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';
import 'package:youshu_app/features/analytics/presentation/pages/charts_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/features/settings/presentation/pages/profile_page.dart';
import 'package:youshu_app/features/assets/presentation/pages/savings_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t, Size s) async {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  fixedMonth = '2026-11'; // 示例数据固定在 2026-11
  testWidgets('五个 Tab 的标题在同一高度', (tester) async {
    await _size(tester, const Size(390, 844));
    final c = _c();
    final cases = <(Widget, String)>[
      (BillsPage(controller: c), '默认账本'),
      (AssetsPage(controller: c), '资产'),
      (SavingsPage(controller: c), '存钱'),
      (ChartsPage(controller: c), '统计'),
      (ProfilePage(controller: c), '我的'),
    ];
    final tops = <String, double>{};
    for (final (page, title) in cases) {
      await tester.pumpWidget(MaterialApp(home: page));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      expect(find.text(title), findsWidgets, reason: '缺少标题 $title');
      tops[title] = tester.getTopLeft(find.text(title).first).dy;
    }
    final base = tops.values.first;
    for (final e in tops.entries) {
      expect((e.value - base).abs(), lessThanOrEqualTo(1.0),
          reason: '${e.key} 标题高度 ${e.value}，基准 $base');
    }
  });

  testWidgets('平板左侧导航点「我的」能进入我的页', (tester) async {
    await _size(tester, const Size(1024, 768));
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: AppShell(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 宽屏走左侧导航栏（底栏不出现）
    expect(find.byType(BottomNavigationBar), findsNothing);
    await tester.tap(find.text('我的').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('账本管理'), findsOneWidget);
    expect(find.text('分类管理'), findsOneWidget);
  });
}
