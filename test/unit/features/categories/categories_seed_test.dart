import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';

void main() {
  late Map<String, dynamic> data;
  late List<dynamic> cats;

  setUpAll(() {
    data = jsonDecode(File('assets/sample_state.json').readAsStringSync())
        as Map<String, dynamic>;
    cats = data['categories'] as List<dynamic>;
  });

  test('预设分类：无重复 id，二级分类的父级都存在', () {
    final ids = <String>{};
    for (final c in cats) {
      final id = '${c['id']}';
      expect(ids.add(id), isTrue, reason: '分类 id 重复：$id');
    }
    for (final c in cats) {
      final parent = c['parentId'];
      if (parent != null) {
        expect(ids.contains('$parent'), isTrue,
            reason: '二级分类 ${c['id']} 的父级 $parent 不存在');
      }
    }
  });

  test('预设分类：含新增一级分类且每个都有二级', () {
    final byParent = <String, int>{};
    for (final c in cats) {
      final p = c['parentId'];
      if (p != null) byParent['$p'] = (byParent['$p'] ?? 0) + 1;
    }
    final names = <String>{for (final c in cats) '${c['name']}'};
    for (final n in ['宠物', '旅行', '运动', '人情社交', '美容', '烟酒', '办公', '投资理财']) {
      expect(names, contains(n), reason: '缺少一级分类 $n');
    }
    for (final id in [
      'pet',
      'travel',
      'sports',
      'social',
      'beauty',
      'smoke',
      'office',
      'invest'
    ]) {
      expect(byParent[id] ?? 0, greaterThan(0), reason: '一级分类 $id 没有二级分类');
    }
  });

  test('预设分类：现有一级分类也补上了二级', () {
    final byParent = <String, int>{};
    for (final c in cats) {
      final p = c['parentId'];
      if (p != null) byParent['$p'] = (byParent['$p'] ?? 0) + 1;
    }
    for (final id in ['fun', 'house', 'comm', 'medical', 'edu']) {
      expect(byParent[id] ?? 0, greaterThanOrEqualTo(3),
          reason: '一级分类 $id 的二级不足');
    }
  });

  test('收入分类与支出对齐：一级分类都带二级', () {
    final byParent = <String, int>{};
    for (final c in cats) {
      final p = c['parentId'];
      if (p != null) byParent['$p'] = (byParent['$p'] ?? 0) + 1;
    }
    final incomeRoots = cats
        .where((c) => c['type'] == 'income' && c['parentId'] == null)
        .toList();
    expect(incomeRoots.length, greaterThanOrEqualTo(6), reason: '收入一级分类已扩充');
    for (final r in incomeRoots) {
      expect(byParent['${r['id']}'] ?? 0, greaterThan(0),
          reason: '收入一级分类 ${r['name']} 缺少二级分类（支出改了收入没改）');
    }
  });

  test('随机生成的支出与收入新分类已写入', () {
    final names = <String>{for (final c in cats) '${c['name']}'};
    for (final n in ['母婴', '汽车', '水果零食', '学习进修', '公益捐赠']) {
      expect(names, contains(n), reason: '缺少新增支出分类 $n');
    }
    for (final n in ['兼职收入', '理财收益', '租金收入', '红包礼金', '报销款']) {
      expect(names, contains(n), reason: '缺少新增收入分类 $n');
    }
    for (final n in ['基本工资', '奖金', '加班费', '购物退款']) {
      expect(names, contains(n), reason: '收入原一级分类缺少二级 $n');
    }
  });

  test('分类模型能正确解析 parentId', () {
    final top = cats.firstWhere((c) => c['parentId'] == null);
    final child = cats.firstWhere((c) => c['parentId'] != null);
    expect(Category(Map<String, dynamic>.from(top as Map)).parentId, isNull);
    expect(
        Category(Map<String, dynamic>.from(child as Map)).parentId, isNotNull);
  });
}
