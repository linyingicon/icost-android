import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/categories/presentation/pages/categories_page.dart';
import 'package:youshu_app/features/records/presentation/pages/category_bills_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1;
  await t.pump();
}

void main() {
  setUp(() => fixedMonth = '2026-11');
  tearDown(() => fixedMonth = null);

  testWidgets('查看账单以整页打开，不是底部弹层', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: CategoriesPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const ValueKey('cat-more-food')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.text('查看账单'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 整页组件已入栈；原来的「更多」选项菜单已不在
    expect(find.byType(CategoryBillsPage), findsOneWidget);
    expect(find.text('「餐饮」的账单'), findsOneWidget);
  });

  testWidgets('全页默认显示当月，顶部有月份切换箭头，无「本月」按钮', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(
      home: CategoryBillsPage(controller: c, catId: 'food', catName: '餐饮'),
    ));
    await tester.pumpAndSettle();

    expect(find.text('2026 年 11 月'), findsOneWidget);
    expect(find.text('本月'), findsNothing, reason: '当月时「本月」按钮应隐藏');
    // 左右切换箭头存在（chevron_left / chevron_right）
    expect(find.byIcon(Icons.chevron_left), findsWidgets);
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
  });

  testWidgets('点左箭头切到上个月，出现「本月」按钮，统计随月份联动', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(
      home: CategoryBillsPage(controller: c, catId: 'food', catName: '餐饮'),
    ));
    await tester.pumpAndSettle();

    expect(find.text('2026 年 11 月'), findsOneWidget);

    // 点左箭头 → 2026 年 10 月
    await tester.tap(find.byIcon(Icons.chevron_left).last);
    await tester.pumpAndSettle();
    expect(find.text('2026 年 10 月'), findsOneWidget);
    expect(find.text('本月'), findsOneWidget, reason: '非当月应出现「本月」按钮');

    // 再点「本月」回到 11 月
    await tester.tap(find.text('本月'));
    await tester.pumpAndSettle();
    expect(find.text('2026 年 11 月'), findsOneWidget);
    expect(find.text('本月'), findsNothing);
  });

  test('月份切换工具：shiftMonth / monthLabel 正确', () {
    expect(shiftMonth('2026-11', -1), '2026-10');
    expect(shiftMonth('2026-01', -1), '2025-12');
    expect(shiftMonth('2026-12', 1), '2027-01');
    expect(monthLabel('2026-09'), '2026 年 9 月');
  });
}
