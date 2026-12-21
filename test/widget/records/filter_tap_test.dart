import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/app/app_shell.dart';

AppController _controller() {
  final data = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(data));
  return c;
}

Future<void> _boot(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
  await t.pumpWidget(MaterialApp(home: AppShell(controller: _controller())));
  await t.pumpAndSettle(const Duration(milliseconds: 200));
}

/// 读取某个筛选胶囊的边框色（选中=tint，未选中=separator）
Color _chipColor(WidgetTester t, String label) {
  final text = find.text(label).last; // 弹层里的那个
  final container =
      find.ancestor(of: text, matching: find.byType(Container)).first;
  final deco = t.widget<Container>(container).decoration as BoxDecoration;
  return (deco.border! as Border).top.color;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('筛选账单：点选「支出」后弹层内即时高亮', (tester) async {
    await _boot(tester);
    await tester.tap(find.text('筛选'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    expect(find.text('筛选账单'), findsOneWidget);
    final before = _chipColor(tester, '支出');
    // 点弹层里的「支出」
    await tester.tap(find.text('支出').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    final after = _chipColor(tester, '支出');

    expect(after, isNot(before), reason: '点「支出」后高亮色应改变（弹层需自行重建）');
    expect(tester.takeException(), isNull);
  });

  testWidgets('筛选账单：点选账户即时高亮、完成关闭', (tester) async {
    await _boot(tester);
    await tester.tap(find.text('筛选'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    // 选一个具体账户
    final accText = find.text('支付宝').last;
    expect(accText, findsOneWidget, reason: '账户列表应含支付宝');
    final before = _chipColor(tester, '支付宝');
    await tester.tap(accText);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    final after = _chipColor(tester, '支付宝');
    expect(after, isNot(before), reason: '点账户后高亮色应改变');

    // 完成按钮关闭弹层
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.text('筛选账单'), findsNothing, reason: '点完成后应关闭弹层');
    expect(tester.takeException(), isNull);
  });

  testWidgets('筛选账单：清除按钮即时清空并关闭', (tester) async {
    await _boot(tester);
    await tester.tap(find.text('筛选'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    await tester.tap(find.text('筛选'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    await tester.tap(find.text('支出').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 150));
    await tester.tap(find.text('清除'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.text('筛选账单'), findsNothing, reason: '清除后应关闭弹层');
    expect(tester.takeException(), isNull);
  });
}
