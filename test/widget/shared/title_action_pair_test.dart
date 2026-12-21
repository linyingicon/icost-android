import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

/// 统计页标题行右侧「月度回顾」按钮与全局悬浮头像成对统一：
/// 两者都是 34px 圆形、blueSoft 浅底、2px 白描边、轻阴影，
/// 不再是一个纯色线图标 + 一个深色圆形头像挨着显得突兀。
void main() {
  testWidgets('tabRoundAction 是圆形浅底按钮：34px 圆 + 白描边 + 轻阴影', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: tabRoundAction(Icons.article_outlined, () {}),
        ),
      ),
    ));

    // 找到圆形容器：blueSoft 底 + 2px surface 白边 + 圆形
    final rounds =
        tester.widgetList<Container>(find.byType(Container)).where((c) {
      final d = c.decoration;
      return d is BoxDecoration &&
          d.shape == BoxShape.circle &&
          d.color == pal.blueSoft &&
          d.boxShadow != null &&
          d.boxShadow!.isNotEmpty;
    }).toList();
    expect(rounds, isNotEmpty, reason: '应存在 blueSoft 底 + 阴影的圆形按钮容器');

    final d = rounds.first.decoration as BoxDecoration;
    expect(d.border, isA<Border>());
    final border = d.border as Border;
    expect(border.top.color, pal.surface);
    expect(border.top.width, 2);

    // 图标是柔和的小尺寸线稿，颜色为主题色
    expect(find.byIcon(Icons.article_outlined), findsOneWidget);
    final icon = tester.widget<Icon>(find.byIcon(Icons.article_outlined));
    expect(icon.size, 19);
    expect(icon.color, pal.tint);
  });

  testWidgets('tabRoundAction 可点并支持 tooltip', (tester) async {
    var tapped = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: tabRoundAction(Icons.article_outlined, () => tapped = true,
              tooltip: '月度回顾'),
        ),
      ),
    ));
    expect(find.byTooltip('月度回顾'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.article_outlined));
    expect(tapped, isTrue);
  });

  test('统计页月度回顾按钮改用 tabRoundAction（成对圆钮）', () {
    final s = File('lib/features/analytics/presentation/pages/charts_page.dart')
        .readAsStringSync();
    expect(s, contains('tabRoundAction('));
    expect(s, contains('Icons.article_outlined'));
  });

  test('右上角头像与圆钮阴影规格对齐（roundShadow）', () {
    final shell = File('lib/app/app_shell.dart').readAsStringSync();
    expect(shell, contains('roundShadow: true'));
    final common = File('lib/shared/widgets/common.dart').readAsStringSync();
    expect(common, contains('bool roundShadow = false'));
    expect(common, contains('roundShadow\n                      ? pal.shadow'));
  });
}
