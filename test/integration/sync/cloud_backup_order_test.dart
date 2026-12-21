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

/// 构造备份包 payload，backups 按给定顺序原样写入（不排序），
/// 模拟云端存储顺序被自动同步替换槽位打乱的情况。
String _envelope(List<Map<String, dynamic>> backups) =>
    jsonEncode(<String, dynamic>{'icostBackups': 1, 'backups': backups});

Future<CloudBackupsResult> _listBackups(String payload) async {
  final client = MockClient((req) async {
    if (req.url.path.endsWith('/auth/v1/signin')) {
      return http.Response(
          jsonEncode(<String, dynamic>{'access_token': 'tok'}), 200);
    }
    return http.Response(
      jsonEncode([
        <String, dynamic>{
          'id': 'data',
          'payload': payload,
          'updated_at': '2026-12-06T09:00:00Z',
        }
      ]),
      200,
    );
  });
  return CloudBaseClient(_cfg(), client: client).listBackups();
}

String _p(String id) => jsonEncode(<String, dynamic>{
      'records': [
        {'id': id}
      ]
    });

void main() {
  test('云端备份乱序存储时，listBackups 按时间从新到旧返回，索引0为最近备份', () async {
    final env = _envelope([
      {'at': '2026-12-01T10:00:00Z', 'payload': _p('old')},
      {'at': '2026-12-03T10:00:00Z', 'payload': _p('mid')},
      {'at': '2026-12-05T10:00:00Z', 'payload': _p('new')},
    ]);
    final list = await _listBackups(env);
    expect(list.ok, isTrue, reason: list.message);
    expect(list.backups.length, 3);
    expect(list.backups[0].at, '2026-12-05T10:00:00Z');
    expect(list.backups[0].payload, _p('new'));
    expect(list.backups[1].at, '2026-12-03T10:00:00Z');
    expect(list.backups[2].at, '2026-12-01T10:00:00Z');
    expect(list.backups[0].index, 0);
    expect(list.backups[2].index, 2);
  });

  test('最新的自动备份排在索引0，手动备份按时间依次靠后', () async {
    final env = _envelope([
      {'at': '2026-12-04T10:00:00Z', 'payload': _p('m2')},
      {'at': '2026-12-06T10:00:00Z', 'payload': _p('auto'), 'auto': true},
      {'at': '2026-12-02T10:00:00Z', 'payload': _p('m1')},
    ]);
    final list = await _listBackups(env);
    expect(list.ok, isTrue, reason: list.message);
    expect(list.backups[0].auto, isTrue);
    expect(list.backups[0].at, '2026-12-06T10:00:00Z');
    expect(list.backups[1].at, '2026-12-04T10:00:00Z');
    expect(list.backups[2].at, '2026-12-02T10:00:00Z');
  });

  test('超过3份时保留时间最新的3份', () async {
    final env = _envelope([
      {'at': '2026-12-01T10:00:00Z', 'payload': _p('oldest')},
      {'at': '2026-12-05T10:00:00Z', 'payload': _p('newer')},
      {'at': '2026-12-02T10:00:00Z', 'payload': _p('old')},
      {'at': '2026-12-06T10:00:00Z', 'payload': _p('newest')},
    ]);
    final list = await _listBackups(env);
    expect(list.ok, isTrue, reason: list.message);
    expect(list.backups.length, 3);
    expect(list.backups.map((b) => b.at).toList(), [
      '2026-12-06T10:00:00Z',
      '2026-12-05T10:00:00Z',
      '2026-12-02T10:00:00Z',
    ]);
  });

  test('无时间字段的备份排在有时间的之后', () async {
    final env = _envelope([
      {'at': '', 'payload': _p('unknown')},
      {'at': '2026-12-05T10:00:00Z', 'payload': _p('new')},
    ]);
    final list = await _listBackups(env);
    expect(list.ok, isTrue, reason: list.message);
    expect(list.backups[0].payload, _p('new'));
    expect(list.backups[1].payload, _p('unknown'));
  });
}
