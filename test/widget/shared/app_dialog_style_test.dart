import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

void main() {
  testWidgets('askConfirm 使用统一 AppDialog，按钮为通栏文字按钮且保留危险色语义', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => askConfirm(
              context,
              '删除这笔账单？',
              '删除后不可恢复；账户余额同步还原。',
              okText: '删除',
            ),
            child: const Text('go'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 走的是统一组件而非原生 AlertDialog
    expect(find.byType(AppDialog), findsOneWidget,
        reason: 'askConfirm 应使用统一 AppDialog');
    expect(find.byType(AlertDialog), findsNothing,
        reason: '不应再出现原生 AlertDialog');

    // 标题与正文
    expect(find.text('删除这笔账单？'), findsOneWidget);
    expect(find.text('删除后不可恢复；账户余额同步还原。'), findsOneWidget);

    // 两个按钮仍是 TextButton（兼容既有测试通过 widgetWithText(TextButton,..) 查找）
    final cancel = find.widgetWithText(TextButton, '取消');
    final ok = find.widgetWithText(TextButton, '删除');
    expect(cancel, findsOneWidget);
    expect(ok, findsOneWidget);

    // 按钮为实心（有 backgroundColor）：取消=灰底、删除=红底
    final cancelStyle = tester.widget<TextButton>(cancel).style;
    final okStyle = tester.widget<TextButton>(ok).style;
    expect(cancelStyle?.backgroundColor?.resolve({}), pal.surfaceAlt,
        reason: '取消按钮应为表面灰底');
    expect(okStyle?.backgroundColor?.resolve({}), pal.redSoft,
        reason: '危险确认按钮应为红色浅底');
  });

  testWidgets('AppDialog 带图标时渲染徽标，标题文字与按钮结构仍可查找', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showAppDialog<String>(
              context: context,
              builder: (ctx) => AppDialog(
                title: const Text('新建愿望'),
                icon: Icons.card_giftcard_rounded,
                input: true,
                content: const TextField(),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('取消')),
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, 'ok'),
                      child: const Text('保存')),
                ],
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 标题文字仍可被查找（改造后用 _labelOf 提取文字重建）
    expect(find.text('新建愿望'), findsOneWidget);
    // 图标徽标渲染
    expect(find.byIcon(Icons.card_giftcard_rounded), findsOneWidget);
    // 按钮仍为 TextButton，且语义色未变
    expect(find.widgetWithText(TextButton, '取消'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '保存'), findsOneWidget);
    final save =
        tester.widget<TextButton>(find.widgetWithText(TextButton, '保存'));
    expect(save.style?.backgroundColor?.resolve({}), pal.tint,
        reason: '主按钮仍为主色实心');
  });

  testWidgets('askText 使用统一 AppDialog，输入框与保存按钮样式统一', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => askText(context, '备注', '旧值'),
            child: const Text('edit'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('edit'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.byType(AppDialog), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.widgetWithText(TextButton, '保存'), findsOneWidget);
  });
}
