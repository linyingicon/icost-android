import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:youshu_app/data/models/app_update_models.dart';
import 'package:youshu_app/data/datasources/app_update_client_io.dart';
import 'package:youshu_app/core/utils/bspatch.dart';

const _newSha =
    '2f6d382c82beb852b38bad01db729f51dcee0f0b3ee9304828d0cbab7b4039fb';

String _fixture(String name) => '${Directory.current.path}/test/fixtures/$name';

AppRelease _relWithPatch({required String patchUrl, String newSha = _newSha}) =>
    AppRelease(
      versionCode: 91,
      versionName: '1.8.1',
      url: 'https://x.test/full.apk',
      notes: '',
      size: 143360,
      patches: <String, dynamic>{
        '90': <String, dynamic>{
          'url': patchUrl,
          'size': 21069,
          'sha256': '',
          'newSha256': newSha,
        },
      },
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BsPatch 合成', () {
    test('old + patch 合成结果与 new 字节级一致', () {
      final old = File(_fixture('patch_old.bin')).readAsBytesSync();
      final patch = File(_fixture('patch_delta.bin')).readAsBytesSync();
      final expected = File(_fixture('patch_new.bin')).readAsBytesSync();
      final out = BsPatch.patch(old, patch);
      expect(out.length, expected.length);
      expect(out, expected);
    });

    test('合成进度回调达到 1.0', () {
      final old = File(_fixture('patch_old.bin')).readAsBytesSync();
      final patch = File(_fixture('patch_delta.bin')).readAsBytesSync();
      double? last;
      BsPatch.patch(old, patch, onProgress: (p) => last = p);
      expect(last, 1.0);
    });

    test('错误 magic 抛 BsPatchException', () {
      expect(
        () => BsPatch.patch(
          Uint8List(10),
          Uint8List.fromList(List<int>.filled(64, 0)),
        ),
        throwsA(isA<BsPatchException>()),
      );
    });
  });

  group('AppRelease 补丁清单解析', () {
    test('fromJson 读取 patches 并提供查询', () {
      final rel = AppRelease.fromJson(<String, dynamic>{
        'versionCode': 91,
        'versionName': '1.8.1',
        'url': 'u',
        'patches': <String, dynamic>{
          '90': <String, dynamic>{'url': 'p', 'size': 1},
        },
      });
      expect(rel.hasPatchFrom(90), isTrue);
      expect(rel.hasPatchFrom(89), isFalse);
      expect(rel.patchFrom(90)!['url'], 'p');
    });

    test('无 patches 时 hasPatchFrom 为 false', () {
      final rel = AppRelease(
        versionCode: 91,
        versionName: '1.8.1',
        url: 'u',
        notes: '',
        size: 0,
      );
      expect(rel.hasPatchFrom(90), isFalse);
    });
  });

  group('AppUpdateClient 增量下载', () {
    test('命中补丁时走增量，viaPatch=true 且输出为新版本', () async {
      final tmp = await Directory.systemTemp.createTemp('icost_inc_');
      final patchBytes = File(_fixture('patch_delta.bin')).readAsBytesSync();
      final client = AppUpdateClient(
        client: MockClient((req) async {
          if (req.url.toString().contains('delta')) {
            return http.Response.bytes(patchBytes, 200);
          }
          return http.Response.bytes(List<int>.filled(200 * 1024, 9), 200);
        }),
        dirProvider: () async => tmp,
      );
      final rel = _relWithPatch(patchUrl: 'https://x.test/delta.patch');
      final r = await client.download(
        rel,
        localCode: 90,
        baseApkPathProvider: () async => _fixture('patch_old.bin'),
      );
      expect(r.ok, isTrue, reason: r.message);
      expect(r.viaPatch, isTrue, reason: r.message);
      final out = File(r.apkPath!).readAsBytesSync();
      final expected = File(_fixture('patch_new.bin')).readAsBytesSync();
      expect(out, expected);
      client.close();
      tmp.deleteSync(recursive: true);
    });

    test('基准版本不存在时回退全量下载', () async {
      final tmp = await Directory.systemTemp.createTemp('icost_fb1_');
      final full = List<int>.filled(200 * 1024, 5);
      final client = AppUpdateClient(
        client: MockClient((req) async => http.Response.bytes(full, 200)),
        dirProvider: () async => tmp,
      );
      final rel = _relWithPatch(patchUrl: 'https://x.test/delta.patch');
      final r = await client.download(
        rel,
        localCode: 90,
        baseApkPathProvider: () async => '/nonexistent/path.apk',
      );
      expect(r.ok, isTrue, reason: r.message);
      expect(r.viaPatch, isFalse);
      expect(File(r.apkPath!).lengthSync(), full.length);
      client.close();
      tmp.deleteSync(recursive: true);
    });

    test('合成校验失败（错误 newSha256）时回退全量', () async {
      final tmp = await Directory.systemTemp.createTemp('icost_fb2_');
      final patchBytes = File(_fixture('patch_delta.bin')).readAsBytesSync();
      final full = List<int>.filled(200 * 1024, 6);
      final client = AppUpdateClient(
        client: MockClient((req) async {
          if (req.url.toString().contains('delta')) {
            return http.Response.bytes(patchBytes, 200);
          }
          return http.Response.bytes(full, 200);
        }),
        dirProvider: () async => tmp,
      );
      final rel = _relWithPatch(
        patchUrl: 'https://x.test/delta.patch',
        newSha: 'deadbeef',
      );
      final r = await client.download(
        rel,
        localCode: 90,
        baseApkPathProvider: () async => _fixture('patch_old.bin'),
      );
      expect(r.ok, isTrue, reason: r.message);
      expect(r.viaPatch, isFalse);
      expect(File(r.apkPath!).lengthSync(), full.length);
      client.close();
      tmp.deleteSync(recursive: true);
    });

    test('未传 localCode 时始终走全量（兼容旧调用）', () async {
      final tmp = await Directory.systemTemp.createTemp('icost_full_');
      final full = List<int>.filled(200 * 1024, 4);
      final client = AppUpdateClient(
        client: MockClient((req) async => http.Response.bytes(full, 200)),
        dirProvider: () async => tmp,
      );
      final rel = _relWithPatch(patchUrl: 'https://x.test/delta.patch');
      final r = await client.download(rel);
      expect(r.ok, isTrue);
      expect(r.viaPatch, isFalse);
      client.close();
      tmp.deleteSync(recursive: true);
    });
  });
}
