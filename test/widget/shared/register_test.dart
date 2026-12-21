import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/cloudbase.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/register_page.dart';

AppController _c() {
  final c = AppController();
  c.replaceState(IcostState.fromJson(<String, dynamic>{
    'profile': <String, dynamic>{'name': 'tester'},
  }));
  return c;
}

Future<void> _size(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

CloudBaseSignup _signupClient(Map<String, dynamic> response,
        {int status = 200}) =>
    CloudBaseSignup(
      url: 'https://x.test/signup',
      client: MockClient((req) async => http.Response.bytes(
            utf8.encode(jsonEncode(response)),
            status,
          )),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CloudBaseSignup 数据层', () {
    test('注册成功解析 ok/uid', () async {
      final api = _signupClient(<String, dynamic>{
        'ok': true,
        'code': 'OK',
        'message': '注册成功',
        'uid': '123'
      });
      final r = await api.signup(username: 'alice', password: 'Abc@123456');
      expect(r.ok, true);
      expect(r.uid, '123');
      api.close();
    });

    test('用户名重复返回失败', () async {
      final api = _signupClient(<String, dynamic>{
        'ok': false,
        'code': 'DUPLICATE',
        'message': '这个用户名已被注册',
      });
      final r = await api.signup(username: 'alice', password: 'Abc@123456');
      expect(r.ok, false);
      expect(r.code, 'DUPLICATE');
      api.close();
    });

    test('HTTP 500 返回服务不可用', () async {
      final api = _signupClient(<String, dynamic>{}, status: 500);
      final r = await api.signup(username: 'alice', password: 'Abc@123456');
      expect(r.ok, false);
      expect(r.code, 'HTTP_500');
      api.close();
    });
  });

  group('注册页 UI', () {
    testWidgets('五个字段都在，注册按钮可用', (tester) async {
      await _size(tester);
      final c = _c();
      await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: RegisterPage(controller: c))));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      expect(find.text('注册账号'), findsWidgets);
      expect(find.byType(TextField), findsNWidgets(5));
      for (final label in ['用户名 *', '密码 *', '确认密码 *', '昵称', '邮箱']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('注册'), findsOneWidget);
    });

    testWidgets('两次密码不一致给出提示且不调用注册', (tester) async {
      await _size(tester);
      final c = _c();
      final api = _signupClient(
          <String, dynamic>{'ok': true, 'code': 'OK', 'message': '注册成功'});
      await tester.pumpWidget(MaterialApp(
          home:
              Scaffold(body: RegisterPage(controller: c, signupClient: api))));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      final fields =
          tester.widgetList<TextField>(find.byType(TextField)).toList();
      fields[0].controller!.text = 'alice';
      fields[1].controller!.text = 'Abc@123456';
      fields[2].controller!.text = 'Different@1';
      await tester.tap(find.text('注册'));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      expect(find.text('两次输入的密码不一致'), findsOneWidget);
      api.close();
    });

    testWidgets('注册成功写入 lastRegisteredUser', (tester) async {
      await _size(tester);
      final c = _c();
      final api = _signupClient(<String, dynamic>{
        'ok': true,
        'code': 'OK',
        'message': '注册成功',
        'uid': '9'
      });
      await tester.pumpWidget(MaterialApp(
          home:
              Scaffold(body: RegisterPage(controller: c, signupClient: api))));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      final fields =
          tester.widgetList<TextField>(find.byType(TextField)).toList();
      fields[0].controller!.text = 'alice';
      fields[1].controller!.text = 'Abc@123456';
      fields[2].controller!.text = 'Abc@123456';
      await tester.tap(find.text('注册'));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));

      expect(c.store!.cloudbaseMap()['lastRegisteredUser'], 'alice');
      api.close();
    });
  });
}
