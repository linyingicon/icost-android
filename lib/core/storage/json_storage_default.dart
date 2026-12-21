import 'package:youshu_app/core/storage/storage_manager.dart';

/// 非移动端 / 非浏览器环境的兜底（正常构建不会走到这里）
JsonStoreFile createJsonStore(String path, {String? keyPath}) =>
    throw UnsupportedError('当前平台不支持本地存储（$path）');
