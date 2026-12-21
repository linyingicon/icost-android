import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:youshu_app/data/datasources/cloudbase.dart';

CloudBaseConfig _cfg() => CloudBaseConfig(
      env: 'cloud1-abc',
      username: 'tester',
      password: 'pwd123',
      deviceId: 'icost-device-1',
    );

void main() {
  test('国内/国际站域名与 PG 表 URL 拼接正确', () {
    expect(_cfg().baseUrl, 'https://cloud1-abc.api.tcloudbasegateway.com');
    final intl = CloudBaseConfig(
      env: 'cloud1-abc',
      username: 'u',
      password: 'p',
      deviceId: 'd',
      region: 'intl',
    );
    expect(intl.baseUrl, 'https://cloud1-abc.api.intl.tcloudbasegateway.com');
    expect(_cfg().tableUrl,
        'https://cloud1-abc.api.tcloudbasegateway.com/v1/rdb/rest/icost_sync');
    expect(_cfg().queryUrl, contains('?id=eq.data&select=payload,updated_at'));
    expect(_cfg().upsertUrl, _cfg().tableUrl);
  });

  test('不同账号生成独立文档 ID，查询时正确编码', () {
    Map<String, dynamic> m(String user) => <String, dynamic>{
          'env': 'cloud1-abc',
          'username': user,
          'password': 'p',
          'deviceId': 'd',
        };
    final a = CloudBaseConfig.fromMap(m('Alice'));
    final b = CloudBaseConfig.fromMap(m('Bob'));
    expect(a.docId, 'u:Alice');
    expect(b.docId, 'u:Bob');
    expect(a.docId, isNot(b.docId));
    expect(a.queryUrl, contains('id=eq.u%3AAlice'));
  });

  test('新账号首次读取会兼容旧版共享的 data 行', () async {
    final legacy = jsonEncode(<String, dynamic>{
      'records': [
        {'id': 'old'}
      ]
    });
    final urls = <String>[];
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/auth/v1/signin')) {
        return http.Response(
            jsonEncode(<String, dynamic>{'access_token': 'tok'}), 200);
      }
      urls.add(req.url.toString());
      if (req.url.query.contains('id=eq.data')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'data',
              'payload': legacy,
              'updated_at': '2026-12-01T08:00:00Z'
            }
          ]),
          200,
        );
      }
      return http.Response('[]', 200);
    });
    final cfg = CloudBaseConfig.fromMap(<String, dynamic>{
      'env': 'cloud1-abc',
      'username': 'Alice',
      'password': 'p',
      'deviceId': 'd',
    });
    final list = await CloudBaseClient(cfg, client: client).listBackups();
    expect(list.ok, isTrue, reason: list.message);
    expect(list.backups.length, 1);
    expect(list.backups.first.payload, legacy);
    expect(urls.length, 2);
  });

  test('旧版 data 行属于其他账号时不串号', () async {
    final legacy = jsonEncode(<String, dynamic>{
      'records': [
        {'id': 'old'}
      ],
      'settings': {
        'cloudbase': {'username': 'Bob'}
      },
    });
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/auth/v1/signin')) {
        return http.Response(
            jsonEncode(<String, dynamic>{'access_token': 'tok'}), 200);
      }
      if (req.url.query.contains('id=eq.data')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'data',
              'payload': legacy,
              'updated_at': '2026-12-01T08:00:00Z'
            }
          ]),
          200,
        );
      }
      return http.Response('[]', 200);
    });
    final cfg = CloudBaseConfig.fromMap(<String, dynamic>{
      'env': 'cloud1-abc',
      'username': 'Alice',
      'password': 'p',
      'deviceId': 'd',
    });
    final list = await CloudBaseClient(cfg, client: client).listBackups();
    expect(list.ok, isTrue, reason: list.message);
    expect(list.backups, isEmpty);
  });

  test('空环境 ID 直接报错，不发请求', () async {
    final called = <Uri>[];
    final client = MockClient((req) async {
      called.add(req.url);
      return http.Response('{}', 200);
    });
    final c = CloudBaseClient(
      CloudBaseConfig(env: '', username: 'u', password: 'p', deviceId: 'd'),
      client: client,
    );
    final r = await c.test();
    expect(r.ok, isFalse);
    expect(called, isEmpty);
  });

  test('登录 + 上传：先读旧备份，再写入备份包（行数据含 id/payload）', () async {
    final requests = <http.Request>[];
    final payload = jsonEncode(<String, dynamic>{
      'records': [
        {'id': 'r1'}
      ]
    });
    final client = MockClient((req) async {
      requests.add(req);
      if (req.url.path == '/auth/v1/signin') {
        expect(req.method, 'POST');
        expect(req.headers['x-device-id'], 'icost-device-1');
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body['username'], 'tester');
        expect(body['password'], 'pwd123');
        return http.Response(
          jsonEncode(
              <String, dynamic>{'access_token': 'tok-xyz', 'sub': 'uid-1'}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (req.method == 'GET') {
        expect(req.url.path, '/v1/rdb/rest/icost_sync');
        expect(req.headers['Authorization'], 'Bearer tok-xyz');
        return http.Response('[]', 200);
      }
      if (req.method == 'POST') {
        expect(req.url.path, '/v1/rdb/rest/icost_sync');
        expect(req.headers['Authorization'], 'Bearer tok-xyz');
        expect(req.headers['Prefer'], contains('resolution=merge-duplicates'));
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body['id'], 'data');
        expect(body.containsKey('updated_at'), isTrue);
        final envelope =
            jsonDecode(body['payload'] as String) as Map<String, dynamic>;
        expect(envelope['icostBackups'], 1);
        final backups = envelope['backups'] as List;
        expect(backups.length, 1);
        expect(backups.first['payload'], payload);
        expect('${backups.first['at']}', isNotEmpty);
        return http.Response('[]', 201);
      }
      return http.Response('unexpected', 500);
    });
    final c = CloudBaseClient(_cfg(), client: client);
    final r = await c.upload(payload);
    expect(r.ok, isTrue, reason: r.message);
    expect(requests.length, 3);
    expect(requests[0].url.path, '/auth/v1/signin');
    expect(requests[1].method, 'GET');
    expect(requests[2].method, 'POST');
  });

  test('上传第 4 份时只保留最新 3 份，覆盖日期最早的一份', () async {
    final old = <String>[
      jsonEncode(<String, dynamic>{
        'records': [
          {'id': 'n1'}
        ]
      }),
      jsonEncode(<String, dynamic>{
        'records': [
          {'id': 'n2'}
        ]
      }),
      jsonEncode(<String, dynamic>{
        'records': [
          {'id': 'n3'}
        ]
      }),
    ];
    final existing = jsonEncode(<String, dynamic>{
      'icostBackups': 1,
      'backups': [
        {'at': '2026-12-03T10:00:00Z', 'payload': old[0]},
        {'at': '2026-12-02T10:00:00Z', 'payload': old[1]},
        {'at': '2026-12-01T10:00:00Z', 'payload': old[2]},
      ],
    });
    String? written;
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/auth/v1/signin')) {
        return http.Response(
            jsonEncode(<String, dynamic>{'access_token': 'tok'}), 200);
      }
      if (req.method == 'GET') {
        return http.Response(
          jsonEncode([
            {
              'id': 'data',
              'payload': existing,
              'updated_at': '2026-12-03T10:00:00Z'
            }
          ]),
          200,
        );
      }
      written =
          (jsonDecode(req.body) as Map<String, dynamic>)['payload'] as String;
      return http.Response('[]', 201);
    });
    final newest = jsonEncode(<String, dynamic>{
      'records': [
        {'id': 'new'}
      ]
    });
    final r = await CloudBaseClient(_cfg(), client: client).upload(newest);
    expect(r.ok, isTrue, reason: r.message);
    final backups =
        (jsonDecode(written!) as Map<String, dynamic>)['backups'] as List;
    expect(backups.length, 3);
    expect(backups[0]['payload'], newest);
    expect(backups[1]['payload'], old[0]);
    expect(backups[2]['payload'], old[1]);
  });

  test('listBackups：解析多份备份的日期、条数与旧版单份备份', () async {
    final p1 = jsonEncode(<String, dynamic>{
      'records': [
        {'id': 'a'},
        {'id': 'b'}
      ]
    });
    final envelope = jsonEncode(<String, dynamic>{
      'icostBackups': 1,
      'backups': [
        {'at': '2026-12-03T10:00:00Z', 'payload': p1},
        {'at': '2026-12-02T10:00:00Z', 'payload': '{"records":[]}'},
      ],
    });
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/auth/v1/signin')) {
        return http.Response(
            jsonEncode(<String, dynamic>{'access_token': 'tok'}), 200);
      }
      return http.Response(
        jsonEncode([
          {
            'id': 'data',
            'payload': envelope,
            'updated_at': '2026-12-03T10:00:00Z'
          }
        ]),
        200,
      );
    });
    final list = await CloudBaseClient(_cfg(), client: client).listBackups();
    expect(list.ok, isTrue, reason: list.message);
    expect(list.backups.length, 2);
    expect(list.backups[0].at, '2026-12-03T10:00:00Z');
    expect(list.backups[0].records, 2);
    expect(list.backups[0].payload, p1);

    final legacyClient = MockClient((req) async {
      if (req.url.path.endsWith('/auth/v1/signin')) {
        return http.Response(
            jsonEncode(<String, dynamic>{'access_token': 'tok'}), 200);
      }
      return http.Response(
        jsonEncode([
          {'id': 'data', 'payload': p1, 'updated_at': '2026-12-01T09:00:00Z'}
        ]),
        200,
      );
    });
    final legacy =
        await CloudBaseClient(_cfg(), client: legacyClient).listBackups();
    expect(legacy.backups.length, 1);
    expect(legacy.backups.first.at, '2026-12-01T09:00:00Z');
    expect(legacy.backups.first.records, 2);
  });

  test('自动同步写入独立槽位：重复自动上传不挤掉手动备份', () async {
    final manual = jsonEncode(<String, dynamic>{
      'records': [
        {'id': 'm1'}
      ],
      'accounts': [
        {'id': 'acc1'}
      ],
      'settings': {'budgetEnabled': true},
    });
    final existing = jsonEncode(<String, dynamic>{
      'icostBackups': 1,
      'backups': [
        {'at': '2026-12-03T10:00:00Z', 'payload': manual},
      ],
    });
    var round = 0;
    String? written;
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/auth/v1/signin')) {
        return http.Response(
            jsonEncode(<String, dynamic>{'access_token': 'tok'}), 200);
      }
      if (req.method == 'GET') {
        final payload = round == 0 ? existing : written!;
        return http.Response(
          jsonEncode([
            {
              'id': 'data',
              'payload': payload,
              'updated_at': '2026-12-03T10:00:00Z'
            }
          ]),
          200,
        );
      }
      written =
          (jsonDecode(req.body) as Map<String, dynamic>)['payload'] as String;
      return http.Response('[]', 201);
    });
    final c = CloudBaseClient(_cfg(), client: client);

    final auto1 = jsonEncode(<String, dynamic>{
      'records': [
        {'id': 'a1'}
      ],
      'accounts': [
        {'id': 'acc1'}
      ],
      'settings': {'budgetEnabled': false},
    });
    var r = await c.upload(auto1, auto: true);
    expect(r.ok, isTrue, reason: r.message);
    var backups =
        (jsonDecode(written!) as Map<String, dynamic>)['backups'] as List;
    expect(backups.length, 2);
    expect(backups.first['auto'], isTrue);
    expect(backups.first['payload'], auto1);

    round = 1;
    final auto2 = jsonEncode(<String, dynamic>{
      'records': [
        {'id': 'a2'}
      ],
    });
    r = await c.upload(auto2, auto: true);
    expect(r.ok, isTrue, reason: r.message);
    backups = (jsonDecode(written!) as Map<String, dynamic>)['backups'] as List;
    expect(backups.length, 2, reason: '自动同步只应占用一个固定槽位');
    expect(backups.where((e) => (e as Map)['auto'] == true).length, 1);
    expect(backups.firstWhere((e) => (e as Map)['auto'] == true)['payload'],
        auto2);
    expect(backups.any((e) => (e as Map)['payload'] == manual), isTrue,
        reason: '手动上传的备份不能被自动同步挤掉');
  });

  test('listBackups：识别自动同步槽位与手动备份', () async {
    final auto = jsonEncode(<String, dynamic>{
      'records': [
        {'id': 'a'}
      ]
    });
    final manual = jsonEncode(<String, dynamic>{
      'records': [
        {'id': 'b'},
        {'id': 'c'}
      ]
    });
    final envelope = jsonEncode(<String, dynamic>{
      'icostBackups': 1,
      'backups': [
        {'at': '2026-12-03T10:00:00Z', 'payload': auto, 'auto': true},
        {'at': '2026-12-02T10:00:00Z', 'payload': manual},
      ],
    });
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/auth/v1/signin')) {
        return http.Response(
            jsonEncode(<String, dynamic>{'access_token': 'tok'}), 200);
      }
      return http.Response(
        jsonEncode([
          {'id': 'data', 'payload': envelope}
        ]),
        200,
      );
    });
    final list = await CloudBaseClient(_cfg(), client: client).listBackups();
    expect(list.ok, isTrue, reason: list.message);
    expect(list.backups.length, 2);
    expect(list.backups[0].auto, isTrue);
    expect(list.backups[0].records, 1);
    expect(list.backups[1].auto, isFalse);
    expect(list.backups[1].records, 2);
  });

  test('下载：PostgREST 数组首行的 payload 能被解析出来', () async {
    final payload = jsonEncode(<String, dynamic>{
      'records': [
        {'id': 'r1'},
        {'id': 'r2'}
      ],
      'settings': <String, dynamic>{},
    });
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/auth/v1/signin')) {
        return http.Response(
            jsonEncode(<String, dynamic>{'access_token': 'tok'}), 200);
      }
      expect(req.url.path, '/v1/rdb/rest/icost_sync');
      expect(req.url.query, contains('id=eq.data'));
      return http.Response(
        jsonEncode([
          <String, dynamic>{'id': 'data', 'payload': payload},
        ]),
        200,
      );
    });
    final c = CloudBaseClient(_cfg(), client: client);
    final r = await c.download();
    expect(r.ok, isTrue, reason: r.message);
    expect(r.body, payload);
  });

  test('测试连接：401 登录失败给出明确提示', () async {
    final client = MockClient((req) async {
      return http.Response(
        jsonEncode(<String, dynamic>{
          'code': 'INVALID_PARAM',
          'message': 'bad credential'
        }),
        401,
      );
    });
    final c = CloudBaseClient(_cfg(), client: client);
    final r = await c.test();
    expect(r.ok, isFalse);
    expect(r.message, contains('账号或密码不对'));
  });

  test('测试连接：云端空表（返回 []）提示还没有备份', () async {
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/auth/v1/signin')) {
        return http.Response(
            jsonEncode(<String, dynamic>{'access_token': 'tok'}), 200);
      }
      return http.Response('[]', 200);
    });
    final c = CloudBaseClient(_cfg(), client: client);
    final r = await c.test();
    expect(r.ok, isTrue);
    expect(r.message, contains('还没有备份'));
  });

  test('上传：表不存在（404）提示去控制台建表', () async {
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/auth/v1/signin')) {
        return http.Response(
            jsonEncode(<String, dynamic>{'access_token': 'tok'}), 200);
      }
      return http.Response(
        jsonEncode(<String, dynamic>{'code': 'RESOURCE_NOT_FOUND'}),
        404,
      );
    });
    final c = CloudBaseClient(_cfg(), client: client);
    final r = await c.upload('{}');
    expect(r.ok, isFalse);
    expect(r.message, contains('表'));
    expect(r.message, contains('icost_sync'));
  });

  test('签名下载：登录后换到 downloadUrl', () async {
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/auth/v1/signin')) {
        return http.Response(
            jsonEncode(<String, dynamic>{'access_token': 'tok'}), 200);
      }
      if (req.url.path.endsWith('/get-objects-download-info')) {
        expect(req.headers['Authorization'], 'Bearer tok');
        return http.Response(
          jsonEncode(<dynamic>[
            <String, dynamic>{
              'downloadUrl': 'https://storage.test/apk?sign=abc',
              'mime': 'application/vnd.android.package-archive',
            }
          ]),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    final c = CloudBaseClient(_cfg(), client: client);
    final url = await c.signedDownloadUrl('cloud://env.bucket/icost-apk/a.apk');
    expect(url, 'https://storage.test/apk?sign=abc');
  });

  test('签名下载：未登录返回 ERR 文案', () async {
    final client = MockClient((req) async {
      return http.Response(
          jsonEncode(<String, dynamic>{'message': 'bad'}), 401);
    });
    final c = CloudBaseClient(_cfg(), client: client);
    final url = await c.signedDownloadUrl('cloud://x/y');
    expect(url.startsWith('ERR:'), isTrue);
  });

  test('下载：RLS 权限不足给出明确提示', () async {
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/auth/v1/signin')) {
        return http.Response(
            jsonEncode(<String, dynamic>{'access_token': 'tok'}), 200);
      }
      return http.Response(
        jsonEncode(<String, dynamic>{
          'code': 'DATABASE_42501',
          'message': 'row-level security'
        }),
        401,
      );
    });
    final c = CloudBaseClient(_cfg(), client: client);
    final r = await c.download();
    expect(r.ok, isFalse);
    expect(r.message, contains('权限'));
  });
}
