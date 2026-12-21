import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// CloudBase（腾讯云开发）功能总开关。
///
/// 暂时停用时保持 false：App 不自动登录 / 不上传 / 不拉取 / 不做定时同步，
/// 云同步页与登录页的操作会直接提示「已暂时停用」，不会再发起任何网络请求。
/// 恢复时改回 true 即可，底层代码与既有登录态都保留。
const bool kCloudBaseEnabled = false;
const String kCloudBaseDisabledMessage = '云同步已暂时停用（CloudBase）';

/// 腾讯云开发 CloudBase 同步（HTTP API 直连，不引第三方 SDK）
///
/// 之所以走 HTTP API 而不是 cloudbase_flutter SDK：
///  - 复用项目已有的 http 依赖，APK 不增重；
///  - 可注入 http.Client，用 MockClient 覆盖登录 / 读写全流程；
///  - 只用到「用户名密码登录 + 文档数据库读写」三个接口，SDK 大部分能力用不到。
///
/// 数据流：整包 JSON 作为字符串存进一个文档；云端最多保留 3 份独立备份，
/// 新的在前，超出时覆盖日期最早的一份，恢复时可手动选择任意一份。
/// 存成字符串（而非展开成对象）是为了避开 CloudBase Strict EJSON 对数字/日期的包装
/// （如 {"$numberLong":"..."}），取回时原样 jsonDecode 即可。
class CloudBaseConfig {
  /// 云开发环境 ID（形如 xxx-1gabcdef）
  final String env;

  /// 用户名 / 密码（需先在控制台开通「用户名密码登录」并创建用户）
  final String username;
  final String password;

  /// 稳定设备 ID，登录时作为 x-device-id 传入
  final String deviceId;

  /// 'cn' 国内站 / 'intl' 国际站
  final String region;

  /// 集合名与文档 ID（固定文档，整包备份只占一条记录）
  final String collection;
  final String docId;

  static const String defaultCollection = 'icost_sync';
  static const String defaultDocId = 'data';

  CloudBaseConfig({
    required this.env,
    required this.username,
    required this.password,
    required this.deviceId,
    this.region = 'cn',
    this.collection = defaultCollection,
    this.docId = defaultDocId,
  });

  factory CloudBaseConfig.fromMap(Map<String, dynamic> m) {
    final user = '${m['username'] ?? ''}'.trim();
    final explicitDoc = '${m['docId'] ?? ''}'.trim();
    return CloudBaseConfig(
      env: '${m['env'] ?? ''}',
      username: user,
      password: '${m['password'] ?? ''}',
      deviceId: '${m['deviceId'] ?? ''}',
      region: '${m['region'] ?? 'cn'}',
      collection: '${m['collection'] ?? defaultCollection}',
      // 每个账号一份独立文档，避免换账号后互相覆盖
      docId: explicitDoc.isNotEmpty
          ? explicitDoc
          : (user.isEmpty ? defaultDocId : 'u:$user'),
    );
  }

  String get baseUrl {
    final e = env.trim();
    if (e.isEmpty) return '';
    return region == 'intl'
        ? 'https://$e.api.intl.tcloudbasegateway.com'
        : 'https://$e.api.tcloudbasegateway.com';
  }

  String get signinUrl => '$baseUrl/auth/v1/signin';

  /// PostgreSQL(PostgREST) 表根路径
  String get tableUrl => '$baseUrl/v1/rdb/rest/$collection';

  /// 查询本应用那一行：?id=eq.<账号文档>&select=payload,updated_at
  String get queryUrl =>
      '$tableUrl?id=eq.${Uri.encodeQueryComponent(docId)}&select=payload,updated_at';

  /// upsert：POST 到表根路径，配合 Prefer: resolution=merge-duplicates
  String get upsertUrl => tableUrl;

  String get regionLabel => region == 'intl' ? '国际站' : '国内站';
}

class CloudResult {
  final bool ok;
  final String message;
  final String? body;
  const CloudResult(this.ok, this.message, {this.body});
}

/// 云端的一份独立备份（最多保留 3 份，按时间从新到旧）
class CloudBackup {
  final int index;
  final String at;
  final int records;
  final int bytes;
  final String payload;

  /// 自动同步写出的槽位（不会挤占用户手动上传的备份）
  final bool auto;

  const CloudBackup({
    required this.index,
    required this.at,
    required this.records,
    required this.bytes,
    required this.payload,
    this.auto = false,
  });
}

class CloudBackupsResult {
  final bool ok;
  final String message;
  final List<CloudBackup> backups;

  const CloudBackupsResult(this.ok, this.message, {this.backups = const []});
}

