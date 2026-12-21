import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/account_page.dart';
import 'package:youshu_app/shared/widgets/common.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Profile.avatarPath 默认空，写入后可读', () {
    final p = Profile(<String, dynamic>{});
    expect(p.avatarPath, '');
    p.raw['avatarPath'] = '/tmp/avatar.jpg';
    expect(p.avatarPath, '/tmp/avatar.jpg');
  });

  testWidgets('userAvatar 无自定义路径时渲染默认头像不报错', (tester) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1.0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: userAvatar(56))));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('账号中心：头像角标随登录态变化', (tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1.0;
    final c = _c();

    c.store!.setCloudBase(<String, dynamic>{'loggedIn': false});
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AccountPage(controller: c))));
    await tester.pump();
    // 未登录：头像入口存在，提示登录
    expect(find.byKey(const Key('account-avatar')), findsOneWidget);
    expect(find.text('点击头像登录账号'), findsOneWidget);

    c.store!.setCloudBase(<String, dynamic>{'loggedIn': true, 'username': 'u'});
    c.commit();
    await tester.pump();
    expect(find.text('点击头像登录账号'), findsNothing);
  });
}
