import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:youshu_app/data/datasources/cloudbase.dart';

/// 在线热更新（配置/数据层）：复用 CloudBase 账号与 HTTP 通道，拉取一份「远程配置包」，
/// 只更新预设数据（汇率、分类预设、文案），绝不覆盖用户的账单 / 账户 / 手动设置。
///
/// 云端表：icost_config(id, version, payload, updated_at)，固定行 id='config'。
/// payload 是一段 JSON 字符串，结构与 [RemoteConfigData.fromJson] 对应。
/// 之所以存成字符串：避开 CloudBase Strict EJSON 对数字/日期的包装，取回原样 decode 即可。
class RemoteConfigData {
  final int version;
  final String notice;
  final Map<String, double> rates;
  final List<Map<String, dynamic>> categories;

  const RemoteConfigData({
    required this.version,
    this.notice = '',
    this.rates = const <String, double>{},
    this.categories = const <Map<String, dynamic>>[],
  });

  factory RemoteConfigData.fromJson(Map<String, dynamic> j) {
    final rates = <String, double>{};
    final r = j['rates'];
    if (r is Map) {
      r.forEach((k, v) {
        if (v is num && v > 0) rates['$k'] = v.toDouble();
      });
    }
    final cats = <Map<String, dynamic>>[];
    final c = j['categories'];
    if (c is List) {
      for (final item in c) {
        if (item is Map) {
          final m = <String, dynamic>{};
          item.forEach((k, v) => m['$k'] = v);
          final id = '${m['id'] ?? ''}';
          final name = '${m['name'] ?? ''}';
          if (id.isNotEmpty && name.isNotEmpty) cats.add(m);
        }
      }
    }
    final v = j['version'];
    return RemoteConfigData(
      version: v is num ? v.round() : 0,
      notice: '${j['notice'] ?? ''}',
      rates: rates,
      categories: cats,
    );
  }

  /// 是否为空包（无版本号），用于识别云端尚未配置
  bool get isEmpty => version <= 0;
}

class RemoteFetchResult {
  final bool ok;
  final String message;
  final RemoteConfigData? data;
  const RemoteFetchResult(this.ok, this.message, {this.data});

  factory RemoteFetchResult.fail(String msg) => RemoteFetchResult(false, msg);
  factory RemoteFetchResult.success(RemoteConfigData d, String msg) =>
      RemoteFetchResult(true, msg, data: d);
}

/// 远程配置拉取器：登录 CloudBase → 查询配置行 → 解析 payload。
/// http.Client 可注入，便于用 MockClient 覆盖登录 / 查询 / 错误码。
class RemoteConfigFetcher {
  final CloudBaseConfig cfg;
  final http.Client _client;
  String? _token;

  RemoteConfigFetcher(this.cfg, {http.Client? client})
      : _client = client ?? http.Client();

  void close() => _client.close();

  String get _baseUrl => cfg.baseUrl;
  String get _signinUrl => '$_baseUrl/auth/v1/signin';
  String get _queryUrl =>
      '$_baseUrl/v1/rdb/rest/icost_config?id=eq.config&select=version,payload';

  Map<String, String> get _jsonHeaders => <String, String>{
        'Content-Type': 'application/json; charset=utf-8',
      };
  Map<String, String> get _authHeaders => <String, String>{
        ..._jsonHeaders,
        'Authorization': 'Bearer $_token',
      };

  Future<RemoteFetchResult> fetch() async {
    final loginErr = await _signIn();
    if (loginErr != null) return RemoteFetchResult.fail(loginErr);
    try {
      final res = await _client
          .get(Uri.parse(_queryUrl), headers: _authHeaders)
          .timeout(const Duration(seconds: 20));
      final decoded = _jsonOrNull(_decode(res.bodyBytes));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final rows = decoded;
        if (rows is List && rows.isNotEmpty) {
          final row = rows.first;
          if (row is Map) {
            final payload = row['payload'];
            final parsed = payload is String ? _jsonOrNull(payload) : payload;
            if (parsed is Map<String, dynamic>) {
              final data = RemoteConfigData.fromJson(parsed);
              if (data.isEmpty) {
                return RemoteFetchResult.fail('云端配置版本号无效');
              }
              return RemoteFetchResult.success(
                  data, '已获取云端配置 v${data.version}');
            }
            return RemoteFetchResult.fail('云端配置格式无法识别');
          }
        }
        return RemoteFetchResult.fail('云端还没有配置（先在后台发布一次配置）');
      }
      if (res.statusCode == 404) {
        return RemoteFetchResult.fail('云端还没有配置表');
      }
      if (res.statusCode == 401 || res.statusCode == 403) {
        return RemoteFetchResult.fail('没有读取配置的权限：请检查云端配置表的访问策略');
      }
      final msg = _errorMessage(decoded);
      return RemoteFetchResult.fail(msg.isNotEmpty
          ? '拉取配置失败：$msg（${res.statusCode}）'
          : '拉取配置失败 · 服务器返回 ${res.statusCode}');
    } catch (e) {
      return RemoteFetchResult.fail(_explain(e));
    }
  }

  Future<String?> _signIn() async {
    if (cfg.baseUrl.isEmpty) return '先填云开发环境 ID';
    if (cfg.username.trim().isEmpty || cfg.password.isEmpty) return '先填云账号和密码';
    try {
      final res = await _client
          .post(
            Uri.parse(_signinUrl),
            headers: <String, String>{
              ..._jsonHeaders,
              'x-device-id': cfg.deviceId
            },
            body: jsonEncode(<String, dynamic>{
              'username': cfg.username.trim(),
              'password': cfg.password,
            }),
          )
          .timeout(const Duration(seconds: 20));
      final decoded = _jsonOrNull(_decode(res.bodyBytes));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final m = decoded is Map ? decoded : <String, dynamic>{};
        final token = '${m['access_token'] ?? ''}';
        if (token.isEmpty) return '登录成功但没拿到令牌，稍后重试';
        _token = token;
        return null;
      }
      final msg = _errorMessage(decoded);
      return msg.isNotEmpty
          ? '云账号登录失败：$msg（${res.statusCode}）'
          : '云账号登录失败 · 服务器返回 ${res.statusCode}';
    } catch (e) {
      return _explain(e, prefix: '云账号登录失败');
    }
  }

  String _decode(List<int> bytes) {
    try {
      return utf8.decode(bytes, allowMalformed: true);
    } catch (_) {
      return '';
    }
  }

  dynamic _jsonOrNull(String text) {
    if (text.isEmpty) return null;
    try {
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }

  String _errorMessage(dynamic body) {
    final m = body is Map ? body : <String, dynamic>{};
    return '${m['message'] ?? ''}';
  }

  String _explain(Object e, {String prefix = '拉取配置失败'}) {
    final text = '$e';
    if (text.contains('SocketException') ||
        text.contains('Failed host lookup')) {
      return '$prefix：域名解析失败，检查手机是否联网、环境 ID 是否填对';
    }
    if (e is TimeoutException) return '$prefix：连接超时，换个网络或稍后重试';
    if (text.contains('HandshakeException') || text.contains('CERTIFICATE')) {
      return '$prefix：HTTPS 证书异常，检查网络环境';
    }
    return '$prefix：$text';
  }
}
