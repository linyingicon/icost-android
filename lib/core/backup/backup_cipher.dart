import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:pointycastle/export.dart';

/// 密码加密备份格式：`YSBK1:` + base64(salt[16] + nonce[12] + ciphertext+tag[16])。
///
/// - 密钥：PBKDF2-HMAC-SHA256(password, salt, iterations) → 32 字节；
/// - 明文先 gzip 压缩，再用 AES-256-GCM 认证加密；
/// - 每次加密生成独立随机 salt / nonce；错误密码、篡改、截断均返回 null。
class BackupCipher {
  BackupCipher._();

  static const String prefix = 'YSBK1:';
  static const int kdfIterations = 60000;
  static const int _saltLen = 16;
  static const int _nonceLen = 12;
  static const int _tagBits = 128;

  static bool isEncrypted(String text) => text.trimLeft().startsWith(prefix);

  static Uint8List _randomBytes(int n) {
    final rnd = Random.secure();
    return Uint8List.fromList(List<int>.generate(n, (_) => rnd.nextInt(256)));
  }

  static Uint8List _deriveKey(String password, Uint8List salt) {
    final d = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(salt, kdfIterations, 32));
    return d.process(Uint8List.fromList(utf8.encode(password)));
  }

  static String seal(String plain, String password) {
    final salt = _randomBytes(_saltLen);
    final nonce = _randomBytes(_nonceLen);
    final key = _deriveKey(password, salt);
    final compressed =
        const GZipEncoder().encodeBytes(utf8.encode(plain), level: 6);
    final cipher = GCMBlockCipher(AESEngine())
      ..init(true,
          AEADParameters(KeyParameter(key), _tagBits, nonce, Uint8List(0)));
    final out = cipher.process(compressed);
    final all = Uint8List(_saltLen + _nonceLen + out.length)
      ..setRange(0, _saltLen, salt)
      ..setRange(_saltLen, _saltLen + _nonceLen, nonce)
      ..setRange(_saltLen + _nonceLen, _saltLen + _nonceLen + out.length, out);
    return '$prefix${base64Encode(all)}';
  }

  static String? open(String stored, String password) {
    if (!isEncrypted(stored)) return null;
    try {
      final text = stored.trimLeft();
      final all = base64Decode(text.substring(prefix.length));
      if (all.length <= _saltLen + _nonceLen + 16) return null;
      final salt = Uint8List.sublistView(all, 0, _saltLen);
      final nonce = Uint8List.sublistView(all, _saltLen, _saltLen + _nonceLen);
      final body = Uint8List.sublistView(all, _saltLen + _nonceLen);
      final key = _deriveKey(password, salt);
      final cipher = GCMBlockCipher(AESEngine())
        ..init(false,
            AEADParameters(KeyParameter(key), _tagBits, nonce, Uint8List(0)));
      final bytes = cipher.process(body);
      if (bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b) {
        return utf8.decode(const GZipDecoder().decodeBytes(bytes));
      }
      return utf8.decode(bytes);
    } catch (_) {
      return null;
    }
  }
}
