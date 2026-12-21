import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:youshu_app/data/datasources/webdav.dart';

void main() {
  test('WebDAV 传输安全校验：公众 HTTP 拒绝，HTTPS 与本机/局域网允许', () {
    final publicHttp = WebDavConfig(
        url: 'http://dav.example.com/dav',
        user: 'u',
        pass: 'p',
        path: 'a.json');
    expect(publicHttp.securityError, contains('仅支持 HTTPS'));

    final https = WebDavConfig(
        url: 'https://dav.example.com/dav',
        user: 'u',
        pass: 'p',
        path: 'a.json');
    expect(https.securityError, isNull);

    final noScheme = WebDavConfig(
        url: 'dav.example.com/dav', user: 'u', pass: 'p', path: 'a.json');
    expect(noScheme.baseUrl, startsWith('https://'));
    expect(noScheme.securityError, isNull);

    for (final url in <String>[
      'http://localhost:8080/dav',
      'http://127.0.0.1:8080/dav',
      'http://192.168.1.20:5005/dav',
      'http://10.0.0.5/dav',
      'http://172.20.1.2/dav',
      'http://nas.local/dav',
    ]) {
      final cfg = WebDavConfig(url: url, user: 'u', pass: 'p', path: 'a.json');
      expect(cfg.securityError, isNull, reason: url);
    }
    final otherPrivate = WebDavConfig(
        url: 'http://172.32.1.2/dav', user: 'u', pass: 'p', path: '');
    expect(otherPrivate.securityError, isNotNull);
  });

  test('WebDAV HTTP 公众地址：上传/下载/列表/测试连接均直接拒绝且不发请求', () async {
    var calls = 0;
    final mock = MockClient((req) async {
      calls++;
      return http.Response('should-not-request', 200);
    });
    final client = WebDavClient(
      WebDavConfig(
          url: 'http://public.example.com/dav',
          user: 'u',
          pass: 'super-secret',
          path: 'icost-sync.json'),
      client: mock,
    );
    expect((await client.test()).ok, isFalse);
    expect((await client.test()).message, contains('仅支持 HTTPS'));
    final up = await client.upload('{"records":[]}');
    expect(up.ok, isFalse);
    expect(up.message, contains('仅支持 HTTPS'));
    final auto = await client.uploadAuto('{"records":[]}');
    expect(auto.ok, isFalse);
    expect(auto.message, contains('仅支持 HTTPS'));
    final down = await client.downloadNewest();
    expect(down.ok, isFalse);
    expect(down.message, contains('仅支持 HTTPS'));
    final named = await client.downloadNamed('icost-sync.json');
    expect(named.ok, isFalse);
    final list = await client.listFolder();
    expect(list.ok, isFalse);
    expect(calls, 0, reason: '不安全的 HTTP 请求不得发出（避免明文泄露 Basic 凭据）');
  });
}
