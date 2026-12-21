import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:youshu_app/data/models/app_update_models.dart';
import 'package:youshu_app/data/datasources/app_update_client_io.dart';

AppRelease _rel({int code = 81, String url = 'https://x.test/app.apk'}) =>
    AppRelease(
      versionCode: code,
      versionName: '1.7.7',
      url: url,
      notes: '测试更新\n· 新功能',
      size: 2 * 1024 * 1024,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppRelease 解析与版本比对', () {
    test('fromJson 正确读取字段并检查版本新旧', () {
      final rel = AppRelease.fromJson(<String, dynamic>{
        'versionCode': 81,
        'versionName': '1.7.7',
        'url': 'https://x.test/a.apk',
        'notes': '说明',
        'size': 1024 * 1024,
        'required': true,
      });
      expect(rel.versionCode, 81);
      expect(rel.isNewerThan(80), isTrue);
      expect(rel.isNewerThan(81), isFalse);
      expect(rel.isNewerThan(82), isFalse);
      expect(rel.required, isTrue);
      expect(rel.sizeLabel, '1.0 MB');
    });

    test('versionCode 为字符串也能解析', () {
      final rel = AppRelease.fromJson(<String, dynamic>{
        'versionCode': '82',
        'versionName': '1.7.8',
        'url': 'u',
      });
      expect(rel.versionCode, 82);
    });
  });

  group('AppUpdateClient.check', () {
    test('读取版本信息成功', () async {
      final client = AppUpdateClient(
        versionUrl: 'https://x.test/version.json',
        client: MockClient((req) async {
          return http.Response.bytes(
            utf8.encode(jsonEncode(_rel().toJsonForTest())),
            200,
          );
        }),
      );
      final r = await client.check();
      expect(r.ok, isTrue);
      expect(r.release!.versionCode, 81);
      client.close();
    });

    test('HTTP 500 返回中文错误', () async {
      final client = AppUpdateClient(
        versionUrl: 'https://x.test/version.json',
        client: MockClient((req) async => http.Response('err', 500)),
      );
      final r = await client.check();
      expect(r.ok, isFalse);
      expect(r.message, contains('500'));
      client.close();
    });

    test('字段不完整返回错误', () async {
      final client = AppUpdateClient(
        versionUrl: 'https://x.test/version.json',
        client: MockClient((req) async {
          return http.Response(jsonEncode({'versionCode': 0, 'url': ''}), 200);
        }),
      );
      final r = await client.check();
      expect(r.ok, isFalse);
      expect(r.message, contains('不完整'));
      client.close();
    });
  });

  group('AppUpdateClient.download', () {
    test('下载二进制写入文件并回调进度', () async {
      final bytes = List<int>.filled(200 * 1024, 7);
      final tmp = await Directory.systemTemp.createTemp('icost_dl_');
      final client = AppUpdateClient(
        client: MockClient((req) async {
          return http.Response.bytes(bytes, 200, headers: {
            'content-type': 'application/vnd.android.package-archive'
          });
        }),
        dirProvider: () async => tmp,
      );
      double? lastProgress;
      final r =
          await client.download(_rel(), onProgress: (p) => lastProgress = p);
      expect(r.ok, isTrue, reason: r.message);
      expect(r.apkPath, isNotNull);
      expect(lastProgress, isNotNull);
      expect(File(r.apkPath!).lengthSync(), bytes.length);
      client.close();
      tmp.deleteSync(recursive: true);
    });

    test('服务器 404 返回下载失败', () async {
      final client = AppUpdateClient(
        client: MockClient((req) async => http.Response('no', 404)),
      );
      final r = await client.download(_rel());
      expect(r.ok, isFalse);
      expect(r.message, contains('404'));
      client.close();
    });

    test('私有 APK：优先调用签名提供者拿地址再下载', () async {
      final tmp = await Directory.systemTemp.createTemp('icost_priv_');
      final bytes = List<int>.filled(200 * 1024, 3);
      final signedUrls = <Uri>[];
      final client = AppUpdateClient(
        client: MockClient((req) async {
          signedUrls.add(req.url);
          return http.Response.bytes(bytes, 200);
        }),
        dirProvider: () async => tmp,
      );
      final rel = AppRelease(
        versionCode: 82,
        versionName: '1.7.8',
        url: '',
        cloudObjectId: 'cloud://env.bucket/icost-apk/a.apk',
        notes: '',
        size: bytes.length,
      );
      expect(rel.isPrivate, isTrue);
      final r = await client.download(
        rel,
        signedUrlProvider: () async => 'https://storage.test/signed.apk?sign=x',
      );
      expect(r.ok, isTrue, reason: r.message);
      expect(signedUrls.single.toString(), contains('signed.apk'));
      client.close();
      tmp.deleteSync(recursive: true);
    });

    test('私有 APK：签名提供者返回 ERR 文案时直接失败', () async {
      final client = AppUpdateClient(
        client: MockClient((req) async => http.Response('x', 200)),
      );
      final rel = AppRelease(
        versionCode: 82,
        versionName: '1.7.8',
        url: '',
        cloudObjectId: 'cloud://env.bucket/a.apk',
        notes: '',
        size: 0,
      );
      final r = await client.download(
        rel,
        signedUrlProvider: () async => 'ERR:请先登录云账号',
      );
      expect(r.ok, isFalse);
      expect(r.message, contains('请先登录云账号'));
      expect(r.message, isNot(contains('ERR:')));
      client.close();
    });
  });
}

/// 测试辅助：把 AppRelease 序列化成云端 version.json 结构
extension _RelToJson on AppRelease {
  Map<String, dynamic> toJsonForTest() => <String, dynamic>{
        'versionCode': versionCode,
        'versionName': versionName,
        'url': url,
        'notes': notes,
        'size': size,
      };
}
