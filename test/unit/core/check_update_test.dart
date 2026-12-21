import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/utils/app_update.dart';
import 'package:youshu_app/core/utils/check_update.dart';

Map<String, dynamic> _manifest({
  int code = 82,
  int configVersion = 1,
  String url = 'https://x.test/app.apk',
}) =>
    <String, dynamic>{
      'versionCode': code,
      'versionName': '1.7.7',
      'url': url,
      'notes': '测试更新',
      'size': 1024 * 1024,
      'config': <String, dynamic>{
        'version': configVersion,
        'notice': '新汇率',
        'rates': <String, dynamic>{'USD': 7.2},
        'categories': <dynamic>[],
      },
    };

CheckUpdateService _service(Map<String, dynamic> manifest) =>
    CheckUpdateService(
      versionUrl: 'https://x.test/version.json',
      client: MockClient((req) async => http.Response.bytes(
            utf8.encode(jsonEncode(manifest)),
            200,
          )),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppRelease 内嵌配置解析', () {
    test('fromJson 读取 config，缺字段时为 null', () {
      final rel = AppRelease.fromJson(_manifest(configVersion: 3));
      expect(rel.config, isNotNull);
      expect(rel.config!['version'], 3);
      final noCfg = AppRelease.fromJson(<String, dynamic>{
        'versionCode': 1,
        'versionName': 'x',
        'url': 'u',
      });
      expect(noCfg.config, isNull);
    });

    test('公开 url 存在时 isPrivate 为 false（免登录下载）', () {
      final rel = AppRelease.fromJson(_manifest());
      expect(rel.isPrivate, isFalse);
      final legacy = AppRelease.fromJson(<String, dynamic>{
        'versionCode': 1,
        'versionName': 'x',
        'cloudObjectId': 'cloud://x',
      });
      expect(legacy.isPrivate, isTrue);
    });
  });

  group('CheckUpdateService.check 免登录检查', () {
    test('版本与配置都最新 → upToDate', () async {
      final svc = _service(_manifest(code: 82, configVersion: 1));
      final r = await svc.check(localCode: 82, localConfigVersion: 1);
      expect(r.ok, isTrue);
      expect(r.appUpdate, isFalse);
      expect(r.configUpdate, isFalse);
      expect(r.upToDate, isTrue);
      svc.close();
    });

    test('仅 App 有新版本', () async {
      final svc = _service(_manifest(code: 83, configVersion: 1));
      final r = await svc.check(localCode: 82, localConfigVersion: 1);
      expect(r.appUpdate, isTrue);
      expect(r.configUpdate, isFalse);
      expect(r.upToDate, isFalse);
      svc.close();
    });

    test('仅配置有新版本', () async {
      final svc = _service(_manifest(code: 82, configVersion: 2));
      final r = await svc.check(localCode: 82, localConfigVersion: 1);
      expect(r.appUpdate, isFalse);
      expect(r.configUpdate, isTrue);
      svc.close();
    });

    test('两者都有新版本', () async {
      final svc = _service(_manifest(code: 90, configVersion: 5));
      final r = await svc.check(localCode: 82, localConfigVersion: 1);
      expect(r.appUpdate, isTrue);
      expect(r.configUpdate, isTrue);
      expect(r.config?.version, 5);
      svc.close();
    });
  });

  group('每日检测去重', () {
    test('updateCheckDay 生成稳定的日期键', () {
      final d = DateTime(2026, 11, 30, 9, 30);
      expect(AppController.updateCheckDay(now: d), '2026-11-30');
    });

    test('同一天只检测一次，第二天重新检测', () async {
      final c = AppController();
      // 无本地存储环境下 load 会回退到 fresh state，store 可用
      await c.load();
      final store = c.store!;
      // 启动自动检查默认跟随云端开关（当前关闭），这里显式打开以验证「每天一次」去重
      c.setAutoCheckUpdate(true);

      var calls = 0;
      final svc = CheckUpdateService(
        versionUrl: 'https://x.test/version.json',
        client: MockClient((req) async {
          calls++;
          return http.Response.bytes(
            utf8.encode(jsonEncode(_manifest(code: 83, configVersion: 1))),
            200,
          );
        }),
      );

      await c.checkUpdateOncePerDay(
          service: svc, localCode: 82, today: '2026-11-30');
      expect(calls, 1);
      expect(store.state.settings.raw['lastUpdateCheckDate'], '2026-11-30');

      // 同一天再调用不再发请求
      await c.checkUpdateOncePerDay(
          service: svc, localCode: 82, today: '2026-11-30');
      expect(calls, 1);

      // 第二天重新检测
      await c.checkUpdateOncePerDay(
          service: svc, localCode: 82, today: '2026-12-01');
      expect(calls, 2);
      svc.close();
    });
  });
}
