import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void configWebdav(AppController c, {bool complete = true}) {
    c.store!.setWebDav(<String, dynamic>{
      'url': complete ? 'https://dav.example.com/dav/' : '',
      'user': complete ? 'me@example.com' : '',
      'pass': complete ? 'app-pass' : '',
      'path': 'icost-sync.json',
    });
  }

  test('首次上传成功后自动开启 WebDAV 自动同步', () {
    final c = _c();
    configWebdav(c);
    expect(c.store!.webdavMap()['autoSync'], isNull);
    expect(c.webdavAutoSyncEnabled, isFalse);

    // 首次上传：自动开启
    expect(c.enableWebdavAutoSyncOnFirstUpload(), isTrue);
    expect(c.store!.webdavMap()['autoSync'], isTrue);
    expect(c.webdavAutoSyncEnabled, isTrue);
  });

  test('用户手动关掉后，再次上传不自动打开', () {
    final c = _c();
    configWebdav(c);
    c.enableWebdavAutoSyncOnFirstUpload();
    expect(c.webdavAutoSyncEnabled, isTrue);

    // 用户手动关闭
    c.store!.setWebDav({'autoSync': false});
    expect(c.webdavAutoSyncEnabled, isFalse);
    // 再次"上传"：不应自动打开
    expect(c.enableWebdavAutoSyncOnFirstUpload(), isFalse);
    expect(c.store!.webdavMap()['autoSync'], isFalse);
  });

  test('配置不全时即使开关为 true 也不启用自动同步', () {
    final c = _c();
    configWebdav(c, complete: false);
    c.store!.setWebDav({'autoSync': true});
    expect(c.webdavAutoSyncEnabled, isFalse, reason: '缺服务器地址/账号/密码时不启用，避免空跑');
  });

  test('autoSync 设置在整包导出中随 settings 一起保存', () {
    final c = _c();
    configWebdav(c);
    c.enableWebdavAutoSyncOnFirstUpload();
    final text = c.exportJsonText();
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    final settings = decoded['settings'] as Map<String, dynamic>;
    final webdav = settings['webdav'] as Map<String, dynamic>;
    expect(webdav['autoSync'], isTrue);
  });
}
