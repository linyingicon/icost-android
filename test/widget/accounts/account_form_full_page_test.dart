import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/app/app_shell.dart';
import 'package:youshu_app/shared/widgets/common.dart';

AppController _controller() {
  final d = jsonDecode(File('test/fixtures/state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() => tester.view.reset());
}

Future<void> _openAddForm(WidgetTester tester, AppController c) async {
  await tester
      .pumpWidget(MaterialApp(home: AppShell(controller: c, initialIndex: 1)));
  await tester.pumpAndSettle(const Duration(milliseconds: 300));
  await tester.tap(find.byKey(const Key('assets-add')));
  await tester.pumpAndSettle(const Duration(milliseconds: 400));
  await tester.tap(find.text('现金钱包'));
  await tester.pumpAndSettle(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('新增账户：选完类型后进入全页表单，不再是底部弹窗', (tester) async {
    await _size(tester);
    final c = _controller();
    await _openAddForm(tester, c);

    expect(find.text('添加账户'), findsOneWidget);
    expect(find.byType(IcosPage), findsWidgets);
    // 弹窗标题栏才有「取消」；全页是返回箭头 + 右上角保存。
    expect(find.text('取消'), findsNothing);
    expect(find.byType(BottomSheet), findsNothing);

    final title = tester.getTopLeft(find.text('添加账户'));
    expect(title.dy, lessThan(60), reason: '标题应在顶部标题栏');
    final save = tester.getTopLeft(find.text('保存'));
    expect(save.dx, greaterThan(240), reason: '保存应在右上角');
  });

  testWidgets('新增账户：表单页点返回回到「选择类型」页，而不是退出到主界面', (tester) async {
    await _size(tester);
    final c = _controller();
    await tester.pumpWidget(
        MaterialApp(home: AppShell(controller: c, initialIndex: 1)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('assets-add')));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    // 选择类型页
    expect(find.text('选择类型'), findsOneWidget);
    // 选一个无需二级银行/品牌页、直接进表单的类型
    await tester.tap(find.text('现金钱包').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(find.text('添加账户'), findsOneWidget);

    // 点表单页左上角返回箭头（IcosPage 的 chevron_left）
    await tester.tap(find.byIcon(Icons.chevron_left).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 500));

    // 关键：应退回「选择类型」页，而不是直接回到资产主界面
    expect(find.text('选择类型'), findsOneWidget,
        reason: '表单页返回应回到选择类型页，而不是退出整个添加流程');
    expect(find.text('添加账户'), findsNothing);
  });

  testWidgets('编辑账户：同样进入全页表单，可返回并保存', (tester) async {
    await _size(tester);
    final c = _controller();
    await tester.pumpWidget(
        MaterialApp(home: AppShell(controller: c, initialIndex: 1)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.text('招商银行').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.text('编辑账户信息'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    expect(find.text('编辑账户'), findsOneWidget);
    expect(find.text('取消'), findsNothing);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(IcosPage), findsWidgets);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    expect(find.text('账户详情'), findsOneWidget);
  });
}
