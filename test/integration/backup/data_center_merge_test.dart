import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/import_export/presentation/pages/data_center_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

Future<void> _mount(WidgetTester t, AppController c) async {
  await t.pumpWidget(
      MaterialApp(home: Scaffold(body: DataCenterPage(controller: c))));
  await t.pumpAndSettle(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('导入导出中心：重复入口已收拢，主列表只保留五项', (tester) async {
    await _size(tester);
    await _mount(tester, _c());

    for (final label in [
      '导入账单文件',
      '导入 / 恢复备份',
      '导出数据',
      '同步历史数据到最新规则',
      '重置为示例数据',
    ]) {
      expect(find.text(label), findsOneWidget, reason: '应保留入口：$label');
    }
    // 重复 / 相似入口不再单独占一行
    for (final label in [
      '导入 JSON 备份',
      '合并导入 JSON（跨设备）',
      '恢复本地备份',
      '导出 CSV 账单',
      '导出 JSON 备份',
      '复制 JSON 到剪贴板',
      '危险操作',
    ]) {
      expect(find.text(label), findsNothing, reason: '应已合并：$label');
    }
  });

  testWidgets('导入 / 恢复菜单仍保留覆盖、合并、本地备份三种能力', (tester) async {
    await _size(tester);
    await _mount(tester, _c());

    await tester.tap(find.text('导入 / 恢复备份'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    for (final label in [
      '粘贴 JSON · 覆盖当前数据',
      '粘贴 JSON · 合并到当前数据',
      '恢复本地 .bak 备份',
    ]) {
      expect(find.text(label), findsOneWidget, reason: '导入能力不能丢：$label');
    }
  });

  testWidgets('导出菜单同时提供 CSV 与 JSON，JSON 仍含剪贴板', (tester) async {
    await _size(tester);
    await _mount(tester, _c());

    await tester.tap(find.text('导出数据'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('CSV 账单 · Excel 可直接打开'), findsOneWidget);
    expect(find.text('JSON 完整备份 · 保存并复制'), findsOneWidget);
  });
}
