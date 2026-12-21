import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:youshu_app/data/models/category_icons.dart';
import 'package:youshu_app/data/models/models.dart';

/// 默认分类统一用「新线性图标」（lbadge:emoji:#底色，与图标选择器线性 Tab 一致），
/// 同组不同分类图标各不相同；用户手动换过的图标不被迁移覆盖。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('示例数据里所有默认分类都是新线性图标 lbadge', () {
    final data = jsonDecode(File('assets/sample_state.json').readAsStringSync())
        as Map<String, dynamic>;
    final cats = data['categories'] as List;
    var n = 0;
    for (final c in cats) {
      final icon = '${c['icon'] ?? ''}';
      expect(icon, startsWith('lbadge:'),
          reason: '默认分类 ${c['name']} 应使用新线性图标，实际 $icon');
      expect(icon.split(':').length, 3,
          reason: '线性图标格式应为 lbadge:emoji:#底色，实际 $icon');
      n++;
    }
    expect(n, greaterThan(100), reason: '默认分类应基本都是新线性图标');
  });

  test('示例数据默认分类无「同名多父」重复（红包含支出/收入两种类型除外）', () {
    final data = jsonDecode(File('assets/sample_state.json').readAsStringSync())
        as Map<String, dynamic>;
    final cats = data['categories'] as List;
    final byId = <String, dynamic>{
      for (final c in cats) '${c['id']}': c,
    };
    final parents = <String, List<String>>{};
    for (final c in cats) {
      final pid = '${c['parentId'] ?? ''}';
      if (pid.isEmpty || !byId.containsKey(pid)) continue;
      final key = '${c['name']}|${c['type']}';
      (parents[key] ??= <String>[]).add('${c['name']}@${byId[pid]['name']}');
    }
    final dups = parents.entries.where((e) => e.value.length > 1).toList();
    expect(dups, isEmpty, reason: '同名同类默认分类不应重复：$dups');
  });

  test('默认分类配色：支出红色系 / 收入绿色系 / 转账中性', () {
    final data = jsonDecode(File('assets/sample_state.json').readAsStringSync())
        as Map<String, dynamic>;
    final cats = data['categories'] as List;
    bool isRed(String h) {
      final r = int.parse(h.substring(1, 3), radix: 16);
      final g = int.parse(h.substring(3, 5), radix: 16);
      final b = int.parse(h.substring(5, 7), radix: 16);
      return r > g * 1.2 && r > b * 1.2;
    }

    bool isGreen(String h) {
      final r = int.parse(h.substring(1, 3), radix: 16);
      final g = int.parse(h.substring(3, 5), radix: 16);
      final b = int.parse(h.substring(5, 7), radix: 16);
      return g > r * 1.1 && g > b * 1.02;
    }

    var expense = 0, income = 0, transfer = 0;
    for (final c in cats) {
      final color = '${c['color'] ?? ''}';
      switch (c['type']) {
        case 'expense':
          expense++;
          expect(isRed(color), isTrue,
              reason: '支出分类 ${c['name']} 应为红色系，实际 $color');
        case 'income':
          income++;
          expect(isGreen(color), isTrue,
              reason: '收入分类 ${c['name']} 应为绿色系，实际 $color');
        case 'transfer':
          transfer++;
          expect(color, '#7C8DB5', reason: '转账应保持中性色');
      }
    }
    expect(expense, greaterThan(80));
    expect(income, greaterThan(20));
    expect(transfer, 1);
  });

  test('categoryLinearIconFor 生成合法 lbadge 且同组不同项各不相同', () {
    final rice = categoryLinearIconFor('早餐');
    final lunch = categoryLinearIconFor('午餐');
    final coffee = categoryLinearIconFor('咖啡');
    expect(rice, startsWith('lbadge:'));
    expect(lunch, startsWith('lbadge:'));
    expect(coffee, startsWith('lbadge:'));
    // 各自 Emoji 不同
    expect(rice.split(':')[1], '🍜');
    expect(coffee.split(':')[1], '☕');
    final set = <String>{rice, lunch, coffee};
    expect(set.length, 3, reason: '同组不同分类线性图标应各不相同');
    // 无法映射的自定义名返回空串
    expect(categoryLinearIconFor(''), '');
  });

  test('线性化迁移只升级旧默认彩色插画，保留用户自定义图标', () {
    final st = IcostState.fromJson({
      'categories': [
        // 仍是旧默认彩色插画 → 升级为新线性
        {'id': 'c1', 'name': '餐饮', 'icon': 'assets/icons/cat_food.webp'},
        // 用户给「咖啡」手动选了 emoji，不应被覆盖
        {'id': 'c2', 'name': '咖啡', 'icon': 'emoji:☕'},
        // 已是新线性，不变
        {'id': 'c3', 'name': '交通', 'icon': categoryLinearIconFor('交通')},
      ],
    });
    String iconOf(String id) =>
        (st.raw['categories'] as List).firstWhere((e) => e['id'] == id)['icon']
            as String;
    expect(linearizeDefaultCategoryIcons(st), isTrue);
    expect(iconOf('c1'), categoryLinearIconFor('餐饮'));
    expect(iconOf('c2'), 'emoji:☕', reason: '用户自定义图标不应被覆盖');
    expect(iconOf('c3'), categoryLinearIconFor('交通'));
    // 再跑一次无变化
    expect(linearizeDefaultCategoryIcons(st), isFalse);
  });

  test('35 张旧彩色插画资产仍保留（历史数据兼容）', () {
    const keys = [
      'baby',
      'beauty',
      'bonus',
      'car',
      'claim',
      'clothes',
      'comm',
      'daily',
      'digital',
      'donate',
      'edu',
      'food',
      'fruit',
      'fun',
      'giftmoney',
      'house',
      'invest',
      'medical',
      'office',
      'other',
      'parttime',
      'pet',
      'redpacket',
      'refund',
      'repair',
      'salary',
      'shopping',
      'smoke',
      'social',
      'sports',
      'transfer',
      'transport',
      'travel',
      'veggie',
      'welfare',
    ];
    for (final k in keys) {
      expect(File('assets/icons/cat_$k.webp').existsSync(), isTrue,
          reason: 'cat_$k.webp 缺失');
    }
  });
}
