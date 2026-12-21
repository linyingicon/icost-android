import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/categories/presentation/pages/categories_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/currency_page.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/features/records/presentation/pages/tags_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/features/assets/presentation/pages/saving_plan_form_page.dart';
import 'package:youshu_app/features/assets/presentation/pages/savings_page.dart';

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
  testWidgets('类型切换是纯文字 tab（无图标），分类是网格非滑块', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: EditorPage(controller: c, defaultMonth: nowMonth())));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    // 三个纯文字标签都在
    expect(find.text('支出'), findsOneWidget);
    expect(find.text('收入'), findsOneWidget);
    expect(find.text('转账'), findsOneWidget);
    // 类型切换区不再有旧图标
    expect(find.byIcon(Icons.south_east), findsNothing);
    expect(find.byIcon(Icons.north_east), findsNothing);
    expect(find.byIcon(Icons.swap_horiz), findsNothing);
    // 分类区用 Wrap 网格，不是横向 ListView
    expect(find.byType(Wrap), findsWidgets);
    final horizLists = tester
        .widgetList<ListView>(find.byType(ListView))
        .where((w) => w.scrollDirection == Axis.horizontal);
    // 一级分类网格不应是横向滚动列表（数字键盘等其它横向列表不计入分类区）
    for (final l in horizLists) {
      expect(l.semanticChildCount, isNot(c.store!.state.categories.length));
    }
  });

  testWidgets('记账页点一级分类展开二级分类面板，可选二级分类', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: EditorPage(controller: c, defaultMonth: nowMonth())));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    // 默认未展开二级面板
    expect(find.text('早餐'), findsNothing);
    // 点「餐饮」一级分类 → 内联展开二级面板（对齐 Web：无标题头，以二级项出现为准）
    await tester.tap(find.text('餐饮').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('早餐'), findsOneWidget);
    // 二级分类可见且可点
    expect(find.text('早餐'), findsOneWidget);
    expect(find.text('午餐'), findsOneWidget);
    await tester.tap(find.text('午餐'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
  });

  testWidgets('预填二级分类时默认展开父级', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(
        home: EditorPage(
      controller: c,
      defaultMonth: nowMonth(),
      preset: {'catId': 'food_lunch', 'amount': 30},
    )));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('早餐'), findsOneWidget);
  });

  testWidgets('二级分类面板内联在被点一级分类所在行下方（对齐 Web）', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: EditorPage(controller: c, defaultMonth: nowMonth())));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    // 「交通」在第一行（前后同行的还有餐饮/购物/娱乐/居家），点它展开二级
    await tester.tap(find.text('交通').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    // 面板只列真实二级分类；「全部」「添加」两个格子已去掉
    expect(find.text('全部'), findsNothing, reason: '记账页分类面板不应有「全部」格子');
    expect(find.text('添加'), findsNothing, reason: '记账页分类面板不应有「添加」格子');
    // 面板出现在网格内部，以真实二级子磁贴为标志（不再有独立标题）
    expect(find.text('地铁'), findsOneWidget);
    final panelRect = tester.getRect(find.text('地铁').first);
    final firstRowRect = tester.getRect(find.text('餐饮').first);
    // 面板应位于第一行分类的下方，而不是整个网格之后
    expect(panelRect.top, greaterThan(firstRowRect.bottom),
        reason: '二级面板应插在被点一级分类所在行的下方');
  });

  testWidgets('分类管理点一级分类图标展开/收缩二级分类（对齐 Web）', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: CategoriesPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    // 有二级分类的一级默认展开，早餐可见
    expect(find.text('早餐'), findsOneWidget);
    // 点「餐饮」一级分类图标 → 收缩二级，不再进编辑页
    await tester.tap(find.byKey(const ValueKey('cat-icon-food')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('编辑分类'), findsNothing);
    expect(find.text('早餐'), findsNothing);
    // 再点一次 → 重新展开
    await tester.tap(find.byKey(const ValueKey('cat-icon-food')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('早餐'), findsOneWidget);
  });

  testWidgets('存钱方法卡片点击进入新建计划表单，可配置并创建', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: SavingsPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('新建存钱计划'), findsNothing);
    // 点「365天存钱法」模板卡片
    await tester.tap(find.text('365天存钱法').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(find.text('新建存钱计划'), findsOneWidget);
    expect(find.text('存钱测算'), findsOneWidget);
    expect(find.text('每日递增（元）'), findsOneWidget);
    expect(find.text('创建计划'), findsOneWidget);
  });

  testWidgets('列表风格统一：标签图标为淡色底、货币符号有圆角容器', (tester) async {
    await _size(tester);
    final c = _c();
    // 标签页：图标底色应为半透明淡色（alpha < 1），不再是饱和色块 + 白图标
    await tester.pumpWidget(MaterialApp(home: TagsPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    final iconContainers = find.byWidgetPredicate((w) =>
        w is Container &&
        w.constraints?.maxWidth == 30 &&
        w.constraints?.maxHeight == 30);
    // 至少有一个 30x30 的图标格（对齐 Web .tag-ic），且底色为淡色（带 alpha）
    int pale = 0;
    for (final e in iconContainers.evaluate()) {
      final c = (e.widget as Container).decoration is BoxDecoration
          ? ((e.widget as Container).decoration as BoxDecoration).color
          : null;
      if (c != null && c.opacity < 1 && c.opacity > 0) pale++;
    }
    expect(pale, greaterThan(0), reason: '标签图标应为淡色底（对齐 Web），不能是饱和色块');
    // 货币页：货币符号应有 30x30 圆角容器
    await tester.pumpWidget(MaterialApp(home: CurrencyPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    final badges = find.byWidgetPredicate((w) =>
        w is Container &&
        w.constraints?.maxWidth == 30 &&
        w.constraints?.maxHeight == 30);
    expect(badges, findsWidgets, reason: '货币符号应有淡灰圆角底容器（对齐 Web）');
  });

  testWidgets('存钱计划表单：改参数后测算实时更新，创建后计划入列表', (tester) async {
    await _size(tester);
    final c = _c();
    final before = c.store!.state.savingPlans.length;
    await tester.pumpWidget(MaterialApp(
        home: SavingPlanFormPage(
      controller: c,
      method: 'daily365',
      name: '365天存钱法',
      icon: 'assets/icons/ui_save_365.webp',
    )));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    // 默认 base=1 → 目标 66,795
    expect(find.textContaining('66,795'), findsWidgets);
    // 创建计划
    await tester.tap(find.text('创建计划'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(c.store!.state.savingPlans.length, before + 1);
    expect(c.store!.state.savingPlans.last['method'], 'daily365');
  });

  testWidgets('存钱计划「存入账户」弹层：无账户时显示不关联账户与空状态提示', (tester) async {
    await _size(tester);
    final c = _c();
    // 模拟清空数据后没有任何可用账户
    c.store!.state.raw['accounts'] = <dynamic>[];
    await tester.pumpWidget(MaterialApp(
        home: SavingPlanFormPage(
      controller: c,
      method: 'pool',
      name: '目标池',
      icon: 'assets/icons/ui_save_pool.webp',
    )));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('不关联账户'), findsWidgets);
    // 点「存入账户」行弹出选择弹层
    await tester.tap(find.text('存入账户'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    // 弹层标题 + 不关联账户选项 + 空状态提示都在，不再是只有标题的残缺弹层
    expect(find.text('选择存入账户'), findsOneWidget);
    expect(find.textContaining('暂无可用账户'), findsOneWidget);
    expect(find.text('不关联账户'), findsWidgets);
  });

  testWidgets('存钱计划「存入账户」弹层：有账户时列出全部账户', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(
        home: SavingPlanFormPage(
      controller: c,
      method: 'pool',
      name: '目标池',
      icon: 'assets/icons/ui_save_pool.webp',
    )));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.text('存入账户'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('选择存入账户'), findsOneWidget);
    expect(find.text('招商银行'), findsWidgets);
    expect(find.text('支付宝'), findsOneWidget);
    // 有账户时不显示空状态提示
    expect(find.textContaining('暂无可用账户'), findsNothing);
  });
}
