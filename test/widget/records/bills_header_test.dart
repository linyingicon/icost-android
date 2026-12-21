import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _boot(WidgetTester t, double width) async {
  fixedMonth = '2026-11'; // 示例数据固定在 2026-11，避免跨月后用例随系统时间漂移
  t.view.physicalSize = Size(width, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
  await t.pumpWidget(MaterialApp(home: BillsPage(controller: _c())));
  await t.pumpAndSettle(const Duration(milliseconds: 300));
}

List<String> _overflows(WidgetTester t) {
  final out = <String>[];
  while (true) {
    final e = t.takeException();
    if (e == null) break;
    final s = e.toString();
    if (s.contains('overflowed by') || s.contains('RenderFlex'))
      out.add(s.split('\n').first);
  }
  return out;
}

/// 「本月」按钮 Visibility 的 visible 值（当月 false / 非当月 true）
bool _todayVisible(WidgetTester t) =>
    t.widget<Visibility>(find.byKey(const Key('today-chip'))).visible;

/// 某个子项所在 FittedBox 的缩放比（缩放后宽度 / 子项自然宽度）
double _fitScale(WidgetTester t, Finder child) {
  final fbox = find.ancestor(of: child, matching: find.byType(FittedBox)).first;
  final natural = t.getSize(child).width;
  return natural == 0 ? 0 : t.getSize(fbox).width / natural;
}

void main() {
  testWidgets('首页类型快捷筛选可切换并恢复全部', (tester) async {
    await _boot(tester, 390);
    final expense = find.byKey(const Key('bill-type-expense'));
    final all = find.byKey(const Key('bill-type-all'));
    expect(expense, findsOneWidget);
    await tester.ensureVisible(expense);
    await tester.tap(expense);
    await tester.pumpAndSettle();
    final expenseSemantics =
        find.ancestor(of: expense, matching: find.byType(Semantics)).first;
    expect(
        tester.widget<Semantics>(expenseSemantics).properties.selected, isTrue);
    await tester.drag(
        find.byType(CustomScrollView).first, const Offset(0, 500));
    await tester.pumpAndSettle();
    await tester.tap(all);
    await tester.pumpAndSettle();
    expect(tester.widget<Semantics>(expenseSemantics).properties.selected,
        isFalse);
  });
  testWidgets('切换月份后筛选与收支日历位置固定不变', (tester) async {
    await _boot(tester, 390);
    final filter = find.text('筛选').first;
    final cal = find.text('收支日历').first;
    final todaySlot = find.byKey(const Key('today-chip'));
    // 当月：「本月」按钮隐藏，但占位保留
    expect(_todayVisible(tester), isFalse, reason: '当月不应显示「本月」按钮');
    final f0 = tester.getRect(filter);
    final c0 = tester.getRect(cal);
    final t0 = tester.getRect(todaySlot);
    // 往前翻两个月（变成非当前月）
    await tester.tap(find.byIcon(Icons.chevron_left).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    await tester.tap(find.byIcon(Icons.chevron_left).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    final f1 = tester.getRect(filter);
    final c1 = tester.getRect(cal);
    final t1 = tester.getRect(todaySlot);
    expect(f1.left, closeTo(f0.left, 0.5), reason: '筛选按钮位置不应随月份变化');
    expect(f1.right, closeTo(f0.right, 0.5));
    expect(c1.left, closeTo(c0.left, 0.5), reason: '收支日历位置不应随月份变化');
    expect(c1.right, closeTo(c0.right, 0.5));
    // 非当月：「本月」按钮出现，但占位位置不随月份变化
    expect(_todayVisible(tester), isTrue, reason: '非当月应显示「本月」按钮');
    expect(t1.left, closeTo(t0.left, 0.5), reason: '本月按钮占位不应随月份变化');
    expect(t1.right, closeTo(t0.right, 0.5));
    expect(t1.top, closeTo(t0.top, 0.5));
    expect(t1.bottom, closeTo(t0.bottom, 0.5));
  });

  for (final w in [390.0, 360.0]) {
    testWidgets('切到非当前月后月份完整可见（宽 $w）', (tester) async {
      await _boot(tester, w);

      expect(find.textContaining('年'), findsOneWidget);

      // 向前翻两个月：筛选/收支日历固定贴右，不随月份出现额外按钮
      await tester.tap(find.byIcon(Icons.chevron_left).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      await tester.tap(find.byIcon(Icons.chevron_left).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 200));

      expect(_overflows(tester), isEmpty);
      expect(_todayVisible(tester), isTrue, reason: '非当月应显示本月按钮');
      expect(find.text('筛选'), findsOneWidget);
      expect(find.text('收支日历'), findsOneWidget);

      // 月份标签不再使用省略号截断
      final monthText = tester.widget<Text>(find.textContaining('年').first);
      expect(monthText.overflow, isNot(TextOverflow.ellipsis));
      expect(monthText.maxLines, 1);

      // 日期拿到足够宽度（真机 14px 字号下 11 个字符约需 92dp）
      final monthBox = tester.getSize(find
          .ancestor(
              of: find.text(monthText.data!), matching: find.byType(FittedBox))
          .first);
      expect(monthBox.width, greaterThanOrEqualTo(90),
          reason: '月份可用宽度不足：${monthBox.width}');
      // 测试字体（Ahem）每字等宽，缩放比天然偏低，仅做下限保护
      expect(_fitScale(tester, find.text(monthText.data!)), greaterThan(0.55));

      // 筛选 / 收支日历固定贴右，位置不随月份变化（不再用 FittedBox 缩放）
      final calendarRect = tester.getRect(find.text('收支日历').first);
      final screenW = tester.getSize(find.byType(BillsPage)).width;
      // 头部左右内边距合计固定，确认按钮贴住内容右缘
      expect(screenW - 16 - calendarRect.right, lessThan(24),
          reason: '按钮组没有贴右：右边距 ${screenW - 16 - calendarRect.right}');
      expect(calendarRect.right, lessThanOrEqualTo(screenW));
    });
  }

  testWidgets('月份与左右箭头成一组，与筛选按钮分开（对齐 Web .month-title）', (tester) async {
    await _boot(tester, 390);

    // 左右箭头与月份文字共享同一个 FittedBox（紧凑整体）
    final left = find.byIcon(Icons.chevron_left).first;
    final right = find.byIcon(Icons.chevron_right).first;
    final month = find.textContaining('年').first;
    final leftFb = tester.widget<FittedBox>(
        find.ancestor(of: left, matching: find.byType(FittedBox)).first);
    final rightFb = tester.widget<FittedBox>(
        find.ancestor(of: right, matching: find.byType(FittedBox)).first);
    final monthFb = tester.widget<FittedBox>(
        find.ancestor(of: month, matching: find.byType(FittedBox)).first);
    expect(identical(leftFb, rightFb), isTrue);
    expect(identical(leftFb, monthFb), isTrue);

    // 筛选/收支日历在固定按钮组（Row），不与月份箭头组共用缩放容器
    final filterRow = tester.widget<Row>(
        find.ancestor(of: find.text('筛选'), matching: find.byType(Row)).first);
    final monthGroupRow = tester.widget<Row>(
        find.ancestor(of: month, matching: find.byType(Row)).first);
    expect(identical(filterRow, monthGroupRow), isFalse);

    // 右箭头与筛选按钮之间有可见水平间距，未贴在一起
    final arrowRect = tester.getRect(right);
    final filterRect = tester.getRect(find.text('筛选').first);
    expect(filterRect.left - arrowRect.right, greaterThan(8),
        reason: '右箭头贴到了筛选按钮：间距 ${filterRect.left - arrowRect.right}');

    expect(_overflows(tester), isEmpty);
  });

  testWidgets('当月隐藏「本月」，切到非当月显示，点击后回到当月再次隐藏', (tester) async {
    await _boot(tester, 390);
    // 当月不显示本月按钮
    expect(_todayVisible(tester), isFalse, reason: '当月不应显示「本月」按钮');

    // 往前翻到非当月，按钮出现
    await tester.tap(find.byIcon(Icons.chevron_left).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(_todayVisible(tester), isTrue, reason: '非当月应显示「本月」按钮');
    final nonCurrentSlot = tester.getRect(find.byKey(const Key('today-chip')));

    // 点「本月」回到当月
    await tester.tap(find.text('本月'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(_todayVisible(tester), isFalse, reason: '回到当月后按钮应再次隐藏');
    // 占位位置不跳变
    final currentSlot = tester.getRect(find.byKey(const Key('today-chip')));
    expect(currentSlot.left, closeTo(nonCurrentSlot.left, 0.5),
        reason: '回到当月后占位位置不变');
    // 月份文字应为当前月（测试里用固定月份）
    final p = (fixedMonth ?? '').split('-');
    final expectLabel = '${int.parse(p[0])} 年 ${int.parse(p[1])} 月';
    expect(find.text(expectLabel), findsOneWidget,
        reason: '应回到当前月 $expectLabel');
  });

  testWidgets('日汇总行的日期不被省略号截断', (tester) async {
    await _boot(tester, 390);
    final dayText =
        tester.widgetList<Text>(find.textContaining('月').first).first;
    expect(dayText.overflow, isNot(TextOverflow.ellipsis));
    expect(_overflows(tester), isEmpty);
  });

  testWidgets('日汇总行字号固定，金额位数不同也不缩放', (tester) async {
    await _boot(tester, 390);
    // 支出/收入汇总文字一律固定 12.5 字号，不再用 FittedBox 随内容缩放
    final texts = tester.widgetList<Text>(find.byType(Text)).where((w) =>
        (w.data ?? '').startsWith('支出:') || (w.data ?? '').startsWith('收入:'));
    expect(texts, isNotEmpty);
    for (final t in texts) {
      expect(t.style?.fontSize, 12.5,
          reason: '汇总金额「${t.data}」字号应固定为 12.5，不随位数缩放');
    }
  });

  testWidgets('日汇总行：支出/收入各自固定列、整体贴右且位置稳定', (tester) async {
    await _boot(tester, 390);
    // 翻到 10 月，示例数据里 10-15 同日既有支出又有收入
    await tester.tap(find.byIcon(Icons.chevron_left).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    final expense = find.textContaining('支出:').first;
    final income = find.textContaining('收入:').first;
    expect(expense, findsOneWidget, reason: '10-15 应显示支出汇总');
    expect(income, findsOneWidget, reason: '10-15 应显示收入汇总');

    // 支出、收入各占一个固定宽列（SizedBox），配置宽度一致 → 起点不随金额位数变化
    final expCol =
        find.ancestor(of: expense, matching: find.byType(SizedBox)).first;
    final incCol =
        find.ancestor(of: income, matching: find.byType(SizedBox)).first;
    final expW = tester.widget<SizedBox>(expCol).width;
    final incW = tester.widget<SizedBox>(incCol).width;
    expect(expW, greaterThan(0));
    expect(expW, incW, reason: '支出/收入两列配置宽度应一致，保证起点对齐: $expW vs $incW');

    // 折叠箭头处于最右侧、整体贴右
    final arrow = find.byIcon(Icons.keyboard_arrow_up).first;
    final groupRight = tester.getRect(arrow).right;
    final screenW = tester.getSize(find.byType(BillsPage)).width;
    expect(groupRight, greaterThan(screenW * 0.6),
        reason: '收支金额组没有靠右：右缘 $groupRight / 屏宽 $screenW');
    expect(screenW - groupRight, lessThanOrEqualTo(20),
        reason: '收支金额组离右缘过远：${screenW - groupRight}');

    expect(_overflows(tester), isEmpty);
  });
}
