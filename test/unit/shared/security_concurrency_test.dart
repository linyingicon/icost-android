import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/backup/backup_service.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Map<String, dynamic> _fixture() =>
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('导出凭据安全', () {
    test('导出备份清空云同步/WebDAV 密码，保留非敏感配置', () {
      final store = Store(IcostState.fromJson(_fixture()));
      final settings = store.state.settings.raw;
      settings['cloudbase'] = <String, dynamic>{
        'env': 'env-id',
        'region': 'cn',
        'username': 'user',
        'password': 'super-secret',
        'loggedIn': true,
        'autoSync': true,
      };
      settings['webdav'] = <String, dynamic>{
        'url': 'https://dav.example.com',
        'user': 'davuser',
        'pass': 'dav-secret',
        'autoSync': true,
      };

      final back =
          jsonDecode(Exporter.json(store.state)) as Map<String, dynamic>;
      final s = back['settings'] as Map<String, dynamic>;
      final cb = s['cloudbase'] as Map<String, dynamic>;
      final wd = s['webdav'] as Map<String, dynamic>;

      expect(cb['password'], '');
      expect(cb['loggedIn'], false);
      expect(wd['pass'], '');
      // 非敏感配置保留，便于恢复后重新登录
      expect(cb['env'], 'env-id');
      expect(cb['username'], 'user');
      expect(cb['autoSync'], true);
      expect(wd['url'], 'https://dav.example.com');
      expect(wd['user'], 'davuser');
      expect(wd['autoSync'], true);
      // 原文里不应残留任何密码明文
      final text = Exporter.json(store.state);
      expect(text.contains('super-secret'), false);
      expect(text.contains('dav-secret'), false);
    });
  });

  group('并发安全', () {
    test('dispose 后 notifyListeners 不抛异常', () {
      final c = AppController();
      c.dispose();
      // dispose 之后调用不应触发已释放通知
      expect(() => c.notifyListeners(), returnsNormally);
    });
  });
}