class CloudBaseClient {
  final CloudBaseConfig cfg;
  final http.Client _client;

  /// 登录后缓存的 token（同一实例内复用，过期由 signIn 重新获取）
  String? _token;

  CloudBaseClient(this.cfg, {http.Client? client})
      : _client = client ?? http.Client();

  void close() => _client.close();

  /// 获取可用的 access_token（供在线更新换取私有 APK 的签名下载地址）。
  /// 返回 token；失败返回 null。
  Future<String?> accessToken() async {
    final err = await _signIn();
    return err == null ? _token : null;
  }

  /// 换取私有存储对象的临时签名下载地址。
  /// 成功返回带 sign 的 URL；失败返回以 'ERR:' 开头的错误文案。
  Future<String> signedDownloadUrl(String cloudObjectId) async {
    final err = await _signIn();
    if (err != null) return 'ERR:$err';
    try {
      final res = await _client
          .post(
            Uri.parse('${cfg.baseUrl}/v1/storages/get-objects-download-info'),
            headers: _authHeaders,
            body: jsonEncode(<dynamic>[
              <String, dynamic>{'cloudObjectId': cloudObjectId},
            ]),
          )
          .timeout(const Duration(seconds: 20));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return 'ERR:获取下载地址失败（${res.statusCode}）';
      }
      final decoded = _jsonOrNull(_decode(res.bodyBytes));
      if (decoded is List && decoded.isNotEmpty && decoded.first is Map) {
        final first = decoded.first as Map;
        final url = _str(first['downloadUrl']);
        if (url.isNotEmpty) return url;
        final msg = _str(first['message']);
        if (msg.isNotEmpty) return 'ERR:$msg';
      }
      return 'ERR:云端没有返回下载地址';
    } catch (e) {
      return 'ERR:获取下载地址失败：$e';
    }
  }

  Map<String, String> get _jsonHeaders => <String, String>{
        'Content-Type': 'application/json; charset=utf-8',
      };

  Map<String, String> get _authHeaders => <String, String>{
        'Content-Type': 'application/json; charset=utf-8',
        'Authorization': 'Bearer $_token',
      };

  /// 用户名密码登录，拿到 access_token。成功返回 null，失败返回可直接展示的错误。
  Future<String?> _signIn() async {
    if (cfg.baseUrl.isEmpty) return '先填云开发环境 ID';
    if (cfg.username.trim().isEmpty || cfg.password.isEmpty) return '先填账号和密码';
    try {
      final res = await _client
          .post(
            Uri.parse(cfg.signinUrl),
            headers: <String, String>{
              ..._jsonHeaders,
              'x-device-id': cfg.deviceId,
            },
            body: jsonEncode(<String, dynamic>{
              'username': cfg.username.trim(),
              'password': cfg.password,
            }),
          )
          .timeout(const Duration(seconds: 20));
      final body = _decode(res.bodyBytes);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final data = _asMap(_jsonOrNull(body));
        final token = _str(data['access_token']);
        if (token.isEmpty) return '登录成功但没拿到令牌，稍后重试';
        _token = token;
        return null;
      }
      final code = _errorCode(body);
      final msg = _errorMessage(body);
      if (res.statusCode == 401 ||
          res.statusCode == 403 ||
          code == 'INVALID_PARAM') {
        return '账号或密码不对，或控制台未开通「用户名密码登录」/用户未创建。';
      }
      if (msg.isNotEmpty) return '登录失败：$msg（${res.statusCode}）';
      return '登录失败 · 服务器返回 ${res.statusCode}';
    } catch (e) {
      return _explain(e, prefix: '登录失败');
    }
  }

  /// 测试连接：登录 + 读一次表，报告云端备份份数
  Future<CloudResult> test() async {
    final err = await _signIn();
    if (err != null) return CloudResult(false, err);
    final row = await _readRow();
    if (!row.ok) return CloudResult(false, row.message);
    if (row.backups.isEmpty) {
      return const CloudResult(true, '连接成功 · 云端还没有备份，可上传');
    }
    final newest = row.backups.first;
    return CloudResult(
        true,
        '连接成功 · 云端已有 ${row.backups.length} 份备份'
        '（最新 ${newest.records} 条记录），可上传或恢复');
  }

  /// 上传整包 JSON：最多保留 3 份独立备份；
  /// 已有 3 份时，新备份会覆盖日期最早的一份。
  ///
  /// [auto] 表示自动同步：写入专属「自动」槽位（已有就原地更新），
  /// 频繁的自动上传不会把用户手动保存的备份挤掉。
  Future<CloudResult> upload(String bodyText, {bool auto = false}) async {
    final err = await _signIn();
    if (err != null) return CloudResult(false, err);
    final row = await _readRow();
    if (!row.ok) return CloudResult(false, row.message);
    try {
      final now = DateTime.now().toUtc().toIso8601String();
      final entries = <Map<String, dynamic>>[];
      var replacedAuto = false;
      for (final b in row.backups) {
        if (auto && !replacedAuto && b.auto) {
          entries.add(<String, dynamic>{
            'at': now,
            'payload': bodyText,
            'auto': true,
          });
          replacedAuto = true;
          continue;
        }
        if (entries.length >= 3) break;
        entries.add(<String, dynamic>{
          'at': b.at,
          'payload': b.payload,
          if (b.auto) 'auto': true,
        });
      }
      if (!replacedAuto) {
        entries.insert(0, <String, dynamic>{
          'at': now,
          'payload': bodyText,
          if (auto) 'auto': true,
        });
      }
      final kept = entries.take(3).toList();
      final envelope = jsonEncode(<String, dynamic>{
        'icostBackups': 1,
        'backups': kept,
      });
      final res = await _client
          .post(
            Uri.parse(cfg.upsertUrl),
            headers: <String, String>{
              ..._authHeaders,
              'Prefer': 'resolution=merge-duplicates,return=minimal',
            },
            body: jsonEncode(<String, dynamic>{
              'id': cfg.docId,
              'payload': envelope,
              'updated_at': DateTime.now().toIso8601String(),
            }),
          )
          .timeout(const Duration(seconds: 30));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final size = utf8.encode(bodyText).length;
        return CloudResult(true,
            '已${auto ? '自动' : ''}上传到云开发 · 保留 ${kept.length} 份备份 · $size 字节');
      }
      final decoded = _decode(res.bodyBytes);
      final code = _errorCode(decoded);
      final msg = _errorMessage(decoded);
      if (res.statusCode == 404 || code == 'RESOURCE_NOT_FOUND') {
        return CloudResult(false, '云端还没有「${cfg.collection}」表，请先在控制台建表');
      }
      if (res.statusCode == 401 ||
          res.statusCode == 403 ||
          code.startsWith('DATABASE_42501')) {
        return CloudResult(
            false, '没有写入权限：检查「${cfg.collection}」表的 RLS 策略是否允许登录用户写入');
      }
      if (msg.isNotEmpty)
        return CloudResult(false, '上传失败：$msg（${res.statusCode}）');
      return CloudResult(false, '上传失败 · 服务器返回 ${res.statusCode}');
    } catch (e) {
      return CloudResult(false, _explain(e, prefix: '上传失败'));
    }
  }

  /// 列出云端所有备份（新的在前）。旧版单份备份会自动视为第 1 份。
  Future<CloudBackupsResult> listBackups() async {
    final err = await _signIn();
    if (err != null) return CloudBackupsResult(false, err);
    return _readRow();
  }

  /// 下载最新一份备份（兼容旧调用）
  Future<CloudResult> download() async {
    final list = await listBackups();
    if (!list.ok) return CloudResult(false, list.message);
    if (list.backups.isEmpty) {
      return const CloudResult(false, '云端还没有备份，先在另一台设备上传');
    }
    return CloudResult(true, '已读取云端最新备份', body: list.backups.first.payload);
  }

  /// 读取当前账号的备份；账号文档还没有数据时，兼容读取旧版共享的 data 行。
  Future<CloudBackupsResult> _readRow() async {
    final own = await _getRow(cfg.docId);
    if (!own.ok || own.backups.isNotEmpty) return own;
    if (cfg.docId != CloudBaseConfig.defaultDocId) {
      final legacy = await _getRow(CloudBaseConfig.defaultDocId);
      if (legacy.ok && legacy.backups.isNotEmpty) {
        final owner = _backupOwner(legacy.backups.first.payload);
        // 旧版共享行没有账号归属时按当前账号处理；有归属时必须匹配，避免串号
        if (owner.isEmpty || owner == cfg.username.trim()) return legacy;
      }
    }
    return own;
  }

  /// 从旧版备份里读取 settings.cloudbase.username，判断这份旧备份属于哪个账号
  String _backupOwner(String payload) {
    final decoded = _jsonOrNull(payload);
    if (decoded is Map) {
      final settings = decoded['settings'];
      if (settings is Map) {
        final cb = settings['cloudbase'];
        if (cb is Map) return _str(cb['username']).trim();
      }
    }
    return '';
  }

  Future<CloudBackupsResult> _getRow(String id) async {
    try {
      final url =
          '${cfg.tableUrl}?id=eq.${Uri.encodeQueryComponent(id)}&select=payload,updated_at';
      final res = await _client
          .get(Uri.parse(url), headers: _authHeaders)
          .timeout(const Duration(seconds: 20));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = _jsonOrNull(_decode(res.bodyBytes));
        final payload = _findPayload(decoded);
        if (payload == null) {
          return const CloudBackupsResult(true, '云端还没有备份');
        }
        final at = _findString(decoded, 'updated_at');
        final backups = _parseBackups(payload, fallbackAt: at);
        return CloudBackupsResult(true, '云端有 ${backups.length} 份备份',
            backups: backups);
      }
      if (res.statusCode == 404) {
        return CloudBackupsResult(false, '云端还没有「${cfg.collection}」表，请先在控制台建表');
      }
      if (res.statusCode == 401 || res.statusCode == 403) {
        return CloudBackupsResult(
            false, '没有读取权限：检查「${cfg.collection}」表的 RLS 策略是否允许登录用户读写');
      }
      final msg = _errorMessage(_decode(res.bodyBytes));
      return CloudBackupsResult(false,
          msg.isNotEmpty ? '读取失败：$msg' : '读取失败 · 服务器返回 ${res.statusCode}');
    } catch (e) {
      return CloudBackupsResult(false, _explain(e, prefix: '读取失败'));
    }
  }

  // ---- 解析辅助：兼容 CloudBase 响应外层 data 包裹与 Strict EJSON ----

  String _decode(List<int> bytes) {
    try {
      return utf8.decode(bytes, allowMalformed: true);
    } catch (_) {
      return '';
    }
  }

  Map<String, dynamic> _asMap(dynamic v) =>
      v is Map ? v.map((k, val) => MapEntry('$k', val)) : <String, dynamic>{};

  dynamic _jsonOrNull(String text) {
    if (text.isEmpty) return null;
    try {
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }

  String _errorCode(dynamic body) {
    final parsed = body is String ? _jsonOrNull(body) : body;
    final m = _asMap(parsed);
    return _str(m['code']);
  }

  String _errorMessage(dynamic body) {
    final parsed = body is String ? _jsonOrNull(body) : body;
    final m = _asMap(parsed);
    return _str(m['message'], '');
  }

  String _str(dynamic v, [String fallback = '']) => v == null ? fallback : '$v';

  /// 递归查找 payload 字符串字段（兼容 {"data":{...}} 等外层包裹）
  String? _findPayload(dynamic node) {
    if (node is String) {
      final parsed = _jsonOrNull(node);
      return parsed == null ? null : _findPayload(parsed);
    }
    if (node is Map) {
      for (final entry in node.entries) {
        final key = '${entry.key}';
        if (key == 'payload' && entry.value is String)
          return entry.value as String;
      }
      for (final value in node.values) {
        final found = _findPayload(value);
        if (found != null) return found;
      }
    } else if (node is List) {
      for (final value in node) {
        final found = _findPayload(value);
        if (found != null) return found;
      }
    }
    return null;
  }

  /// 把云端 payload 解析成最多 3 份备份；旧版单份 JSON 视为第 1 份。
  /// 按备份时间从新到旧排序：云端写入顺序可能被自动同步替换槽位打乱，
  /// 不能依赖存储顺序，索引 0 必须永远是最近一次备份。
  List<CloudBackup> _parseBackups(String payload, {String fallbackAt = ''}) {
    final decoded = _jsonOrNull(payload);
    if (decoded is Map &&
        decoded['icostBackups'] == 1 &&
        decoded['backups'] is List) {
      final raw = <Map<String, dynamic>>[];
      for (final item in (decoded['backups'] as List)) {
        if (item is! Map) continue;
        final p = item['payload'];
        if (p is! String || p.isEmpty) continue;
        raw.add(<String, dynamic>{
          'at': _str(item['at']),
          'payload': p,
          'auto': item['auto'] == true,
        });
      }
      if (raw.isEmpty) {
        // 能识别成备份包但内容全损坏时，不把整包误当成旧版备份
        return const <CloudBackup>[];
      }
      // 按时间降序；无时间的排最后，时间相同的保持云端原顺序。
      final order = <int>[for (var i = 0; i < raw.length; i++) i];
      order.sort((x, y) {
        final dx = DateTime.tryParse(raw[x]['at'] as String);
        final dy = DateTime.tryParse(raw[y]['at'] as String);
        if (dx == null && dy == null) return x.compareTo(y);
        if (dx == null) return 1;
        if (dy == null) return -1;
        final c = dy.compareTo(dx);
        return c != 0 ? c : x.compareTo(y);
      });
      final out = <CloudBackup>[];
      for (final i in order.take(3)) {
        final p = raw[i]['payload'] as String;
        out.add(CloudBackup(
          index: out.length,
          at: raw[i]['at'] as String,
          records: _recordCount(p) ?? 0,
          bytes: utf8.encode(p).length,
          payload: p,
          auto: raw[i]['auto'] == true,
        ));
      }
      return out;
    }
    return <CloudBackup>[
      CloudBackup(
        index: 0,
        at: fallbackAt,
        records: _recordCount(payload) ?? 0,
        bytes: utf8.encode(payload).length,
        payload: payload,
      ),
    ];
  }

  /// 递归查找指定字符串字段（用于取行上的 updated_at）
  String _findString(dynamic node, String key) {
    if (node is Map) {
      final v = node[key];
      if (v is String && v.isNotEmpty) return v;
      for (final value in node.values) {
        final found = _findString(value, key);
        if (found.isNotEmpty) return found;
      }
    } else if (node is List) {
      for (final value in node) {
        final found = _findString(value, key);
        if (found.isNotEmpty) return found;
      }
    }
    return '';
  }

  /// 从 payload 里读记录条数，仅用于状态提示；失败返回 null
  int? _recordCount(String payload) {
    final parsed = _jsonOrNull(payload);
    if (parsed is! Map) return null;
    final records = parsed['records'];
    if (records is List) return records.length;
    return null;
  }

  String _explain(Object e, {required String prefix}) {
    final text = '$e';
    if (text.contains('SocketException') ||
        text.contains('Failed host lookup')) {
      return '$prefix：域名解析失败，检查手机是否联网、环境 ID 是否填对（应为 xxx-xxx 形式，不是完整网址）';
    }
    if (e is TimeoutException) return '$prefix：连接超时，换个网络或稍后重试';
    if (text.contains('HandshakeException') || text.contains('CERTIFICATE')) {
      return '$prefix：HTTPS 证书异常，检查网络环境';
    }
    return '$prefix：$text';
  }
}

