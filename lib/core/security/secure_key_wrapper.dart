import 'dart:io';

import 'package:flutter/services.dart';

/// 平台密钥封装通道：把本机数据密钥交给 Android Keystore 中的不可导出
/// AES 密钥加密后再落盘（`YSK2:` 前缀），数据密钥不再以明文长期保存。
abstract class SecureKeyChannel {
  Future<bool> isAvailable();
  Future<String?> wrap(String keyBase64);
  Future<String?> unwrap(String wrapped);
}

class _MethodChannelSecureKey implements SecureKeyChannel {
  static const MethodChannel _channel =
      MethodChannel('com.youshu.app/secure_key');

  @override
  Future<bool> isAvailable() async {
    try {
      return await _channel.invokeMethod<bool>('isAvailable') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> wrap(String keyBase64) async {
    try {
      return await _channel.invokeMethod<String>('wrap', <String, dynamic>{
        'key': keyBase64,
      });
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> unwrap(String wrapped) async {
    try {
      return await _channel.invokeMethod<String>(
          'unwrap', <String, dynamic>{'wrapped': wrapped});
    } catch (_) {
      return null;
    }
  }
}

/// 测试注入点：设置后即使不在 Android 上也走该实现的封装逻辑。
SecureKeyChannel? debugSecureKeyChannelOverride;

class SecureKeyWrapper {
  SecureKeyWrapper._();

  static final SecureKeyChannel _platform = _MethodChannelSecureKey();

  static SecureKeyChannel? get _active {
    final override = debugSecureKeyChannelOverride;
    if (override != null) return override;
    if (Platform.isAndroid) return _platform;
    return null;
  }

  static Future<bool> isAvailable() async {
    final ch = _active;
    if (ch == null) return false;
    try {
      return await ch.isAvailable();
    } catch (_) {
      return false;
    }
  }

  static Future<String?> wrap(String keyBase64) async {
    final ch = _active;
    if (ch == null) return null;
    try {
      return await ch.wrap(keyBase64);
    } catch (_) {
      return null;
    }
  }

  static Future<String?> unwrap(String wrapped) async {
    final ch = _active;
    if (ch == null) return null;
    try {
      return await ch.unwrap(wrapped);
    } catch (_) {
      return null;
    }
  }
}
