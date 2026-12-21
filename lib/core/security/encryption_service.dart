import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:pointycastle/export.dart';

/// 本地数据文件加密（AES-256-GCM）。
///
/// 背景：账单数据此前是明文 JSON 落盘，`.bak`、每日快照、导出到「文件」App 的
/// 备份都能用任意文本编辑器直接读全部消费记录。这里把落盘内容加密，
/// 使「拿到数据文件但拿不到密钥」的人无法还原账单。
///
/// 密钥存放由 [loadOrCreateDataKey]（data_key.dart）负责：
/// 移动端写应用支持目录（与数据文件分目录），Web 端写 localStorage。
///
/// 格式：`YSC1:` + base64(nonce[12] + ciphertext + tag[16])。
/// 明文在加密前先做 gzip（写端新数据）；读取端通过明文首字节魔数
/// 0x1f 0x8b 自动识别压缩与历史未压缩的旧密文，保持旧数据完全兼容。
class DataCipher {
  DataCipher._(this._key);

  static const String sealedPrefix = 'YSC1:';
  static const int _nonceLen = 12;
  static const int _tagBits = 128;
  static const int keyBytes = 32;

  final Uint8List _key;

  /// 该文本是否为加密内容。老明文文件返回 false。
  static bool isSealed(String text) => text.startsWith(sealedPrefix);

  /// 生成一把新密钥（base64 文本，供密钥存储层持久化）。
  static String generateKey() => base64Encode(_randomBytes(keyBytes));

  static DataCipher fromKeyString(String base64Key) =>
      DataCipher._(Uint8List.fromList(base64Decode(base64Key)));

  /// 测试用：直接指定密钥字节。
  static DataCipher fromKeyBytes(List<int> key) =>
      DataCipher._(Uint8List.fromList(key));

  /// 从主数据密钥派生用途隔离的子密钥（如 SQLCipher 数据库密钥），
  /// 返回 64 位十六进制字符串（32 字节）。同一密钥/用途结果稳定。
  static String deriveSubkey(String base64Key, String purpose) {
    final hmac = crypto.Hmac(crypto.sha256, base64Decode(base64Key));
    final out = hmac.convert(utf8.encode('youshu-subkey:$purpose')).bytes;
    return out.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static Uint8List _randomBytes(int n) {
    final rnd = Random.secure();
    return Uint8List.fromList(List<int>.generate(n, (_) => rnd.nextInt(256)));
  }

  /// 加密为可直接落盘的文本。
  ///
  /// 明文先 gzip 压缩再 AES-256-GCM：账本 JSON 重复字段多，压缩后密文体积
  /// 与加解密耗时大幅下降（10 万条账单可减少约 80%~90% 加密字节）。
  String seal(String plain) {
    final nonce = _randomBytes(_nonceLen);
    final cipher = GCMBlockCipher(AESEngine())
      ..init(true,
          AEADParameters(KeyParameter(_key), _tagBits, nonce, Uint8List(0)));
    final compressed =
        const GZipEncoder().encodeBytes(utf8.encode(plain), level: 6);
    final out = cipher.process(compressed);
    final all = Uint8List(nonce.length + out.length)
      ..setRange(0, nonce.length, nonce)
      ..setRange(nonce.length, nonce.length + out.length, out);
    return '$sealedPrefix${base64Encode(all)}';
  }

  /// 解密。非加密文本原样返回（兼容老明文文件）；
  /// 密钥不匹配 / 内容被截断时返回 null，交由调用方按「损坏」处理。
  /// 兼容历史未压缩的 YSC1 密文：解密后按 gzip 魔数自动识别。
  String? open(String stored) {
    if (!isSealed(stored)) return stored;
    try {
      final all = base64Decode(stored.substring(sealedPrefix.length));
      if (all.length <= _nonceLen) return null;
      final nonce = all.sublist(0, _nonceLen);
      final body = all.sublist(_nonceLen);
      final cipher = GCMBlockCipher(AESEngine())
        ..init(false,
            AEADParameters(KeyParameter(_key), _tagBits, nonce, Uint8List(0)));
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
