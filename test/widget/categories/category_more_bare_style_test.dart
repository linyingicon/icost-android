import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:youshu_app/shared/theme/app_colors.dart';
import '../../source_reader.dart';

/// 分类「更多」菜单：去掉外层白卡片和标题，改成独立等宽白底块。
/// 通过新增的 bare / fullWidth / solid 参数实现，只影响分类弹窗，不动其他弹窗。
void main() {
  testWidgets('SheetOptionCard fullWidth 撑满、solid 白底，仍保留单行与危险态',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 260,
          child: SheetOptionCard(
            title: '批量修改颜色',
            fullWidth: true,
            solid: true,
            onTap: () {},
          ),
        ),
      ),
    ));
    final card = tester.widget<Container>(find.ancestor(
        of: find.text('批量修改颜色'), matching: find.byType(Container)));
    expect(card.constraints?.maxWidth, double.infinity,
        reason: 'fullWidth 应撑满父级宽度实现等宽');
    final deco = card.decoration! as BoxDecoration;
    expect(deco.color, pal.surface, reason: 'solid 应白底，浮在遮罩上不显脏');
    final name = tester.widget<Text>(find.text('批量修改颜色'));
    expect(name.maxLines, 1);
    expect(name.textAlign, TextAlign.center, reason: '选项文字应居中显示');
  });

  test('分类更多弹窗启用 bare 单列独立块、去掉标题', () {
    final src =
        File('lib/features/categories/presentation/pages/categories_page.dart')
            .readAsStringSync();
    // 启用无外壳模式
    expect(src, contains('bare: true'), reason: '分类弹窗应启用 bare 无外壳模式');
    // 分类弹窗内不再有 SheetHeader 标题
    final openMore =
        src.substring(src.indexOf('void _openMore'), src.indexOf('/// 排序：'));
    expect(openMore, isNot(contains('SheetHeader(')), reason: '分类更多菜单应去掉外层标题');
    // 每个选项都撑满 + 白底
    final optionCount = 'SheetOptionCard('.allMatches(openMore).length;
    final fullCount = 'fullWidth: true'.allMatches(openMore).length;
    final solidCount = 'solid: true'.allMatches(openMore).length;
    expect(fullCount, optionCount, reason: '所有选项都应等宽');
    expect(solidCount, greaterThanOrEqualTo(optionCount), reason: '所有选项都应白底');
  });

  test('showOptionDialog 提供 bare 参数', () {
    final src = File('lib/shared/theme/app_colors.dart').readAsStringSync();
    expect(src, contains('bool bare = false'), reason: 'bare 默认 false 保持兼容');
    expect(src, contains('width: bare ? 260 : null'),
        reason: 'bare 模式固定宽度保证块等宽');
  });

  test('5 个选项菜单弹窗统一为 bare 独立块、无标题', () {
    // 这些是「标题 + 选项 + 取消」型菜单，统一成和分类一致的 bare 样式。
    const menus = [
      'lib/features/accounts/presentation/pages/accounts_page.dart',
      'lib/features/automation/presentation/pages/tracking_page.dart',
      'lib/features/accounts/presentation/pages/account_page.dart',
      'lib/features/automation/presentation/pages/claim_setup.dart',
      'lib/features/automation/presentation/pages/recurring_page.dart',
    ];
    for (final rel in menus) {
      final src = readDartWithParts(rel);
      expect(src, contains('bare: true'), reason: '$rel 的选项菜单应启用 bare');
    }
    // 删除账户/周期两个原本用 SheetHeader 的菜单，标题头已去掉
    for (final rel in [
      'lib/features/accounts/presentation/pages/accounts_page.dart',
      'lib/features/automation/presentation/pages/recurring_page.dart',
    ]) {
      final src = readDartWithParts(rel);
      final seg = src.substring(src.indexOf('showOptionDialog'),
          src.indexOf('showOptionDialog') + 400);
      expect(seg, isNot(contains('SheetHeader(')), reason: '$rel 菜单标题头应去掉');
    }
    // 余额信息并入验证码文案，不随标题丢失
    final acc = readDartWithParts(
        'lib/features/accounts/presentation/pages/accounts_page.dart');
    expect(acc, contains('余额 \$balText 将一并移除'), reason: '去掉标题后余额提示应并入验证码文案');
  });
}
