import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/app/app_shell.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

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

/// 打开账户详情并点「更多」。
Future<void> _openMore(WidgetTester tester) async {
  await tester.tap(find.text('招商银行').first);
  await tester.pumpAndSettle(const Duration(milliseconds: 400));
  await tester.tap(find.text('更多'));
  await tester.pumpAndSettle(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('账户详情「更多」是居中弹框，不是底部弹层', (tester) async {
    await _size(tester);
    final c = _controller();
    await tester.pumpWidget(
        MaterialApp(home: AppShell(controller: c, initialIndex: 1)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await _openMore(tester);

    // 选项与取消按钮都在；不再出现底部弹层专属的标题与卡片外壳。
    expect(find.text('编辑账户信息'), findsOneWidget);
    expect(find.text('隐藏账户'), findsOneWidget);
    expect(find.text('删除账户'), findsOneWidget);
    expect(find.text('归档账户'), findsOneWidget, reason: '账户归档是后加的选项，应仍在更多弹框内');
    expect(find.text('账户操作'), findsNothing, reason: '中弹框不再显示底部弹层标题');
    expect(find.byType(BottomSheet), findsNothing, reason: '不应再是底部弹层');
    expect(find.byType(SheetOptionCard), findsNWidgets(4));
    expect(find.byType(SheetCancelButton), findsOneWidget);

    // 居中：第一个选项的垂直中心靠近屏幕中部，而非贴底。
    final center = tester.getCenter(find.text('编辑账户信息'));
    expect(center.dy, greaterThan(200), reason: '选项应在屏幕中部');
    expect(center.dy, lessThan(644), reason: '选项不应贴底');
  });

  testWidgets('账户详情「更多」的隐藏账户选项仍生效', (tester) async {
    await _size(tester);
    final c = _controller();
    await tester.pumpWidget(
        MaterialApp(home: AppShell(controller: c, initialIndex: 1)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final acc = c.store!.state.accounts.firstWhere((a) => a.name == '招商银行');
    expect(acc.hidden, isFalse);

    await _openMore(tester);
    await tester.tap(find.text('隐藏账户'));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));

    final updated = c.store!.state.accounts.firstWhere((a) => a.id == acc.id);
    expect(updated.hidden, isTrue, reason: '点隐藏账户后应写入隐藏状态');
    expect(find.byType(SheetOptionCard), findsNothing, reason: '操作后弹框应关闭');
  });

  testWidgets('账户详情「更多」的取消可关闭弹框', (tester) async {
    await _size(tester);
    final c = _controller();
    await tester.pumpWidget(
        MaterialApp(home: AppShell(controller: c, initialIndex: 1)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await _openMore(tester);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(find.byType(SheetOptionCard), findsNothing, reason: '取消应关闭弹框');
    expect(find.text('账户详情'), findsOneWidget);
  });
}
