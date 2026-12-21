import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/accounts/presentation/pages/account_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/profile_page.dart';
import 'package:youshu_app/features/automation/presentation/pages/tracking_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 1400);
  t.view.devicePixelRatio = 1.0;
  await t.pump();
}

Future<void> _mountPage(WidgetTester t, Widget page) async {
  await t.pumpWidget(MaterialApp(home: Scaffold(body: page)));
  await t.pumpAndSettle(const Duration(milliseconds: 200));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('退款 / 报销拆分', () {
    testWidgets('退款页只显示退款维度：标题、汇总、开关', (tester) async {
      await _size(tester);
      final c = _c();
      await _mountPage(tester, TrackingPage(controller: c, kind: 'refund'));

      expect(find.text('退款追踪'), findsOneWidget);
      expect(find.text('报销追踪'), findsNothing);
      expect(find.text('待退款'), findsOneWidget);
      expect(find.text('待报销'), findsNothing);
      expect(find.text('退款功能'), findsOneWidget);
    });

    testWidgets('报销页只显示报销维度：标题、汇总、无退款开关', (tester) async {
      await _size(tester);
      final c = _c();
      await _mountPage(tester, TrackingPage(controller: c, kind: 'claim'));

      expect(find.text('报销追踪'), findsOneWidget);
      expect(find.text('退款追踪'), findsNothing);
      expect(find.text('待报销'), findsOneWidget);
      expect(find.text('待退款'), findsNothing);
      expect(find.text('退款功能'), findsNothing);
    });

    testWidgets('默认 all：退款 / 报销 / 转账 / 积分合并为延时到账', (tester) async {
      await _size(tester);
      final c = _c();
      await _mountPage(tester, TrackingPage(controller: c));

      expect(find.text('延时到账'), findsOneWidget);
      expect(find.text('待退款'), findsOneWidget);
      expect(find.text('待报销'), findsOneWidget);
      expect(find.text('转账在途'), findsOneWidget);
      expect(find.text('积分待到账'), findsOneWidget);
    });

    testWidgets('我的页不再有「延时到账」入口，退款开关保留在设置里', (tester) async {
      await _size(tester);
      final c = _c();
      await _mountPage(tester, ProfilePage(controller: c));

      expect(find.text('延时到账'), findsNothing);
      expect(find.text('退款功能'), findsOneWidget);
      expect(find.text('退款追踪'), findsNothing);
      expect(find.text('报销追踪'), findsNothing);
    });
  });

  group('分期 / 周期拆分', () {
    testWidgets('我的页分期管理与周期管理是两个独立入口', (tester) async {
      await _size(tester);
      final c = _c();
      await _mountPage(tester, ProfilePage(controller: c));

      expect(find.text('分期管理'), findsOneWidget);
      expect(find.text('周期管理'), findsOneWidget);
      expect(find.text('更多记账设置'), findsNothing);
    });

    testWidgets('点头像进入账号中心仍可用，且不再重复放同步入口', (tester) async {
      await _size(tester);
      final c = _c();
      // 登录态下原本才会显示「云服务」分组，这里覆盖该场景
      c.store!.state.settings.raw['cloudbase'] = <String, dynamic>{
        'loggedIn': true,
        'username': 'tester',
      };
      await _mountPage(tester, AccountPage(controller: c));
      expect(find.byKey(const Key('account-avatar')), findsOneWidget);
      // 同步入口统一收口到「我的」页，账号中心（头像进入）不再重复
      expect(find.text('备份与同步'), findsNothing);
    });

    testWidgets('同步入口仅保留在「我的」页', (tester) async {
      await _size(tester);
      final c = _c();
      await _mountPage(tester, ProfilePage(controller: c));
      expect(find.text('备份与同步'), findsOneWidget);
    });
  });
}
