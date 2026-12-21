import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/analytics/presentation/pages/report_card_page.dart';
import 'package:youshu_app/features/dashboard/presentation/pages/review_page.dart';

AppController _controller() {
  final data = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(data));
  return c;
}

Future<void> _boot(WidgetTester t, Widget page) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
  await t.pumpWidget(MaterialApp(home: page));
  await t.pumpAndSettle(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('月度报告卡片渲染结余与分享入口', (tester) async {
    final c = _controller();
    await _boot(tester, ReportCardPage(controller: c, month: '2026-11'));

    expect(find.text('有数 月度报告'), findsOneWidget);
    expect(find.text('本期结余'), findsOneWidget);
    expect(find.text('分享图片'), findsOneWidget);
    expect(find.text('复制文字摘要'), findsOneWidget);
  });

  testWidgets('回顾页按月提供生成分享卡片入口', (tester) async {
    final c = _controller();
    await _boot(tester, ReviewPage(controller: c));

    expect(find.text('生成分享卡片'), findsOneWidget);
    expect(find.text('复制摘要'), findsOneWidget);
  });
}
