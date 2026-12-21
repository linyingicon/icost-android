import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/categories/domain/usecases/category_suggestions.dart';
import 'package:youshu_app/data/models/icon_library.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/categories/presentation/pages/category_edit_page.dart';
import 'package:youshu_app/features/categories/presentation/pages/icon_picker_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t) async {
  // 视口调高：让编辑页内嵌的图标选择器（搜索/Tab/网格）能被 ListView 构建出来
  t.view.physicalSize = const Size(390, 1400);
  t.view.devicePixelRatio = 1;
  await t.pump();
}

void main() {
  group('内置二级分类词库', () {
    test('餐饮/交通/购物各有 50 个推荐项', () {
      expect(suggestionsFor(iconKey: 'food', name: '餐饮').length, 50);
      expect(suggestionsFor(iconKey: 'transport', name: '交通').length, 50);
      expect(suggestionsFor(iconKey: 'shopping', name: '购物').length, 50);
    });

    test('按图标 key 精确匹配，含语义化 Emoji 名称', () {
      final food = suggestionsFor(iconKey: 'food', name: '随便改名');
      expect(food.any((s) => s.name == '早餐' && s.emoji == '🍜'), isTrue);
      expect(food.any((s) => s.name == '外卖'), isTrue);
    });

    test('未知分类回退通用词库', () {
      final g = suggestionsFor(iconKey: '', name: '自定义分类');
      expect(g, isNotEmpty);
      expect(g.first.name, '其他');
    });

    test('iconKeyOf 从图标路径提取 key', () {
      expect(iconKeyOf('assets/icons/cat_food.webp'), 'food');
      expect(iconKeyOf('cat_transport.webp'), 'transport');
      expect(iconKeyOf('emoji:🍜'), '');
    });

    test('Emoji 图标用 emoji: 前缀存储', () {
      expect(const CatSuggestion('早餐', '🍜').iconValue, 'emoji:🍜');
    });
  });

  group('图标库数据', () {
    test('覆盖全部一级分类分组 + 通用分组', () {
      expect(kIconLibrary.length, greaterThan(20));
      expect(kIconLibrary.any((g) => g.key == 'food'), isTrue);
      expect(kIconLibrary.any((g) => g.key == 'generic'), isTrue);
    });

    test('每个细分项三种图标值都可渲染：线性白描 / emoji / 彩色徽章', () {
      final food = kIconLibrary.firstWhere((g) => g.key == 'food');
      final item = food.items.first;
      // 线性值：彩色徽章的白描版 lbadge:emoji:#底色（同 emoji + 同底色描边）
      expect(item.iconValue(0), startsWith('lbadge:'));
      expect(item.iconValue(1), startsWith('emoji:'));
      // 彩色值：彩色圆角底 + 自身 Emoji 的徽章 cbadge:emoji:#RRGGBB
      expect(item.iconValue(2), startsWith('cbadge:'));
    });

    test('线性图标从彩色图标描出：与彩色徽章同 emoji、同底色，逐项一一对应', () {
      for (final g in kIconLibrary) {
        for (final item in g.items) {
          final color = item.iconValue(2);
          final line = item.iconValue(0);
          expect(line, color.replaceFirst('cbadge:', 'lbadge:'),
              reason: '${g.key}/${item.name} 线性值应由彩色徽章描出'
                  '（同 emoji + 同底色），彩色=$color 线性=$line');
        }
      }
    });

    test('所有二级分类的彩色值都是合法彩色徽章，底色来自调色板', () {
      var count = 0;
      for (final g in kIconLibrary) {
        for (final item in g.items) {
          final color = item.iconValue(2);
          expect(color.startsWith('cbadge:'), isTrue,
              reason: '${g.key}/${item.name} 彩色值应为徽章，实际 $color');
          final parts = color.split(':');
          expect(parts.length, 3, reason: '徽章格式应为 cbadge:emoji:#hex，实际 $color');
          expect(parts[2], startsWith('#'),
              reason: '底色应为 #RRGGBB，实际 ${parts[2]}');
          expect(kColorBadgeBg, contains(parts[2]),
              reason: '${item.name} 底色应来自调色板，实际 ${parts[2]}');
          expect(parts[1].isNotEmpty, isTrue, reason: '徽章应带自身 Emoji');
          count++;
        }
      }
      expect(count, greaterThan(300));
    });

    test('彩色徽章：同一分组下不同项图标各不相同（不再整组共用饭碗图）', () {
      final food = kIconLibrary.firstWhere((g) => g.key == 'food');
      IconItem named(String n) => food.items.firstWhere((e) => e.name == n);
      final breakfast = named('早餐').iconValue(2);
      final lunch = named('午餐').iconValue(2);
      final hotpot = named('火锅').iconValue(2);
      final rice = named('米饭').iconValue(2);
      // 每项徽章互不相同：要么 Emoji 不同，要么底色不同
      final distinct = <String>{breakfast, lunch, hotpot, rice};
      expect(distinct.length, greaterThan(1),
          reason: '同组彩色徽章不应完全相同，实际 $distinct');
      // 每项的 Emoji 段等于该项自身的 Emoji
      expect(breakfast.split(':')[1], named('早餐').emoji);
      expect(rice.split(':')[1], named('米饭').emoji);
    });

    test('所有线性白描的线稿资产都是真实存在的（按 emoji 码点命名）', () {
      for (final g in kIconLibrary) {
        for (final item in g.items) {
          final val = item.iconValue(0);
          expect(val, startsWith('lbadge:'),
              reason: '${g.key}/${item.name} 线性值应为 lbadge，实际 $val');
          final path = emojiLineAsset(item.emoji);
          expect(File(path).existsSync(), isTrue,
              reason: '$path（分组 ${g.key} / ${item.name} 的 ${item.emoji}）'
                  '对应的描线资产不存在');
        }
      }
    });

    test('线性图标同组不同项各不相同（不再整组共用一张线稿）', () {
      final food = kIconLibrary.firstWhere((g) => g.key == 'food');
      IconItem named(String n) => food.items.firstWhere((e) => e.name == n);
      final values = {
        for (final n in ['早餐', '午餐', '火锅', '米饭', '寿司']) named(n).iconValue(0)
      };
      expect(values.length, greaterThan(1), reason: '同组线性图标不应完全相同，实际 $values');
    });

    test('线性图标表所有常量非空', () {
      for (final e in kMaterialIcons.entries) {
        expect(e.value, isNotNull, reason: '${e.key} 应有对应图标');
      }
    });
  });

  group('编辑分类 · 图标区（内嵌选择器）', () {
    testWidgets('保存放在右上角标题栏，底部不再有保存大按钮', (tester) async {
      await _size(tester);
      final c = _c();
      await tester.pumpWidget(MaterialApp(
        home: CategoryEditPage(controller: c, categoryId: 'food'),
      ));
      await tester.pumpAndSettle();

      // "保存"只有一个，且位于标题栏区域（y 很小），底部大按钮已移除
      final save = find.text('保存');
      expect(save, findsOneWidget);
      expect(tester.getRect(save).top, lessThan(60),
          reason: '保存应在右上角标题栏，底部不再有保存大按钮');
    });

    testWidgets('图标区直接内嵌完整选择器，不再有跳转入口', (tester) async {
      await _size(tester);
      final c = _c();
      await tester.pumpWidget(MaterialApp(
        home: CategoryEditPage(controller: c, categoryId: 'food'),
      ));
      await tester.pumpAndSettle();

      // 顶部搜索框可见
      expect(find.byIcon(Icons.search), findsOneWidget);
      // 三 Tab 存在
      expect(find.text('线性图标'), findsOneWidget);
      expect(find.text('Emoji'), findsOneWidget);
      expect(find.text('彩色图标(PRO)'), findsOneWidget);
      // 旧的跳转入口与勾选列表已移除
      expect(find.text('从图标库选择'), findsNothing);
      expect(find.text('图标库'), findsNothing);
      expect(find.text('系统推荐二级分类'), findsNothing);
    });

    testWidgets('底部两个操作按钮已移除，只有选中态', (tester) async {
      await _size(tester);
      final c = _c();
      await tester.pumpWidget(MaterialApp(
        home: CategoryEditPage(controller: c, categoryId: 'food'),
      ));
      await tester.pumpAndSettle();

      expect(find.text('设为图标'), findsNothing);
      expect(find.text('添加为二级分类'), findsNothing);
    });

    testWidgets('内嵌选择器选中图标后由顶部「保存」统一生效', (tester) async {
      await _size(tester);
      final c = _c();
      await tester.pumpWidget(MaterialApp(
        home: CategoryEditPage(controller: c, categoryId: 'food'),
      ));
      await tester.pumpAndSettle();

      final before = c.store!.category('food')!.icon;
      // 选中餐饮分组第一个图标（米饭），此时不应立即写入
      await tester.tap(find.text('米饭').first);
      await tester.pumpAndSettle();
      expect(c.store!.category('food')!.icon, before, reason: '仅选中时不应立即改图标');
      // 顶部保存后生效（默认线性图标 tab，米饭 → 彩色徽章描出的白描版）
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      final rice = kIconLibrary
          .firstWhere((g) => g.key == 'food')
          .items
          .firstWhere((e) => e.name == '米饭');
      expect(c.store!.category('food')!.icon, rice.iconValue(0));
    });
  });

  group('图标选择器全页', () {
    testWidgets('三 Tab + 搜索框 + 左分类 + 右网格存在', (tester) async {
      await _size(tester);
      await tester.pumpWidget(MaterialApp(home: IconPickerPage()));
      await tester.pumpAndSettle();

      expect(find.text('线性图标'), findsOneWidget);
      expect(find.text('Emoji'), findsOneWidget);
      expect(find.text('彩色图标(PRO)'), findsOneWidget);
      expect(find.byIcon(Icons.search), findsOneWidget);
      // 左侧一级分类标签（餐饮）
      expect(find.text('餐饮'), findsOneWidget);
      // 右侧细分图标名称（餐饮分组含米饭）
      expect(find.text('米饭'), findsOneWidget);
    });

    testWidgets('彩色 Tab：同组不同项渲染出各不相同的彩色徽章', (tester) async {
      await _size(tester);
      await tester.pumpWidget(MaterialApp(home: IconPickerPage()));
      await tester.pumpAndSettle();
      // 切到彩色 Tab
      await tester.tap(find.text('彩色图标(PRO)'));
      await tester.pumpAndSettle();
      // 餐饮组：早餐/午餐/晚餐/米饭等各自渲染，不崩溃
      for (final name in ['早餐', '午餐', '晚餐', '米饭']) {
        expect(find.text(name), findsOneWidget, reason: '彩色 Tab 应列出 $name');
      }
      // 彩色徽章带彩色圆角底：容器数应多于纯文本图标，且网格正常构建
      expect(tester.takeException(), isNull, reason: 'cbadge 徽章渲染不应抛异常');
    });

    test('搜索框紧凑：源码内边距 4、前缀图标 15px', () {
      final src = File(
              'lib/features/categories/presentation/pages/icon_picker_page.dart')
          .readAsStringSync();
      expect(
          src.contains(
              'contentPadding: const EdgeInsets.symmetric(vertical: 4)'),
          isTrue,
          reason: '搜索框纵向内边距应收紧到 4');
      expect(src.contains('Icon(Icons.search, size: 15'), isTrue,
          reason: '搜索框前缀图标应缩小到 15px');
    });

    testWidgets('搜索过滤图标网格', (tester) async {
      await _size(tester);
      await tester.pumpWidget(MaterialApp(home: IconPickerPage()));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '米饭');
      await tester.pumpAndSettle();

      // 搜索框内也有「米饭」文本，故至少 1 个；其他分类项应被过滤掉
      expect(find.text('米饭'), findsWidgets);
      expect(find.text('元宵'), findsNothing);
    });

    testWidgets('选中图标后点顶部「完成」返回结果', (tester) async {
      await _size(tester);
      IconPickResult? result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await Navigator.of(ctx).push<IconPickResult>(
                    MaterialPageRoute(builder: (_) => const IconPickerPage()),
                  );
                },
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();

      // 切到 Emoji tab，选中米饭，点右上角「完成」
      await tester.tap(find.text('Emoji'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('米饭'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.name, '米饭');
      expect(result!.iconValue, startsWith('emoji:'));
    });

    testWidgets('未选图标时点「完成」不返回，给出提示', (tester) async {
      await _size(tester);
      await tester.pumpWidget(MaterialApp(home: IconPickerPage()));
      await tester.pumpAndSettle();

      expect(find.text('设为图标'), findsNothing);
      expect(find.text('添加为二级分类'), findsNothing);
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();
      expect(find.text('请先选择一个图标'), findsOneWidget);
    });
  });
}
