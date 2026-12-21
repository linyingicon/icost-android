import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/account_page.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/cloud_login_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 1000);
  t.view.devicePixelRatio = 1.0;
  await t.pump();
}

Future<void> _mount(WidgetTester t, AppController c) async {
  await t.pumpWidget(
      MaterialApp(home: Scaffold(body: AccountPage(controller: c))));
  await t.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('账号中心：未登录隐藏云服务/第三方绑定，无重复登录行', (tester) async {
    await _size(tester);
    final c = _c();
    c.store!.setCloudBase(
        <String, dynamic>{'loggedIn': false, 'username': 'icost'});
    await _mount(tester, c);

    expect(find.text('账号中心'), findsOneWidget);
    expect(find.text('点击头像登录账号'), findsOneWidget);
    expect(find.text('登录账号'), findsNothing); // 登录行已合并到头像
    expect(find.text('跨设备同步'), findsNothing); // 未登录隐藏
    expect(find.text('第三方绑定'), findsNothing); // 未登录隐藏
    expect(find.text('微信号'), findsNothing); // 未登录隐藏
    expect(find.text('检查更新'), findsNothing); // 已统一到「关于有数」
    expect(find.text('退出登录'), findsNothing); // 未登录无退出入口
  });

  testWidgets('账号中心：已登录显示账号状态与个人资料', (tester) async {
    await _size(tester);
    final c = _c();
    c.store!.setCloudBase(
        <String, dynamic>{'loggedIn': true, 'username': 'youshu'});
    await _mount(tester, c);

    expect(find.text('已登录 youshu'), findsOneWidget);
    expect(find.text('点击头像登录账号'), findsNothing);
    expect(find.text('登录账号'), findsNothing);
    expect(find.text('个人资料'), findsOneWidget);
  });

  testWidgets('账号中心：未登录点头像跳转到登录页', (tester) async {
    await _size(tester);
    final c = _c();
    c.store!.setCloudBase(
        <String, dynamic>{'loggedIn': false, 'username': 'icost'});
    await _mount(tester, c);

    await tester.tap(find.byKey(const Key('account-avatar')));
    await tester.pumpAndSettle();
    expect(find.byType(CloudLoginPage), findsOneWidget);
  });

  testWidgets('账号中心：已登录点头像弹出上传头像菜单（无拍照/退出）', (tester) async {
    await _size(tester);
    final c = _c();
    c.store!
        .setCloudBase(<String, dynamic>{'loggedIn': true, 'username': 'icost'});
    await _mount(tester, c);

    await tester.tap(find.byKey(const Key('account-avatar')));
    await tester.pumpAndSettle();
    // 弹窗已统一为「独立等宽块、无标题」样式：标题「更换头像」不再渲染。
    expect(find.text('更换头像'), findsNothing);
    expect(find.text('上传头像'), findsOneWidget);
    expect(find.text('拍照'), findsNothing); // 与上传头像重复，已删除
    // 退出登录已从弹窗移到页面主体：弹窗里不再有第二条，页面仅一行
    expect(find.text('退出登录'), findsOneWidget);
  });

  testWidgets('账号中心：已登录从页面「退出登录」行退出', (tester) async {
    await _size(tester);
    final c = _c();
    c.store!
        .setCloudBase(<String, dynamic>{'loggedIn': true, 'username': 'icost'});
    await _mount(tester, c);

    expect(find.text('退出登录'), findsOneWidget); // 页面主体有退出行
    await tester.tap(find.text('退出登录'));
    await tester.pumpAndSettle();
    // 确认弹窗
    await tester.tap(find.text('退出').last);
    await tester.pumpAndSettle();
    expect(c.store!.cloudbaseMap()['loggedIn'], false);
    expect(find.text('点击头像登录账号'), findsOneWidget);
  });

  testWidgets('账号中心：昵称与签名来自个人资料', (tester) async {
    await _size(tester);
    final c = _c();
    c.store!.state.profile.raw['name'] = '小明';
    c.store!.state.profile.raw['signature'] = '坚持记账';
    await _mount(tester, c);

    expect(find.text('小明'), findsWidgets);
    expect(find.text('坚持记账'), findsWidgets);
  });

  testWidgets('账号中心：390 宽度无溢出/渲染异常', (tester) async {
    await _size(tester);
    final c = _c();
    c.store!
        .setCloudBase(<String, dynamic>{'loggedIn': true, 'username': 'icost'});
    await _mount(tester, c);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('昵称与账号解耦：登录后大卡仍显示本地昵称', (tester) async {
    await _size(tester);
    final c = _c();
    c.store!.state.profile.raw['name'] = '本地昵称';
    c.store!.setCloudBase(
        <String, dynamic>{'loggedIn': true, 'username': 'cloud_user'});
    expect(c.store!.accountDisplayName(), '本地昵称');
    expect(c.store!.cloudUsername(), 'cloud_user');
    await _mount(tester, c);
    expect(find.text('本地昵称'), findsWidgets);
    expect(find.textContaining('cloud_user'), findsWidgets); // 账号状态行单独显示账号名
  });

  test('显示名始终是本地昵称，与登录账号无关；空则用默认', () {
    final c = _c();
    c.store!.setCloudBase(
        <String, dynamic>{'loggedIn': true, 'username': 'cloud_user'});
    c.store!.state.profile.raw['name'] = '本地昵称';
    expect(c.store!.accountDisplayName(), '本地昵称');
    c.store!.state.profile.raw['name'] = '';
    expect(c.store!.accountDisplayName(), '有数用户');
  });

  testWidgets('微信号入口登录后存在且未填写', (tester) async {
    await _size(tester);
    final c = _c();
    c.store!
        .setCloudBase(<String, dynamic>{'loggedIn': true, 'username': 'icost'});
    await _mount(tester, c);
    expect(find.text('第三方绑定'), findsOneWidget);
    expect(find.text('微信号'), findsOneWidget);
    expect(find.text('未填写'), findsOneWidget);
  });

  test('微信号手输后锁定不可修改', () {
    final c = _c();
    expect(c.store!.wechatBound, isFalse);
    c.store!.setWechatId('  my_wechat_001  ');
    expect(c.store!.wechatId(), 'my_wechat_001');
    expect(c.store!.wechatBound, isTrue);
    // 再次写入不同值不生效（锁定）
    c.store!.setWechatId('another_002');
    expect(c.store!.wechatId(), 'my_wechat_001');
  });
}
