import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/categories/presentation/pages/categories_page.dart';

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
  group('分类升降级 / 排序 / 迁移 / 批量改色 store 写回', () {
    test('升级为一级分类：清空 parentId', () {
      final s = _c().store!;
      final kid = s.state.categories.firstWhere((x) => x.id == 'food_break');
      expect(kid.parentId, 'food');
      expect(s.promoteCategory('food_break'), isTrue);
      expect(s.category('food_break')!.parentId, isNull);
      // 重复升级（已是一级）返回 false
      expect(s.promoteCategory('food_break'), isFalse);
    });

    test('降级为二级分类：挂到目标，且自身二级一并挂过去避免三层', () {
      final s = _c().store!;
      // 给 food 造一个二级（用已有 food_break），再把 food 降级到 shopping
      expect(s.demoteCategory('food', 'shopping'), isTrue);
      expect(s.category('food')!.parentId, 'shopping');
      expect(s.category('food_break')!.parentId, 'shopping',
          reason: '原二级分类应一并挂到目标，避免三层结构');
    });

    test('降级拒绝了互为父子 / 目标不存在', () {
      final s = _c().store!;
      expect(s.demoteCategory('food', 'food'), isFalse);
      expect(s.demoteCategory('food', 'not_exist'), isFalse);
    });

    test('排序：同级内上移下移改变位置', () {
      final s = _c().store!;
      final before = s.state.categories
          .where((x) => x.parentId == 'food')
          .map((x) => x.id)
          .toList();
      final firstId = before.first;
      expect(s.moveCategory(firstId, 1), isTrue);
      final after = s.state.categories
          .where((x) => x.parentId == 'food')
          .map((x) => x.id)
          .toList();
      expect(after.indexOf(firstId), 1);
    });

    test('迁移数据：把分类（含二级）账单改挂到目标', () {
      final s = _c().store!;
      final foodIds = <String>{'food'};
      for (final c in s.state.categories) {
        if (c.parentId == 'food') foodIds.add(c.id);
      }
      final before =
          s.state.records.where((r) => foodIds.contains(r.catId)).length;
      final n = s.migrateCategory('food', 'transport');
      expect(n, before, reason: '迁移应含源分类及其全部二级分类的账单');
      expect(s.state.records.any((r) => foodIds.contains(r.catId)), isFalse);
      expect(s.demoteCategory('food', 'not_exist'), isFalse);
    });

    test('批量改色：分类及其二级统一颜色', () {
      final s = _c().store!;
      s.setCategoryColor('food', '#123456');
      expect(s.category('food')!.color, '#123456');
      expect(s.category('food_break')!.color, '#123456');
    });
  });

  group('分类管理更多菜单 UI', () {
    testWidgets('一级分类更多：含「降级为二级分类」', (tester) async {
      await _size(tester);
      final c = _c();
      await tester.pumpWidget(MaterialApp(home: CategoriesPage(controller: c)));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      // 找到餐饮行的更多按钮
      await tester.tap(find.byKey(const ValueKey('cat-more-food')));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(find.text('降级为二级分类'), findsOneWidget);
      expect(find.text('升级为一级分类'), findsNothing);
      expect(find.text('批量修改颜色'), findsOneWidget);
      expect(find.text('查看账单'), findsOneWidget);
    });

    testWidgets('无二级分类的一级图标点击展开，显示「添加」按钮（对齐 Web）', (tester) async {
      await _size(tester);
      final c = _c();
      // 把「餐饮」的二级分类全部删掉，模拟截图里居家/通讯那种无二级分类的情况
      final s = c.store!;
      final kids = s.state.categories
          .where((x) => x.parentId == 'food')
          .map((x) => x.id)
          .toList();
      for (final id in kids) {
        s.deleteCategory(id);
      }
      c.commit();
      await tester.pumpWidget(MaterialApp(home: CategoriesPage(controller: c)));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      // 展开前：餐饮行的展开区不存在
      expect(find.byKey(const ValueKey('cat-sub-food')), findsNothing);
      // 点无二级的一级图标 → 应展开出「添加」按钮，而不是进编辑页
      await tester.tap(find.byKey(const ValueKey('cat-icon-food')));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      final subArea = find.byKey(const ValueKey('cat-sub-food'));
      expect(subArea, findsOneWidget, reason: '点图标应展开该分类的展开区');
      expect(find.descendant(of: subArea, matching: find.text('添加')),
          findsOneWidget,
          reason: '无二级分类时展开区应只有「添加」按钮，对齐 Web');
      expect(find.text('编辑分类'), findsNothing, reason: '不再进编辑页');
    });

    testWidgets('二级分类右下角无「...」角标，编辑页底部无升级/删除按钮', (tester) async {
      await _size(tester);
      final c = _c();
      await tester.pumpWidget(MaterialApp(home: CategoriesPage(controller: c)));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      // 二级分类右下角角标已移除
      expect(find.byKey(const ValueKey('sub-more-food_break')), findsNothing);
      // 点二级分类进入编辑页
      await tester.tap(find.text('早餐').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      // 编辑页底部「升级为一级分类」「删除分类」两个按钮已按用户要求移除
      expect(find.text('升级为一级分类'), findsNothing);
      expect(find.text('删除分类'), findsNothing);
      // 升级/删除能力仍保留在 store 层（上方纯逻辑测试已覆盖）
      expect(c.store!.category('food_break')!.parentId, 'food');
    });
  });
}
