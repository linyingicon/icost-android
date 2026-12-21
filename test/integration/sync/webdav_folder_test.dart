import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:youshu_app/data/datasources/webdav.dart';

WebDavConfig _cfg() => WebDavConfig(
      url: 'https://dav.jianguoyun.com/dav/',
      user: 'u@qq.com',
      pass: 'app-pass',
      path: 'icost-sync.json',
    );

void main() {
  group('WebDAV 默认文件夹路径', () {
    test('备份文件放在 iCost 文件夹，根目录路径作为旧版回退保留', () {
      final cfg = _cfg();
      expect(cfg.folderUrl, 'https://dav.jianguoyun.com/dav/iCost');
      expect(
          cfg.fileUrl, 'https://dav.jianguoyun.com/dav/iCost/icost-sync.json');
      expect(
          cfg.legacyFileUrl, 'https://dav.jianguoyun.com/dav/icost-sync.json');
    });

    test('folder 可自定义', () {
      final cfg = WebDavConfig(
          url: 'dav.example.com',
          user: '',
          pass: '',
          path: 'x.json',
          folder: 'MyBackups');
      expect(cfg.fileUrl, 'https://dav.example.com/MyBackups/x.json');
    });
  });

  group('上传前先创建备份文件夹', () {
    test('upload 先 MKCOL 建文件夹，再 PUT 到文件夹内路径', () async {
      final calls = <String>[];
      final mock = MockClient((req) async {
        calls.add('${req.method} ${req.url}');
        if (req.method == 'MKCOL') return http.Response('', 201);
        if (req.method == 'PUT') return http.Response('', 201);
        return http.Response('', 404);
      });
      final result = await WebDavClient(_cfg(), client: mock).upload('{}');
      expect(result.ok, isTrue, reason: result.message);
      expect(calls.length, 2);
      expect(calls[0], 'MKCOL https://dav.jianguoyun.com/dav/iCost');
      expect(
          calls[1], 'PUT https://dav.jianguoyun.com/dav/iCost/icost-sync.json');
    });

    test('文件夹已存在（405）时仍继续上传', () async {
      final calls = <String>[];
      final mock = MockClient((req) async {
        calls.add(req.method);
        if (req.method == 'MKCOL') return http.Response('', 405);
        if (req.method == 'PUT') return http.Response('', 204);
        return http.Response('', 404);
      });
      final result = await WebDavClient(_cfg(), client: mock).upload('{}');
      expect(result.ok, isTrue, reason: result.message);
      expect(calls, ['MKCOL', 'PUT']);
    });

    test('无权创建文件夹时直接失败，不发 PUT', () async {
      final calls = <String>[];
      final mock = MockClient((req) async {
        calls.add(req.method);
        if (req.method == 'MKCOL') return http.Response('', 403);
        return http.Response('', 200);
      });
      final result = await WebDavClient(_cfg(), client: mock).upload('{}');
      expect(result.ok, isFalse);
      expect(result.message, contains('无权'));
      expect(calls, ['MKCOL'], reason: 'MKCOL 失败不应继续 PUT');
    });

    test('MKCOL 成功但 PUT 返回 404 给出可操作提示', () async {
      final mock = MockClient((req) async {
        if (req.method == 'MKCOL') return http.Response('', 201);
        return http.Response('', 404);
      });
      final result = await WebDavClient(_cfg(), client: mock).upload('{}');
      expect(result.ok, isFalse);
      expect(result.message, contains('404'));
      expect(result.message, contains('写入权限'));
    });
  });

  group('自动备份三槽轮换', () {
    test('自动文件名固定为 1/2/3，手动文件名不变', () {
      final cfg = _cfg();
      expect(cfg.fileName, 'icost-sync.json');
      expect(cfg.autoFileNames, [
        'icost-sync-auto-1.json',
        'icost-sync-auto-2.json',
        'icost-sync-auto-3.json',
      ]);
      expect(cfg.autoSlotOfName('icost-sync-auto-2.json'), 1);
      expect(cfg.autoSlotOfName('icost-sync.json'), isNull);
    });

    test('云端没有自动备份时先写第 1 份', () async {
      final calls = <String>[];
      final mock = MockClient((req) async {
        calls.add('${req.method} ${req.url}');
        if (req.method == 'MKCOL') return http.Response('', 201);
        if (req.method == 'PROPFIND') {
          return http.Response(
            '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">'
            '<d:response><d:href>/dav/iCost/</d:href></d:response>'
            '</d:multistatus>',
            207,
          );
        }
        if (req.method == 'PUT') return http.Response('', 201);
        return http.Response('', 404);
      });
      final r = await WebDavClient(_cfg(), client: mock).uploadAuto('{}');
      expect(r.ok, isTrue, reason: r.message);
      expect(r.slot, 0);
      expect(calls.last,
          'PUT https://dav.jianguoyun.com/dav/iCost/icost-sync-auto-1.json');
    });

    test('三份已满时覆盖服务器修改时间最早的一份', () async {
      final calls = <String>[];
      final mock = MockClient((req) async {
        calls.add('${req.method} ${req.url}');
        if (req.method == 'MKCOL') return http.Response('', 201);
        if (req.method == 'PROPFIND') {
          return http.Response(
            '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">'
            '<d:response><d:href>/dav/iCost/icost-sync-auto-1.json</d:href>'
            '<d:getlastmodified>Mon, 07 Dec 2026 10:00:00 GMT</d:getlastmodified></d:response>'
            '<d:response><d:href>/dav/iCost/icost-sync-auto-2.json</d:href>'
            '<d:getlastmodified>Tue, 08 Dec 2026 09:00:00 GMT</d:getlastmodified></d:response>'
            '<d:response><d:href>/dav/iCost/icost-sync-auto-3.json</d:href>'
            '<d:getlastmodified>Sun, 06 Dec 2026 08:00:00 GMT</d:getlastmodified></d:response>'
            '</d:multistatus>',
            207,
          );
        }
        if (req.method == 'PUT') return http.Response('', 204);
        return http.Response('', 404);
      });
      final r = await WebDavClient(_cfg(), client: mock).uploadAuto('{}');
      expect(r.ok, isTrue, reason: r.message);
      expect(r.slot, 2);
      expect(calls.last,
          'PUT https://dav.jianguoyun.com/dav/iCost/icost-sync-auto-3.json');
    });

    test('下载时按服务器时间取最新一份，而不是固定手动文件', () async {
      final calls = <String>[];
      final mock = MockClient((req) async {
        calls.add('${req.method} ${req.url}');
        if (req.method == 'PROPFIND') {
          return http.Response(
            '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">'
            '<d:response><d:href>/dav/iCost/icost-sync.json</d:href>'
            '<d:getlastmodified>Sun, 06 Dec 2026 08:00:00 GMT</d:getlastmodified></d:response>'
            '<d:response><d:href>/dav/iCost/icost-sync-auto-2.json</d:href>'
            '<d:getlastmodified>Tue, 08 Dec 2026 09:00:00 GMT</d:getlastmodified></d:response>'
            '</d:multistatus>',
            207,
          );
        }
        if (req.method == 'GET') return http.Response('{"records":[]}', 200);
        return http.Response('', 404);
      });
      final r = await WebDavClient(_cfg(), client: mock).downloadNewest();
      expect(r.ok, isTrue, reason: r.message);
      expect(calls.last,
          'GET https://dav.jianguoyun.com/dav/iCost/icost-sync-auto-2.json');
    });
  });
  group('下载兼容旧路径', () {
    test('新路径 404 时回退读取旧根目录备份', () async {
      final calls = <String>[];
      final mock = MockClient((req) async {
        calls.add(req.url.toString());
        if (req.url.toString().contains('/iCost/'))
          return http.Response('', 404);
        return http.Response(jsonEncode({'records': []}), 200);
      });
      final result = await WebDavClient(_cfg(), client: mock).download();
      expect(result.ok, isTrue, reason: result.message);
      expect(result.message, contains('旧版'));
      expect(calls, [
        'https://dav.jianguoyun.com/dav/iCost/icost-sync.json',
        'https://dav.jianguoyun.com/dav/icost-sync.json',
      ]);
    });
  });
}
