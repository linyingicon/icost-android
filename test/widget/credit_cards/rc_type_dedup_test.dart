import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  testWidgets('选择类型：积分账户只有一个 Reward+，无重复的汇丰 Reward+', (tester) async {
    // 视口拉高到足够大，让所有分组（含积分区）都进入 ListView 渲染范围
    tester.view.physicalSize = const Size(390, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(() => tester.view.reset());

    await tester.pumpWidget(
        MaterialApp(home: AccountsPage(controller: _c(), openForm: true)));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));

    expect(find.text('选择类型'), findsOneWidget);
    expect(find.text('资金账户'), findsOneWidget);
    // 列表懒加载，逐次上滑直到积分区出现
    for (int i = 0; i < 12 && find.text('积分账户').evaluate().isEmpty; i++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -600));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
    }
    expect(find.text('积分账户'), findsOneWidget, reason: '应能滚动到积分账户分组');
    expect(find.text('Reward+'), findsOneWidget, reason: '积分账户应只保留一个 Reward+');
    expect(find.text('汇丰 Reward+'), findsNothing,
        reason: '重复的汇丰 Reward+ 选项应已删除');
  });
}
