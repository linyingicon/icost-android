import 'package:web/web.dart' as web;

import 'package:youshu_app/core/security/encryption_service.dart';

/// 浏览器端密钥存储：localStorage 单独一个键，与数据键分开。
({String key, bool created}) loadOrCreateDataKey(String keyPath) {
  final ls = web.window.localStorage;
  final existing = ls.getItem('icost:data_key');
  if (existing != null && existing.isNotEmpty) {
    return (key: existing, created: false);
  }
  final key = DataCipher.generateKey();
  ls.setItem('icost:data_key', key);
  return (key: key, created: true);
}

Future<({String key, bool created})> loadOrCreateDataKeyAsync(
        String keyPath) async =>
    loadOrCreateDataKey(keyPath);
