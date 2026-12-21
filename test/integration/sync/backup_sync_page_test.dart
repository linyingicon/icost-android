import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/backup_sync_page.dart';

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

void main() {
  testWidgets('备份与同步页：三分段齐全，默认本地备份', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: BackupSyncPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('本地备份'), findsOneWidget);
    expect(find.text('WebDAV'), findsOneWidget);
    expect(find.text('云同步'), findsOneWidget);
    // 默认落地本地备份：显示本地备份的说明与开关
    expect(find.textContaining('每次保存自动留一份'), findsOneWidget);
    expect(find.text('自动备份'), findsOneWidget);
  });

  testWidgets('备份与同步页：切到 WebDAV 显示配置，切到云同步显示账号入口', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: BackupSyncPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.text('WebDAV'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('服务器地址'), findsOneWidget);

    await tester.tap(find.text('云同步'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.textContaining('登录'), findsWidgets);
    // 云同步分段不再显示 WebDAV 的表单
    expect(find.text('服务器地址'), findsNothing);
  });

  testWidgets('深链 initialTab=webdav 落到 WebDAV 分段', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: BackupSyncPage(controller: c, initialTab: 'webdav'))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('服务器地址'), findsOneWidget);
  });

  testWidgets('深链 initialTab=local 落到本地备份分段', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: BackupSyncPage(controller: c, initialTab: 'local'))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.textContaining('每次保存自动留一份'), findsOneWidget);
    expect(find.text('自动备份'), findsOneWidget);
  });

  testWidgets('备份与同步页：三分段均无布局溢出', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: BackupSyncPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    for (final label in ['WebDAV', '云同步', '本地备份']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
    }
    final overflows = <String>[];
    while (true) {
      final e = tester.takeException();
      if (e == null) break;
      final s = e.toString();
      if (s.contains('overflowed by') || s.contains('RenderFlex')) {
        overflows.add(s.split('\n').first);
      }
    }
    expect(overflows, isEmpty, reason: '三分段不应有布局溢出：$overflows');
  });
}
