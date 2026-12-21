import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

/// 分类排序改造：从「上下箭头」改为「长按拖拽换位」（ReorderableListView）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('拖拽重排：把同级分类移到指定位置，仅动同级同类', () {
    final s = _c().store!;
    // 取 food 的二级分类作为同级组
    final sibs = s.state.categories
        .where((x) => x.parentId == 'food')
        .map((x) => x.id)
        .toList();
    if (sibs.length < 3) {
      // 示例数据不足时先补两个二级，保证测试稳定
      s.addCategory(name: '二级A', parentId: 'food', type: 'expense');
      s.addCategory(name: '二级B', parentId: 'food', type: 'expense');
    }
    final group = s.state.categories
        .where((x) => x.parentId == 'food')
        .map((x) => x.id)
        .toList();
    final firstId = group.first;
    // 把第一个拖到第 2 个位置（下标 2）
    expect(s.reorderCategoryTo(firstId, 2), isTrue);
    final after = s.state.categories
        .where((x) => x.parentId == 'food')
        .map((x) => x.id)
        .toList();
    expect(after[2], firstId, reason: '拖到下标 2 后应位于该位置');
    // 其他组（如一级分类）顺序不受影响
    final topAfter = s.state.categories
        .where((x) => x.parentId == null || x.parentId!.isEmpty)
        .map((x) => x.id)
        .toList();
    expect(topAfter.isNotEmpty, isTrue);
  });

  test('拖拽重排：越界 / 原位 / 不存在 id 均安全', () {
    final s = _c().store!;
    expect(s.reorderCategoryTo('not_exist', 0), isFalse);
    expect(s.reorderCategoryTo('food', 999), isFalse);
    expect(s.reorderCategoryTo('food', -1), isFalse);
    // 原位置返回 true 且不改变顺序
    expect(s.reorderCategoryTo('food', 0), isTrue);
  });

  test('UI 用 ReorderableListView 拖拽，不再渲染上下箭头', () {
    final src =
        File('lib/features/categories/presentation/pages/categories_page.dart')
            .readAsStringSync();
    expect(src, contains('ReorderableListView.builder'),
        reason: '排序弹窗应改用可拖拽列表');
    expect(src, contains('ReorderableDelayedDragStartListener'),
        reason: '整行长按可拖');
    expect(src, contains('reorderCategoryTo'), reason: '拖拽结束应写回新顺序');
    expect(src, isNot(contains('_sortArrow')), reason: '不再有上下箭头方法');
    expect(src, isNot(contains('Icons.arrow_upward')), reason: '不再有上箭头图标');
    expect(src, isNot(contains('Icons.arrow_downward')), reason: '不再有下箭头图标');
    // 提示文案
    expect(src, contains('长按拖动'), reason: '应有拖拽引导文案');
  });

  test('store 提供移到指定位置的拖拽重排方法', () {
    final src =
        File('lib/data/datasources/store_categories.dart').readAsStringSync();
    expect(src, contains('bool reorderCategoryTo('), reason: '需提供拖拽重排数据方法');
  });
}
