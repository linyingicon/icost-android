import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/cloud_login_page.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/cloud_sync_tab.dart';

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
  testWidgets('云登录页：只留账号/密码，显示登录与注册入口', (tester) async {
    await _size(tester);
    final c = _c();
    c.store!.setCloudBase({
      'env': 'screeching-frog-d5fl0rxy356a5c9f',
      'username': 'icost',
      'password': 'Icost@2026',
      'region': 'cn',
      'loggedIn': false,
    });
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: CloudLoginPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('账号登录'), findsWidgets);
    // 环境 ID 与站点选择已移除
    expect(find.text('环境 ID'), findsNothing);
    expect(find.text('站点'), findsNothing);
    // 只剩账号、密码两个输入框；未登录时不预填内置默认账号，密码一律不回填
    final fields =
        tester.widgetList<TextField>(find.byType(TextField)).toList();
    expect(fields.length, 2);
    expect(fields.first.controller!.text, '');
    expect(fields.last.controller!.text, '');
    expect(find.text('登录'), findsOneWidget);
    expect(find.text('注册账号'), findsOneWidget);
    expect(find.text('退出登录'), findsNothing);
  });

  testWidgets('云登录页：已登录态显示退出按钮', (tester) async {
    await _size(tester);
    final c = _c();
    c.store!.setCloudBase({'username': 'icost', 'loggedIn': true});
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: CloudLoginPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('重新登录'), findsOneWidget);
    expect(find.text('退出登录'), findsOneWidget);
  });

  testWidgets('云登录页：已登录回填账号但密码永不回填', (tester) async {
    await _size(tester);
    final c = _c();
    c.store!.setCloudBase(
        {'username': 'myaccount', 'password': 'secret', 'loggedIn': true});
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: CloudLoginPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final fields =
        tester.widgetList<TextField>(find.byType(TextField)).toList();
    expect(fields.first.controller!.text, 'myaccount');
    expect(fields.last.controller!.text, '');
  });

  testWidgets('退出登录写入 loggedIn=false', (tester) async {
    await _size(tester);
    final c = _c();
    c.store!.setCloudBase({'username': 'icost', 'loggedIn': true});
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: CloudLoginPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.text('退出登录'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(c.store!.cloudbaseMap()['loggedIn'], false);
  });

  testWidgets('云同步页：已登录显示自动同步开关与整包同步说明', (tester) async {
    await _size(tester);
    final c = _c();
    c.store!.setCloudBase({
      'env': 'screeching-frog-d5fl0rxy356a5c9f',
      'username': 'icost',
      'loggedIn': true,
    });
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: CloudSyncTab(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('自动同步'), findsOneWidget);
    expect(find.text('未开启'), findsOneWidget);
    expect(find.textContaining('资产账户'), findsWidgets);
  });

  testWidgets('自动同步开启后显示每天同步时间', (tester) async {
    await _size(tester);
    final c = _c();
    c.store!.setCloudBase({
      'env': 'screeching-frog-d5fl0rxy356a5c9f',
      'username': 'icost',
      'loggedIn': true,
      'autoSync': true,
    });
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: CloudSyncTab(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('同步时间'), findsOneWidget);
    expect(find.text('每天 02:00'), findsOneWidget);
    // 自动同步会挂起延迟上传定时器，测试结束前释放，避免 pending timer
    c.dispose();
  });
}
