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

Future<void> _boot(WidgetTester t, AppController c, {int tab = 0}) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
  await t.pumpWidget(
      MaterialApp(home: AppShell(controller: c, initialIndex: tab)));
  await t.pump(const Duration(milliseconds: 220));
}

void main() {
  testWidgets('关闭图表页后底部隐藏图表标签', (tester) async {
    final c = _controller();
    c.store!.state.settings.raw['statsEnabled'] = false;
    await _boot(tester, c);
    expect(tester.takeException(), isNull);
    expect(find.text('图表'), findsNothing);
    expect(find.text('账单'), findsWidgets);
    expect(find.text('存钱'), findsWidgets);
  });

  testWidgets('图表页开启时标签存在', (tester) async {
    final c = _controller();
    await _boot(tester, c);
    expect(find.text('图表'), findsWidgets);
  });

  testWidgets('关闭分类占比卡片后图表页不渲染该卡', (tester) async {
    final c = _controller();
    c.store!.state.settings.chartCards['cat'] = false;
    await _boot(tester, c, tab: 3);
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    expect(find.text('分类占比'), findsNothing);
    expect(find.text('本期结余'), findsOneWidget);
  });

  testWidgets('净资产快照写入 netDaily', (tester) async {
    final c = _controller();
    final before = c.store!.state.settings.netDaily.length;
    c.commit();
    expect(
        c.store!.state.settings.netDaily.length, greaterThanOrEqualTo(before));
    expect(
        c.store!.state.settings.netDaily.values.every((v) => v is num), isTrue);
  });
}