/// 内置云开发环境 ID：登录页不再让用户填写，统一使用它。
const String kDefaultCloudEnv = 'screeching-frog-d5fl0rxy356a5c9f';

/// 注册接口地址（云函数 icost_signup 经网关暴露，匿名可调用）。
const String kSignupUrl =
    'https://screeching-frog-d5fl0rxy356a5c9f-1251244144.ap-shanghai.app.tcloudbase.com/api/signup';

/// 注册结果。
class SignupResult {
  final bool ok;
  final String code;
  final String message;
  final String uid;

  const SignupResult(this.ok, this.code, this.message, {this.uid = ''});
}

/// App 内注册客户端：调用云端注册代理函数创建「用户名 + 密码」账号。
/// 可注入 http.Client 与 url，便于测试。
class CloudBaseSignup {
  final String url;
  final http.Client _client;

  CloudBaseSignup({String? url, http.Client? client})
      : url = url ?? kSignupUrl,
        _client = client ?? http.Client();

  void close() => _client.close();

  Future<SignupResult> signup({
    required String username,
    required String password,
    String nickName = '',
    String email = '',
  }) async {
    try {
      final res = await _client
          .post(
            Uri.parse(url),
            headers: <String, String>{
              'Content-Type': 'application/json; charset=utf-8',
            },
            body: jsonEncode(<String, dynamic>{
              'username': username.trim(),
              'password': password,
              'nickName': nickName.trim(),
              'email': email.trim(),
            }),
          )
          .timeout(const Duration(seconds: 25));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return SignupResult(false, 'HTTP_${res.statusCode}',
            '注册服务暂时不可用（${res.statusCode}），稍后重试');
      }
      dynamic decoded;
      try {
        decoded = jsonDecode(utf8.decode(res.bodyBytes));
      } catch (_) {
        return const SignupResult(false, 'BAD_RESPONSE', '注册服务返回异常，稍后重试');
      }
      if (decoded is! Map) {
        return const SignupResult(false, 'BAD_RESPONSE', '注册服务返回异常，稍后重试');
      }
      final ok = decoded['ok'] == true;
      return SignupResult(
        ok,
        '${decoded['code'] ?? ''}',
        '${decoded['message'] ?? (ok ? '注册成功' : '注册失败')}',
        uid: '${decoded['uid'] ?? ''}',
      );
    } on TimeoutException {
      return const SignupResult(false, 'TIMEOUT', '连接超时，换个网络或稍后重试');
    } catch (e) {
      return SignupResult(false, 'EXCEPTION', '注册失败：$e');
    }
  }
}
