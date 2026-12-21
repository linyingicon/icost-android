import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:youshu_app/shared/theme/app_colors.dart';
import '../../source_reader.dart';

/// 精致卡片化底部弹层：通用选项卡 / 标题头 / 取消按钮统一外观，
/// 且全 App 底部弹层圆角、遮罩由主题统一，杜绝各页面各写一套。
void main() {
  testWidgets('SheetOptionCard 只显示名字、无图标、强制单行并响应点击', (tester) async {
    var tapped = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SheetOptionCard(
          icon: Icons.delete_outline,
          title: '删除账户',
          subtitle: '不可恢复',
          onTap: () => tapped = true,
        ),
      ),
    ));
    expect(find.text('删除账户'), findsOneWidget);
    // 用户反馈：选项只留名字——图标、副标题说明都不再渲染。
    expect(find.text('不可恢复'), findsNothing);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    // 名字强制单行不换行，超长省略。
    final name = tester.widget<Text>(find.text('删除账户'));
    expect(name.maxLines, 1);
    expect(name.overflow, TextOverflow.ellipsis);
    await tester.tap(find.text('删除账户'));
    expect(tapped, isTrue);
  });

  testWidgets('SheetOptionCard 危险态名字为红色', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SheetOptionCard(
          icon: Icons.delete_outline,
          title: '一起删除',
          subtitle: '不可恢复',
          danger: true,
          onTap: () {},
        ),
      ),
    ));
    final title = tester.widget<Text>(find.text('一起删除'));
    expect(title.style?.color, pal.red);
  });

  testWidgets('SheetHeader 与 SheetCancelButton 正常渲染', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            SheetHeader(
              icon: Icons.delete_outline,
              title: '删除账户',
              subtitle: '有 3 笔账单',
              danger: true,
            ),
            SheetCancelButton(onTap: () {}),
          ],
        ),
      ),
    ));
    expect(find.text('删除账户'), findsOneWidget);
    expect(find.text('有 3 笔账单'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
  });

  test('操作菜单弹窗改用居中对话框 showOptionDialog', () {
    final pal = File('lib/shared/theme/app_colors.dart').readAsStringSync();
    expect(pal, contains('Future<T?> showOptionDialog<T>'),
        reason: '应提供通用居中对话框组件');
    expect(pal, contains('showGeneralDialog<T>'),
        reason: '居中对话框应基于 showGeneralDialog 实现');
    expect(pal, contains('removeTop: true'),
        reason: '应抹掉 SafeArea 带入的系统安全区，避免卡片内多余留白');
    // 这批「标题 + 选项卡 + 取消」操作菜单必须用居中对话框
    for (final rel in [
      'lib/features/accounts/presentation/pages/accounts_page.dart',
      'lib/features/automation/presentation/pages/tracking_page.dart',
      'lib/features/accounts/presentation/pages/account_page.dart',
      'lib/features/automation/presentation/pages/claim_setup.dart',
      'lib/features/automation/presentation/pages/recurring_page.dart',
      'lib/features/categories/presentation/pages/categories_page.dart',
    ]) {
      expect(readDartWithParts(rel), contains('showOptionDialog'),
          reason: '$rel 的操作菜单应改用居中对话框');
    }
  });

  test('底部弹层主题统一精致圆角与遮罩', () {
    final src = File('lib/shared/theme/app_colors.dart').readAsStringSync();
    expect(src, contains('Radius.circular(30)'), reason: '底部弹层顶部大圆角应统一为 30');
    expect(src, contains('alpha: 0.42'), reason: '遮罩应统一加深以聚焦弹层');
    // 不应再有页面各自传小圆角 shape（showAppSheet 调用处）
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final text = f.readAsStringSync().split('\n');
      for (var i = 0; i < text.length; i++) {
        if (text[i].contains('showAppSheet')) {
          final seg = text.sublist(i, (i + 8).clamp(0, text.length)).join('\n');
          expect(seg, isNot(contains('shape:')),
              reason: '${f.path}:${i + 1} 不应给 showAppSheet 传自定义 shape');
        }
      }
    }
  });
}
