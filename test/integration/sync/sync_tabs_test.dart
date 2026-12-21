import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/sync_page.dart';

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
  testWidgets('同步页：默认显示 WebDAV，可切到实时同步（CloudBase）', (tester) async {
    await _size(tester);
    final c = _c();
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: SyncPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 两个通道 tab 都在
    expect(find.text('WebDAV'), findsOneWidget);
    expect(find.text('实时同步'), findsOneWidget);
    // 默认 WebDAV：显示服务器地址
    expect(find.text('服务器地址'), findsOneWidget);
    expect(find.textContaining('环境 ID'), findsNothing);

    // 切到实时同步
    await tester.tap(find.text('实时同步'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('尚未登录'), findsOneWidget);
    expect(find.text('去账号中心登录'), findsOneWidget);
    expect(find.text('腾讯云开发 CloudBase'), findsNothing);
    expect(find.text('服务器地址'), findsNothing);

    // 再切回 WebDAV
    await tester.tap(find.text('WebDAV'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('服务器地址'), findsOneWidget);
  });

  testWidgets('实时同步 Tab 无布局溢出', (tester) async {
    await _size(tester);
    final c = _c();
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: SyncPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.text('实时同步'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final overflows = <String>[];
    while (true) {
      final e = tester.takeException();
      if (e == null) break;
      final s = e.toString();
      if (s.contains('overflowed by') || s.contains('RenderFlex'))
        overflows.add(s.split('\n').first);
    }
    expect(overflows, isEmpty, reason: '实时同步 Tab 不应有布局溢出：$overflows');
  });

  testWidgets('实时同步：未登录隐藏云开发操作，登录后显示', (tester) async {
    await _size(tester);
    final c = _c();
    c.store!.setCloudBase(<String, dynamic>{'loggedIn': false, 'username': ''});
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: SyncPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.text('实时同步'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 未登录：三个云操作按钮隐藏
    expect(find.text('测试连接'), findsNothing);
    expect(find.text('上传本机数据'), findsNothing);
    expect(find.text('选择备份恢复'), findsNothing);
    expect(find.text('去账号中心登录'), findsOneWidget);

    // 登录后（返回重进同步页）：三个按钮出现
    c.store!
        .setCloudBase(<String, dynamic>{'loggedIn': true, 'username': 'icost'});
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: SyncPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.text('实时同步'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('测试连接'), findsOneWidget);
    expect(find.text('上传本机数据'), findsOneWidget);
    expect(find.text('选择备份恢复'), findsOneWidget);
  });

  testWidgets('云同步配置写入 settings.cloudbase 并生成稳定设备 ID', (tester) async {
    await _size(tester);
    final c = _c();
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: SyncPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.text('实时同步'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final id1 = c.store!.cloudbaseDeviceId();
    expect(id1, startsWith('icost-'));
    expect(c.store!.cloudbaseDeviceId(), id1, reason: '设备 ID 应稳定，不重复生成');
  });
}
