import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/core/logging/app_logger.dart';
import 'package:youshu_app/core/logging/log_config.dart';
import 'package:youshu_app/core/backup/backup_service.dart';
import 'package:youshu_app/core/security/encryption_service.dart';
import 'package:youshu_app/data/models/models.dart';

void main() {
  group('AES-256-GCM 本地加密审计', () {
    test('密钥长度为 32 字节（AES-256），随机生成不重复', () {
      final a = DataCipher.generateKey();
      final b = DataCipher.generateKey();
      expect(base64Decode(a).length, 32);
      expect(base64Decode(b).length, 32);
      expect(a, isNot(b));
    });

    test('加密格式 YSC1、随机 nonce、可往返解密', () {
      final cipher = DataCipher.fromKeyString(DataCipher.generateKey());
      final plain = jsonEncode({
        'records': [
          for (var i = 0; i < 20; i++) {'id': '$i'}
        ]
      });
      final c1 = cipher.seal(plain);
      final c2 = cipher.seal(plain);
      expect(DataCipher.isSealed(c1), isTrue);
      expect(c1, isNot(c2), reason: '每次加密使用独立随机 nonce');
      expect(cipher.open(c1), plain);
      expect(cipher.open(c2), plain);
      expect(c1.contains('"records"'), isFalse, reason: '密文文本中不应包含明文内容');
    });

    test('错误密钥 / 篡改密文 / 截断密文均认证失败返回 null', () {
      final key = DataCipher.generateKey();
      final other = DataCipher.generateKey();
      final cipher = DataCipher.fromKeyString(key);
      final sealed = cipher.seal('{"records":[{"note":"午餐"}]}');

      expect(DataCipher.fromKeyString(other).open(sealed), isNull);
      final raw = sealed.substring(DataCipher.sealedPrefix.length);
      final bytes = base64Decode(raw);
      final flip = List<int>.from(bytes)..[bytes.length - 1] ^= 0x01;
      expect(cipher.open('YSC1:${base64Encode(flip)}'), isNull);
      expect(cipher.open('YSC1:${base64Encode(bytes.sublist(0, 12))}'), isNull);
      expect(cipher.open('YSC1:not-base64%%%'), isNull);
    });

    test('兼容历史未压缩 YSC1 密文（旧版本数据可直接解密）', () {
      final keyB64 = DataCipher.generateKey();
      final key = base64Decode(keyB64);
      const plain = '{"records":[{"id":"old","note":"旧数据"}]}';
      final nonce = Uint8List.fromList(List<int>.generate(12, (i) => i + 1));
      final cipher = GCMBlockCipher(AESEngine())
        ..init(
            true,
            AEADParameters(KeyParameter(Uint8List.fromList(key)), 128, nonce,
                Uint8List(0)));
      final out = cipher.process(Uint8List.fromList(utf8.encode(plain)));
      final all = Uint8List(nonce.length + out.length)
        ..setRange(0, nonce.length, nonce)
        ..setRange(nonce.length, nonce.length + out.length, out);
      final legacySealed = 'YSC1:${base64Encode(all)}';
      expect(DataCipher.fromKeyString(keyB64).open(legacySealed), plain);
    });

    test('旧明文 JSON 兼容读取（非 YSC1 原样返回）', () {
      final cipher = DataCipher.fromKeyString(DataCipher.generateKey());
      const legacy = '{"version":1,"records":[]}';
      expect(cipher.open(legacy), legacy);
      expect(DataCipher.isSealed(legacy), isFalse);
    });
  });

  group('日志与凭据脱敏', () {
    test('日志脱敏覆盖密码 / token / 中文密钥', () {
      const text =
          'password=abc123 token:xyz Authorization: Bearer eyJabc.def.ghi 密码：1234 密钥:KEY';
      final out = AppLogConfig.redactSensitive(text);
      expect(out.contains('abc123'), isFalse);
      expect(out.contains('eyJabc.def.ghi'), isFalse);
      expect(out.contains('1234'), isFalse);
      expect(out.contains('KEY'), isFalse);
    });

    test('日志环形缓存只保留脱敏后的内容', () {
      AppLogger.clearRecent();
      AppLogger.info('登录 password=secret123 success', scope: 'test');
      expect(AppLogger.recent.last.message.contains('secret123'), isFalse);
      expect(AppLogger.recent.last.message.contains('***'), isTrue);
    });

    test('导出备份清除本机锁屏、云同步与 WebDAV 凭据', () {
      final st = IcostState.fromJson(<String, dynamic>{
        'records': <dynamic>[],
        'settings': <String, dynamic>{
          'pin': '1234',
          'password': true,
          'faceId': true,
          'cloudbase': <String, dynamic>{
            'env': 'env-1',
            'username': 'u',
            'password': 'cloud-secret',
            'loggedIn': true,
            'autoSync': true,
          },
          'webdav': <String, dynamic>{
            'url': 'https://dav.example.com',
            'user': 'u',
            'pass': 'dav-secret',
            'autoSync': true,
          },
        },
      });
      final out = Exporter.json(st);
      expect(out.contains('1234'), isFalse);
      expect(out.contains('cloud-secret'), isFalse);
      expect(out.contains('dav-secret'), isFalse);
      final map = jsonDecode(out) as Map<String, dynamic>;
      final s = map['settings'] as Map<String, dynamic>;
      expect(s['password'], isFalse);
      expect(s['faceId'], isFalse);
      final cb = s['cloudbase'] as Map<String, dynamic>;
      expect(cb['loggedIn'], isFalse);
      expect(cb['env'], 'env-1');
      final wd = s['webdav'] as Map<String, dynamic>;
      expect(wd['url'], 'https://dav.example.com');
    });
  });
}
