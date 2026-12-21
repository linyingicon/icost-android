import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:youshu_app/data/models/app_update_models.dart';

/// Web 端更新客户端：网页本身就是最新版，只保留「读取云端版本」能力，
/// 下载 / 安装安装包在浏览器里没有意义，直接返回提示。
class AppUpdateClient {
  final String versionUrl;
  final http.Client _client;

  AppUpdateClient({
    this.versionUrl = kDefaultVersionUrl,
    http.Client? client,
  }) : _client = client ?? http.Client();

  void close() => _client.close();

  /// 读取云端版本信息。任何失败都返回中文错误，不抛异常。
  Future<UpdateResult> check() async {
    try {
      final res = await _client.get(Uri.parse(versionUrl), headers: const {
        'Cache-Control': 'no-cache'
      }).timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return UpdateResult(false, '检查更新失败 · 服务器返回 ${res.statusCode}');
      }
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map) {
        return UpdateResult(false, '版本信息格式不对');
      }
      final rel = AppRelease.fromJson(Map<String, dynamic>.from(decoded));
      if (rel.versionCode <= 0) {
        return UpdateResult(false, '版本信息不完整');
      }
      return UpdateResult(true, '已获取云端版本', release: rel);
    } catch (e) {
      final s = e.toString();
      return UpdateResult(
          false, '检查更新失败：${s.length > 80 ? s.substring(0, 80) : s}');
    }
  }

  /// Web 端不支持下载安装包：提示用户直接刷新网页即可。
  Future<UpdateResult> download(
    AppRelease rel, {
    void Function(double progress)? onProgress,
    Future<String> Function()? signedUrlProvider,
    int? localCode,
    Future<String?> Function()? baseApkPathProvider,
  }) async {
    return UpdateResult(false, '网页端已是最新版本，无需下载安装包');
  }
}
