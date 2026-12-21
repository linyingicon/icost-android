import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:youshu_app/features/backup_sync/data/wechat_auth.dart';

class _MockClient extends http.BaseClient {
  final int status;
  final String body;
  _MockClient(this.body, this.status);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(
      Stream<List<int>>.fromIterable(<List<int>>[utf8.encode(body)]),
      status,
      headers: <String, String>{'content-type': 'application/json'},
    );
  }
}

Future<WechatCode> _okAuthorize() async => const WechatCode('code_123');

void main() {
  test('未配置 AppID 时 bind 返回 NOT_CONFIGURED，不发网络请求', () async {
    final auth = WechatAuth(
      appId: '',
      authorize: _okAuthorize,
      client: _MockClient('{}', 200),
    );
    final r = await auth.bind();
    expect(r.ok, isFalse);
    expect(r.code, 'NOT_CONFIGURED');
    expect(r.bind, isNull);
    auth.close();
  });

  test('授权被取消时返回 CANCELLED，不发网络请求', () async {
    final auth = WechatAuth(
      appId: 'wx_appid',
      authorize: () async =>
          throw const WechatAuthException('CANCELLED', '已取消'),
      client: _MockClient('{}', 200),
    );
    final r = await auth.bind();
    expect(r.ok, isFalse);
    expect(r.code, 'CANCELLED');
    auth.close();
  });

  test('code 换 openid 成功返回绑定信息', () async {
    final body = jsonEncode(<String, dynamic>{
      'ok': true,
      'code': 'OK',
      'message': '微信绑定成功',
      'wechat': <String, dynamic>{
        'openid': 'o-abc123',
        'nickname': '微信用户',
        'boundAt': '2026-11-30T00:00:00.000Z',
      },
    });
    final auth = WechatAuth(
      appId: 'wx_appid',
      authorize: _okAuthorize,
      client: _MockClient(body, 200),
    );
    final r = await auth.bind();
    expect(r.ok, isTrue);
    expect(r.bind!.openid, 'o-abc123');
    expect(r.bind!.nickname, '微信用户');
    auth.close();
  });

  test('云函数返回 ok=false 时透传错误码', () async {
    final body = jsonEncode(<String, dynamic>{
      'ok': false,
      'code': 'WX_40029',
      'message': '微信授权失败：invalid code',
    });
    final auth = WechatAuth(
      appId: 'wx_appid',
      authorize: _okAuthorize,
      client: _MockClient(body, 200),
    );
    final r = await auth.bind();
    expect(r.ok, isFalse);
    expect(r.code, 'WX_40029');
    auth.close();
  });

  test('HTTP 500 返回服务不可用', () async {
    final auth = WechatAuth(
      appId: 'wx_appid',
      authorize: _okAuthorize,
      client: _MockClient('oops', 500),
    );
    final r = await auth.bind();
    expect(r.ok, isFalse);
    expect(r.code, 'HTTP_500');
    auth.close();
  });

  test('WechatBind 序列化往返', () {
    final b = WechatBind(openid: 'o1', nickname: 'n', boundAt: 't');
    expect(WechatBind.fromMap(b.toMap()).openid, 'o1');
    expect(WechatBind.fromMap(b.toMap()).nickname, 'n');
  });
}
