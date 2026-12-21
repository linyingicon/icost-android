import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:youshu_app/core/security/encryption_service.dart';
import 'package:youshu_app/core/security/secure_key_wrapper.dart';

/// 密钥文件前缀：后面是 Android Keystore AES-GCM 封装后的密文。
const String kKeystoreKeyPrefix = 'YSK2:';

bool _isValidKey(String text) {
  try {
    return base64Decode(text.trim()).length == DataCipher.keyBytes;
  } catch (_) {
    return false;
  }
}

void _writeKeySync(File f, String text) {
  final tmp = File('${f.path}.tmp');
  tmp.parent.createSync(recursive: true);
  tmp.writeAsStringSync(text, flush: true);
  tmp.renameSync(f.path);
}

Future<void> _writeKeyAsync(File f, String text) async {
  final tmp = File('${f.path}.tmp');
  await tmp.parent.create(recursive: true);
  await tmp.writeAsString(text, flush: true);
  await tmp.rename(f.path);
}

/// 读取或创建本地数据密钥（同步路径）。
///
/// 说明：`YSK2:` 密钥由 Android Keystore 保护，必须使用
/// [loadOrCreateDataKeyAsync] 异步解封；同步接口只兼容历史明文密钥文件，
/// 遇到 Keystore 封装密钥时直接抛错，绝不重新生成新密钥覆盖原数据。
({String key, bool created}) loadOrCreateDataKey(String keyPath) {
  final f = File(keyPath);
  if (f.existsSync()) {
    final String text;
    try {
      text = f.readAsStringSync().trim();
    } catch (e) {
      // 文件存在但读不出来（磁盘错误 / 非法编码）：抛错并保留原文件，
      // 绝不生成新密钥覆盖，否则已有密文数据与备份将永久不可解密。
      throw StateError('本机加密密钥文件读取失败（已保留原文件）：$e');
    }
    if (text.startsWith(kKeystoreKeyPrefix)) {
      throw StateError('数据密钥由 Android Keystore 保护，请使用异步加载');
    }
    if (!_isValidKey(text)) {
      // 空文件 / 非法内容：同样不能覆盖。
      throw StateError('本机加密密钥文件格式无效（已保留原文件，未覆盖）');
    }
    return (key: text, created: false);
  }
  final key = DataCipher.generateKey();
  try {
    _writeKeySync(f, key);
  } catch (_) {
    // 写不进密钥文件时不阻断运行，但下次启动将无法解密，
    // 由界面的只读保护提示用户尽快导出备份。
  }
  return (key: key, created: true);
}

/// 读取或创建本地数据密钥（应用主路径，异步）。
///
/// Android 上优先通过 Android Keystore 封装/解封，密钥文件只保存
/// `YSK2:` 密文；旧版明文密钥首次读取时自动升级为 Keystore 封装。
/// 解封失败或密钥文件非法时抛错并保留原文件，不生成新密钥覆盖。
Future<({String key, bool created})> loadOrCreateDataKeyAsync(
    String keyPath) async {
  final f = File(keyPath);
  String? existing;
  if (await f.exists()) {
    try {
      existing = (await f.readAsString()).trim();
    } catch (e) {
      // 文件存在但读取失败：抛错并保留原文件，绝不生成新密钥覆盖。
      throw StateError('本机加密密钥文件读取失败（已保留原文件）：$e');
    }
  }
  if (existing != null && existing.isNotEmpty) {
    if (existing.startsWith(kKeystoreKeyPrefix)) {
      final wrapped = existing.substring(kKeystoreKeyPrefix.length);
      final key = await SecureKeyWrapper.unwrap(wrapped);
      if (key == null || !_isValidKey(key)) {
        throw StateError('Android Keystore 中的数据密钥无法解封（原密钥文件已保留，未生成新密钥覆盖）');
      }
      return (key: key.trim(), created: false);
    }
    if (_isValidKey(existing)) {
      // 历史明文密钥：Android 上尝试无感升级为 Keystore 封装。
      if (await SecureKeyWrapper.isAvailable()) {
        final wrapped = await SecureKeyWrapper.wrap(existing);
        if (wrapped != null && wrapped.isNotEmpty) {
          try {
            await _writeKeyAsync(f, '$kKeystoreKeyPrefix$wrapped');
          } catch (_) {
            // 升级写盘失败不阻断本次使用，下次启动再试。
          }
        }
      }
      return (key: existing, created: false);
    }
    throw StateError('本机加密密钥文件格式无效（已保留原文件，未覆盖）');
  }
  // 文件存在但内容为空：属于异常密钥文件，不能当成「首次启动」重新生成覆盖。
  if (existing != null) {
    throw StateError('本机加密密钥文件为空（已保留原文件，未覆盖）');
  }
  final key = DataCipher.generateKey();
  var stored = key;
  if (await SecureKeyWrapper.isAvailable()) {
    final wrapped = await SecureKeyWrapper.wrap(key);
    if (wrapped != null && wrapped.isNotEmpty) {
      stored = '$kKeystoreKeyPrefix$wrapped';
    }
  }
  await _writeKeyAsync(f, stored);
  return (key: key, created: true);
}
