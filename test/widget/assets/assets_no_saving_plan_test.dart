import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/assets/presentation/pages/assets_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  testWidgets('资产页不再显示「存钱计划」分组（即使示例数据里有计划）', (tester) async {
    _size(tester);
    final c = _c();
    // 确认示例数据里确实有存钱计划，测试才有意义
    expect(c.store!.state.savingPlans.isNotEmpty, isTrue,
        reason: '示例数据应含存钱计划，才能验证资产页已移除该分组');

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: AssetsPage(controller: c))),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('存钱计划'), findsNothing, reason: '资产页不应再出现「存钱计划」分组标题');
  });
}
