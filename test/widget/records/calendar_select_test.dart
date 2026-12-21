import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('收支日历：点日期后列出当天账单和当日收支合计', (tester) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final c = _c();
    final s = c.store!;
    final acc = s.state.accounts.firstWhere((a) => a.type == 'fund');
    final now = DateTime.now();
    final month = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    s.addRecord({
      'type': 'expense',
      'amount': 88,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': acc.id,
      'date': '$month-15T12:00',
      'note': '日历测试账单',
    });
    // 另一天的账单：用于验证选中 15 号后，其它日期的金额仍然显示
    s.addRecord({
      'type': 'income',
      'amount': 200,
      'currency': 'CNY',
      'catId': 'salary',
      'accountId': acc.id,
      'date': '$month-20T09:00',
      'note': '日历测试收入',
    });

    await tester.pumpWidget(MaterialApp(home: BillsPage(controller: c)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('收支日历').first);
    await tester.pumpAndSettle();

    // 日历格子里应直接显示当天收支金额
    expect(find.text('-88'), findsOneWidget, reason: '有账单的日期应显示支出金额');
    expect(find.text('+200'), findsOneWidget, reason: '有账单的日期应显示收入金额');

    // 点日历里的 15 日
    await tester.tap(find.text('15').first);
    await tester.pumpAndSettle();

    // 下方出现当天账单与当日支出合计
    expect(find.text('日历测试账单'), findsOneWidget);
    expect(find.textContaining('支出:'), findsWidgets);

    // 回归：选中某天后，日历里其它日期的金额不能被清空
    expect(find.text('+200'), findsOneWidget, reason: '选中 15 号后 20 号的收入金额仍应显示');
  });

  testWidgets('关闭日历后清除选中日期：不残留筛选条，列表恢复整月账单', (tester) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final c = _c();
    final s = c.store!;
    final acc = s.state.accounts.firstWhere((a) => a.type == 'fund');
    final now = DateTime.now();
    final month = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    s.addRecord({
      'type': 'expense',
      'amount': 88,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': acc.id,
      'date': '$month-15T12:00',
      'note': '日历测试账单A',
    });
    s.addRecord({
      'type': 'income',
      'amount': 200,
      'currency': 'CNY',
      'catId': 'salary',
      'accountId': acc.id,
      'date': '$month-20T09:00',
      'note': '日历测试账单B',
    });

    await tester.pumpWidget(MaterialApp(home: BillsPage(controller: c)));
    await tester.pumpAndSettle();

    // 打开日历并选中 15 号
    await tester.tap(find.text('收支日历').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('15').first);
    await tester.pumpAndSettle();

    // 选中日期后出现筛选条
    expect(find.textContaining('清除'), findsWidgets,
        reason: '选中日期后应出现「xx-xx 清除 / 清除全部」筛选条');

    // 再次点击关闭日历
    await tester.tap(find.text('收支日历').first);
    await tester.pumpAndSettle();

    // 关键回归：关闭日历后筛选条必须消失，不能残留
    expect(find.textContaining('清除'), findsNothing,
        reason: '关闭日历后不应残留选中日期的筛选条');
    // 且列表恢复为整月：两天账单都在
    expect(find.text('日历测试账单A'), findsOneWidget);
    expect(find.text('日历测试账单B'), findsOneWidget);
  });
}
