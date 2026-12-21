import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/assets/presentation/pages/assets_page.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/features/accounts/presentation/pages/hidden_accounts_page.dart';
import 'package:youshu_app/shared/widgets/lists/swipe_actions.dart';

AppController _controller() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void _size(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() => tester.view.reset());
}

void main() {
  testWidgets('资产页左滑编辑账户：进全页表单，无弹窗', (tester) async {
    _size(tester);
    final c = _controller();
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AssetsPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final rowTxt = find.text('招商银行').first;
    final row = find.ancestor(of: rowTxt, matching: find.byType(SwipeActions));
    await tester.drag(row, const Offset(-180, 0));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    await tester.tap(find.descendant(of: row, matching: find.text('编辑')));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    expect(find.text('编辑账户'), findsOneWidget);
    expect(find.byType(IcosPage), findsWidgets);
    expect(find.byType(BottomSheet), findsNothing, reason: '不应是底部弹窗');
    expect(find.text('取消'), findsNothing, reason: '全页用返回箭头而非取消');

    final title = tester.getTopLeft(find.text('编辑账户'));
    expect(title.dy, lessThan(60), reason: '标题应在顶部标题栏');
    final save = tester.getTopLeft(find.text('保存'));
    expect(save.dx, greaterThan(240), reason: '保存应在右上角');
  });

  testWidgets('隐藏账户页编辑账户：进全页表单，可保存返回', (tester) async {
    _size(tester);
    final c = _controller();
    // 样例中已有隐藏账户 hiddenacc
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: HiddenAccountsPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('已隐藏资产'), findsOneWidget);
    final editBtns = find.widgetWithText(OutlinedButton, '编辑');
    expect(editBtns, findsWidgets);
    await tester.tap(editBtns.first);
    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    expect(find.text('编辑账户'), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing, reason: '不应是底部弹窗');
    expect(find.byType(IcosPage), findsWidgets);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    expect(find.text('已隐藏资产'), findsOneWidget, reason: '保存后应返回隐藏账户页');
  });
}
