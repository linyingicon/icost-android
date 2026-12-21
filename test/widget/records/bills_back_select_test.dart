import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';
import 'package:youshu_app/shared/widgets/lists/swipe_actions.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  testWidgets('账单多选时返回手势只退出多选，不退出页面', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _c();
    await tester.pumpWidget(MaterialApp(home: BillsPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    // 样例数据在 11 月，先回到上一个月
    await tester.tap(find.byIcon(Icons.chevron_left).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.longPress(find.byType(SwipeActions).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.textContaining('已选'), findsOneWidget);

    // 模拟全面屏返回手势
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.textContaining('已选'), findsNothing);
    expect(find.byType(BillsPage), findsOneWidget);
  });
}
