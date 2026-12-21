import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/theme/app_theme.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';

void main() {
  setUp(() => pal = kLight);

  testWidgets('导航箭头 / 关闭按钮 / 页面操作热区至少 44×44', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              navArrow(Icons.chevron_left, () {}),
              closeButton(() {}),
              pageAction(icon: Icons.add, onTap: () {}),
              tabRoundAction(Icons.add, () {}),
            ],
          ),
        ),
      ),
    ));

    final targets = tester
        .widgetList<SizedBox>(find.byType(SizedBox))
        .where((w) => w.width == kMinTapTarget && w.height == kMinTapTarget);
    expect(targets.length, greaterThanOrEqualTo(3));
  });

  testWidgets('Pressable 开启防抖后连续点击只触发一次', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: Pressable(
          debounce: true,
          onTap: () => taps++,
          child: const SizedBox(width: 120, height: 120),
        ),
      ),
    ));
    await tester.tap(find.byType(Pressable));
    await tester.tap(find.byType(Pressable));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('普通 Pressable 不防抖，保留导航连续点击手感', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: Pressable(
          onTap: () => taps++,
          child: const SizedBox(width: 120, height: 120),
        ),
      ),
    ));
    await tester.tap(find.byType(Pressable));
    await tester.tap(find.byType(Pressable));
    await tester.pump();
    expect(taps, 2);
  });

  testWidgets('防重复提交按钮可显式启用且仍可查找 TextButton', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: DebouncedTextButton(
          onPressed: () => taps++,
          style: TextButton.styleFrom(),
          child: const Text('保存'),
        ),
      ),
    ));
    expect(find.byType(TextButton), findsOneWidget);
    await tester.tap(find.byType(TextButton));
    await tester.tap(find.byType(TextButton));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('三态视图覆盖加载 / 空 / 错误', (tester) async {
    for (final entry in {
      AppViewState.loading: '正在载入账本…',
      AppViewState.empty: '暂无账单',
      AppViewState.error: '加载失败，请重试',
    }.entries) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: appStateView(state: entry.key, message: entry.value),
          ),
        ),
      ));
      expect(find.text(entry.value), findsOneWidget);
    }
  });

  testWidgets('错误态提供重试按钮', (tester) async {
    var retried = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: appStateView(
            state: AppViewState.error,
            message: '加载失败，请重试',
            onRetry: () => retried = true,
          ),
        ),
      ),
    ));
    await tester.tap(find.text('重试'));
    expect(retried, isTrue);
  });

  testWidgets('选项过多的居中弹层可滚动，不被小屏截断', (tester) async {
    await tester
        .pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
    final ctx = tester.element(find.byType(Scaffold));
    showOptionDialog<int>(
      context: ctx,
      builder: (_) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 40; i++)
            SheetOptionCard(title: '选项 $i', onTap: () {}),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SingleChildScrollView), findsWidgets);
    expect(find.text('选项 0'), findsOneWidget);

    final dialogCtx = tester.element(find.text('选项 0'));
    Navigator.of(dialogCtx).pop();
    await tester.pumpAndSettle();
  });
}
