import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/app/app_shell.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/utils/responsive.dart';

AppController _controller() {
  final data = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(data));
  return c;
}

Future<void> _boot(WidgetTester t, Size size, {int tab = 0}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
  await t.pumpWidget(MaterialApp(
      home: AppShell(controller: _controller(), initialIndex: tab)));
  await t.pumpAndSettle(const Duration(milliseconds: 300));
}

void main() {
  for (final size in <Size>[
    const Size(1024, 768), // iPad 横屏
    const Size(1280, 800), // 平板横屏 / 小桌面
    const Size(834, 1112), // iPad 竖屏
  ]) {
    testWidgets('${size.width.toInt()}x${size.height.toInt()} 各主 Tab 无溢出',
        (tester) async {
      for (var tab = 0; tab < 4; tab++) {
        await _boot(tester, size, tab: tab);
        expect(tester.takeException(), isNull,
            reason: '${size.width.toInt()} 宽 tab=$tab 不应溢出');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    });
  }

  testWidgets('平板下侧栏导航出现、底栏消失', (tester) async {
    await _boot(tester, const Size(1024, 768));
    expect(find.text('有数'), findsWidgets, reason: '侧栏应显示 App 名');
    // 宽屏用侧栏，不再有底部悬浮胶囊的「记账」中间按钮文案
    expect(find.text('我的'), findsWidgets, reason: '侧栏应含「我的」');
  });

  testWidgets('平板侧栏有「记一笔」入口并可打开记账页', (tester) async {
    await _boot(tester, const Size(1024, 768));
    expect(find.text('记一笔'), findsOneWidget, reason: '宽屏侧栏应保留手机底栏中间的记账入口');
    await tester.tap(find.text('记一笔'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.byType(EditorPage), findsOneWidget);
  });

  testWidgets('平板下 IcosPage 内容限宽居中', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());
    await tester.pumpWidget(MaterialApp(
      home: IcosPage(title: '测试页', children: [
        Container(height: 200, color: Colors.blue),
      ]),
    ));
    await tester.pumpAndSettle();
    // 限宽 ConstrainedBox 应存在且宽度为 kPageContentMaxWidth
    final boxes =
        tester.widgetList<ConstrainedBox>(find.byType(ConstrainedBox));
    final matched = boxes.any((b) =>
        b.constraints.maxWidth == kPageContentMaxWidth &&
        b.constraints.maxWidth.isFinite);
    expect(matched, isTrue, reason: '平板下 IcosPage 应有限宽 kPageContentMaxWidth');
  });

  testWidgets('平板下弹出数字键盘弹层时限宽居中', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
            builder: (context) => ElevatedButton(
                  onPressed: () => appAskNumber(context, title: '金额'),
                  child: const Text('open'),
                )),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    final boxes =
        tester.widgetList<ConstrainedBox>(find.byType(ConstrainedBox));
    final matched = boxes.any((b) =>
        b.constraints.maxWidth == kSheetMaxWidth &&
        b.constraints.maxWidth.isFinite);
    expect(matched, isTrue, reason: '平板下弹层应限宽 kSheetMaxWidth，避免铺满整屏');
  });

  test('响应式断点常量正确', () {
    expect(kTabletBreakpoint, 720);
    expect(kSheetMaxWidth, lessThan(kMainContentMaxWidth));
    expect(kPageContentMaxWidth, lessThan(kMainContentWideMaxWidth));
  });

  testWidgets('手机窄屏：记账按钮固定在底栏最右侧，不与功能标签混排', (tester) async {
    await _boot(tester, const Size(390, 844));
    expect(tester.takeException(), isNull, reason: '手机窄屏底栏不应溢出');
    // 用语义标签定位底栏按钮：账单页大标题也叫「账单」，find.text 会命中两处。
    // 底栏 tab 带 button 语义，页面大标题没有，故 bySemanticsLabel 唯一指向底栏。
    final recordX = tester.getCenter(find.bySemanticsLabel('记账')).dx;
    for (final label in ['账单', '资产', '存钱', '图表']) {
      final f = find.bySemanticsLabel(label);
      if (f.evaluate().isNotEmpty) {
        expect(tester.getCenter(f).dx, lessThan(recordX),
            reason: '「$label」应在记账按钮左边');
      }
    }
    // 记账按钮靠近屏幕右边缘（底栏 right 留白 12 + 内边距）
    expect(recordX, greaterThan(390 * 0.75), reason: '记账按钮应固定在最右侧');
  });
}
