import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:youshu_app/data/models/app_update_models.dart';
// 直接引 IO 实现：走 app_update.dart 的条件导出会让分析器拿 web 版签名误报 dirProvider
import 'package:youshu_app/data/datasources/app_update_client_io.dart';

AppRelease _rel(String sha256) => AppRelease(
      versionCode: 82,
      versionName: '1.8.0',
      url: 'https://x.test/app.apk',
      notes: 'n',
      size: 200 * 1024,
      sha256: sha256,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('完整包 SHA256 正确时下载成功', () async {
    final bytes = List<int>.filled(200 * 1024, 7);
    final hash = sha256.convert(bytes).toString();
    final tmp = await Directory.systemTemp.createTemp('icost_sha_ok_');
    final client = AppUpdateClient(
      client: MockClient((req) async => http.Response.bytes(bytes, 200)),
      dirProvider: () async => tmp,
    );
    final r = await client.download(_rel(hash));
    expect(r.ok, isTrue, reason: r.message);
    expect(File(r.apkPath!).existsSync(), isTrue);
    client.close();
  });

  test('完整包 SHA256 不匹配时失败并删除文件', () async {
    final bytes = List<int>.filled(200 * 1024, 7);
    final tmp = await Directory.systemTemp.createTemp('icost_sha_bad_');
    final client = AppUpdateClient(
      client: MockClient((req) async => http.Response.bytes(bytes, 200)),
      dirProvider: () async => tmp,
    );
    final r = await client.download(_rel(
        '0000000000000000000000000000000000000000000000000000000000000000'));
    expect(r.ok, isFalse);
    expect(r.message.contains('SHA256'), isTrue);
    expect(
        tmp.listSync().whereType<File>().where((f) => f.path.endsWith('.apk')),
        isEmpty);
    client.close();
  });

  test('清单未提供 sha256 时保持旧行为（不阻断下载）', () async {
    final bytes = List<int>.filled(200 * 1024, 7);
    final tmp = await Directory.systemTemp.createTemp('icost_sha_none_');
    final client = AppUpdateClient(
      client: MockClient((req) async => http.Response.bytes(bytes, 200)),
      dirProvider: () async => tmp,
    );
    final r = await client.download(_rel(''));
    expect(r.ok, isTrue, reason: r.message);
    client.close();
  });

  test('fromJson 读取 sha256 并归一化为小写', () {
    final rel = AppRelease.fromJson(<String, dynamic>{
      'versionCode': 82,
      'versionName': '1.8.0',
      'url': 'u',
      'sha256': '  ABCDEF0123  ',
    });
    expect(rel.sha256, 'abcdef0123');
  });
}
