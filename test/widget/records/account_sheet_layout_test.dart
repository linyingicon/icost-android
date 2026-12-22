import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/accounts/presentation/widgets/account_picker.dart';
import 'package:youshu_app/features/records/presentation/pages/record_detail_page.dart';

AppController _controller() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _openTransferAccountSheet(WidgetTester tester) async {
  final c = _controller();
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
      MaterialApp(home: RecordDetailPage(controller: c, recordId: 'r006')));
  await tester.pumpAndSettle(const Duration(milliseconds: 200));
  await tester.tap(find.text('账户'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('转账账户弹层：出账/入账上下两行显示，不截断不显示前缀',
      (tester) async {
    await _openTransferAccountSheet(tester);

    expect(find.text('选择账户'), findsOneWidget);
    expect(find.text('出账'), findsOneWidget);
    expect(find.text('入账'), findsOneWidget);
    expect(find.textContaining('出账：'), findsNothing);
    expect(find.textContaining('入账：'), findsNothing);
    expect(find.text('招商银行'), findsWidgets);
    expect(find.text('汇丰香港'), findsWidgets);
    expect(find.byType(AccountPickTile), findsWidgets);
    expect(tester.takeException(), isNull, reason: '390px 下不应溢出');
  });

  testWidgets('转账账户弹层：切换出账/入账并点选账户后完成仍可用',
      (tester) async {
    await _openTransferAccountSheet(tester);

    final done = find.widgetWithText(TextButton, '完成');
    expect(done, findsOneWidget);
    expect(tester.widget<TextButton>(done).onPressed, isNotNull,
        reason: 'r006 已同时有出账和入账账户，完成应可用');

    await tester.tap(find.text('入账'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AccountPickTile, '支付宝'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextButton>(done).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('转账账户弹层：出账与入账选成同一账户时完成禁用',
      (tester) async {
    await _openTransferAccountSheet(tester);

    // 当前出账=招商银行、入账=汇丰香港；把入账改为招商银行
    await tester.tap(find.text('入账'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AccountPickTile, '招商银行').last);
    await tester.pumpAndSettle();

    final done = find.widgetWithText(TextButton, '完成');
    expect(tester.widget<TextButton>(done).onPressed, isNull,
        reason: '出账与入账相同不应允许完成');
  });
}
