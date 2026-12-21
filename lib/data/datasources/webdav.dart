import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// WebDAV 单文件同步：与 Web 端同名语义（GET 测试/下载，PUT 上传）
///
/// 坚果云等网盘不允许直接在 WebDAV 根目录写文件（PUT 会返回 404），
/// 因此统一在根目录下先建一个默认文件夹（[defaultFolder]），备份文件放在文件夹内。
/// 创建文件夹用 WebDAV 标准的 MKCOL 方法。
class WebDavConfig {
  /// 默认备份文件夹名（自动创建，无需用户手填）
  static const String defaultFolder = 'iCost';

  final String url;
  final String user;
  final String pass;
  final String path;
  final String folder;

  WebDavConfig({
    required this.url,
    required this.user,
    required this.pass,
    required this.path,
    this.folder = defaultFolder,
  });

  factory WebDavConfig.fromMap(Map<String, dynamic> m) => WebDavConfig(
        url: '${m['url'] ?? ''}',
        user: '${m['user'] ?? ''}',
        pass: '${m['pass'] ?? ''}',
        path: '${(m['path'] ?? 'icost-sync.json')}',
        folder: '${(m['folder'] ?? defaultFolder)}',
      );

  /// 规范化后的服务器根地址（去掉尾斜杠、补 https）
  String get baseUrl {
    var base = url.trim();
    if (base.isEmpty) return '';
    if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(base))
      base = 'https://$base';
    return base.replaceAll(RegExp(r'/+$'), '');
  }

  /// 是否为合法 IPv4 字面量（四段 0-255 十进制数字）。
  /// 用严格解析代替 startsWith 前缀匹配，避免 `10.attacker.com` 这类
  /// 公网域名被误判成局域网地址而放行明文 HTTP。
  bool _isIpv4Literal(String h) {
    final parts = h.split('.');
    if (parts.length != 4) return false;
    for (final p in parts) {
      if (p.isEmpty || p.length > 3) return false;
      if (p.length > 1 && p.startsWith('0')) return false;
      final n = int.tryParse(p);
      if (n == null || n < 0 || n > 255) return false;
    }
    return true;
  }

  /// 本机/局域网地址（允许 HTTP 的受信任场景）。
  bool _isLocalHost(String host) {
    final h = host.toLowerCase().replaceAll('[', '').replaceAll(']', '');
    if (h.isEmpty) return false;
    if (h == 'localhost' || h == '::1') return true;
    if (_isIpv4Literal(h)) {
      final p = h.split('.').map(int.parse).toList();
      if (p[0] == 127) return true; // 回环
      if (p[0] == 10) return true; // 10.0.0.0/8
      if (p[0] == 192 && p[1] == 168) return true; // 192.168.0.0/16
      if (p[0] == 172 && p[1] >= 16 && p[1] <= 31) return true; // 172.16.0.0/12
      if (p[0] == 169 && p[1] == 254) return true; // 链路本地
      return false;
    }
    // mDNS / 局域网保留域名：只有真正的主机名才放行。
    return h.endsWith('.local') || h.endsWith('.lan');
  }

  /// 传输安全校验：除本机/局域网地址外，禁止 HTTP 明文发送 Basic 凭据与备份。
  /// 返回 null 表示安全可用；否则为可直接展示的错误原因。
  String? get securityError {
    final base = baseUrl;
    if (base.isEmpty) return null;
    final uri = Uri.tryParse(base);
    if (uri == null || uri.host.isEmpty) return 'WebDAV 服务器地址格式不正确';
    if (uri.scheme == 'https') return null;
    if (uri.scheme != 'http') return 'WebDAV 仅支持 HTTPS 地址';
    if (_isLocalHost(uri.host)) return null;
    return 'WebDAV 仅支持 HTTPS（当前为明文 HTTP，会明文传输账号密码与备份数据）';
  }

  /// 备份文件夹 URL（根地址 + 文件夹名）
  String get folderUrl {
    final base = baseUrl;
    if (base.isEmpty) return '';
    final f = folder.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    return f.isEmpty ? base : '$base/$f';
  }

  String get fileName {
    final file = path.replaceAll(RegExp(r'^/+'), '');
    return file.isEmpty ? 'icost-sync.json' : file;
  }

  /// 自动同步的槽位文件名：icost-sync-auto-1.json ～ -auto-3.json。
  /// 手动上传仍用 [fileName]，自动备份不会挤掉手动备份。
  String autoFileName(int slot) {
    final file = fileName;
    final dot = file.lastIndexOf('.');
    final stem = dot > 0 ? file.substring(0, dot) : file;
    final ext = dot > 0 ? file.substring(dot) : '';
    return '$stem-auto-${slot + 1}$ext';
  }

  List<String> get autoFileNames => <String>[
        autoFileName(0),
        autoFileName(1),
        autoFileName(2),
      ];

  int? autoSlotOfName(String name) {
    for (var i = 0; i < 3; i++) {
      if (name == autoFileName(i)) return i;
    }
    return null;
  }

  /// 新路径：根地址/iCost/文件名（上传、下载优先用这个）
  String get fileUrl {
    final folder = folderUrl;
    if (folder.isEmpty) return '';
    return '$folder/$fileName';
  }

  String autoFileUrl(int slot) {
    final folder = folderUrl;
    if (folder.isEmpty) return '';
    return '$folder/${autoFileName(slot)}';
  }

  /// 旧路径：根地址/文件名（兼容早期版本直接放根目录的备份，仅下载回退用）
  String get legacyFileUrl {
    final base = baseUrl;
    if (base.isEmpty) return '';
    return '$base/$fileName';
  }

  Map<String, String> get headers {
    final h = <String, String>{
      'Content-Type': 'application/json; charset=utf-8'
    };
    if (user.isNotEmpty) {
      h['Authorization'] = 'Basic ${base64Encode(utf8.encode('$user:$pass'))}';
    }
    return h;
  }
}

class DavResult {
  final bool ok;
  final String message;
  final String? body;

  /// 自动备份实际写入的槽位（0..2），仅 uploadAuto 使用。
  final int? slot;

  DavResult(this.ok, this.message, {this.body, this.slot});
}

/// WebDAV 文件夹里的一个文件（PROPFIND 解析结果）
class DavFileInfo {
  final String name;
  final DateTime? modified;
  final int bytes;

  const DavFileInfo({required this.name, this.modified, this.bytes = 0});
}

/// PROPFIND 列表结果。ok=false 表示服务器不支持/请求失败，调用方应回退到本地槽位记录。
class DavListing {
  final bool ok;
  final String message;
  final List<DavFileInfo> files;

  const DavListing(this.ok, this.message, {this.files = const []});
}

/// WebDAV 备份统一排序：服务器修改时间从新到旧，没有时间的排最后。
/// 时间相同时按文件名排，保证列表顺序稳定（第一条永远是最新的一份）。
List<DavFileInfo> sortDavFilesNewestFirst(Iterable<DavFileInfo> files) {
  final out = List<DavFileInfo>.from(files);
  out.sort((a, b) {
    final da = a.modified;
    final db = b.modified;
    if (da == null && db == null) return a.name.compareTo(b.name);
    if (da == null) return 1;
    if (db == null) return -1;
    final byTime = db.compareTo(da);
    return byTime != 0 ? byTime : a.name.compareTo(b.name);
  });
  return out;
}

class WebDavClient {
  final WebDavConfig cfg;
  final http.Client _client;

  WebDavClient(this.cfg, {http.Client? client})
      : _client = client ?? http.Client();

  /// 创建备份文件夹（MKCOL，幂等）。返回 null 表示成功，否则为错误信息。
  /// 坚果云对已存在的文件夹返回 405 Method Not Allowed，视为成功。
  Future<String?> ensureFolder() async {
    final insecure = cfg.securityError;
    if (insecure != null) return insecure;
    final folder = cfg.folderUrl;
    if (folder.isEmpty) return '先填 WebDAV 服务器地址';
    try {
      final req = http.Request('MKCOL', Uri.parse(folder));
      req.headers.addAll(cfg.headers);
      final res = await _client.send(req).timeout(const Duration(seconds: 20));
      // 必须读取响应体，否则连接可能不释放
      await res.stream.drain<void>();
      final code = res.statusCode;
      // 201 创建成功 / 204 / 2xx / 405 已存在 / 409 父路径问题但通常已存在
      if ((code >= 200 && code < 300) || code == 405 || code == 409)
        return null;
      if (code == 401 || code == 403) return '账号或密码不对，无权创建备份文件夹';
      return '创建备份文件夹失败 · 服务器返回 $code';
    } catch (e) {
      return _explain(e, prefix: '创建备份文件夹失败');
    }
  }

  Future<http.Response> _get(String url, {Duration? timeout}) => _client
      .get(Uri.parse(url), headers: cfg.headers)
      .timeout(timeout ?? const Duration(seconds: 30));

  Future<http.Response> _put(String url, String body) => _client
      .put(Uri.parse(url), headers: cfg.headers, body: body)
      .timeout(const Duration(seconds: 30));

  Future<DavResult> test() async {
    final insecure = cfg.securityError;
    if (insecure != null) return DavResult(false, insecure);
    if (cfg.baseUrl.isEmpty) return DavResult(false, '先填 WebDAV 服务器地址');
    // 测试时先建文件夹，确保后续上传不会 404
    final folderErr = await ensureFolder();
    if (folderErr != null) return DavResult(false, folderErr);
    // 先看手动 + 3 份自动备份；只有自动备份时也能正确提示
    final backups = await listBackups();
    if (backups.isNotEmpty) {
      return DavResult(true,
          '连接成功 · 云端已有 ${backups.length} 份备份（最新 ${backups.first.name}），可上传或恢复');
    }
    final url = cfg.fileUrl;
    try {
      final res = await _get(url, timeout: const Duration(seconds: 20));
      if (res.statusCode == 401 || res.statusCode == 403) {
        return DavResult(false, '连上了服务器，但账号或密码不对');
      }
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return DavResult(true, '连接成功 · 云端已有备份（${res.body.length} 字节），可上传或恢复');
      }
      if (res.statusCode == 404) {
        // 新路径没有，再看看旧根目录是否已有备份
        final old = await _tryLegacyGet();
        return old != null
            ? DavResult(true, '连接成功 · 发现旧版根目录备份（${old.length} 字节），上传后将转入备份文件夹')
            : DavResult(true, '连接成功 · 备份文件夹已就绪，云端还没有备份文件');
      }
      return DavResult(false, '服务器返回 ${res.statusCode}，检查路径是否正确');
    } catch (e) {
      return DavResult(false, _explain(e));
    }
  }

  /// 列出备份文件夹里的所有文件（PROPFIND Depth:1）。
  /// 部分网盘关闭了 PROPFIND，此时 ok=false，调用方用本地槽位记录兜底。
  Future<DavListing> listFolder() async {
    final insecure = cfg.securityError;
    if (insecure != null) return DavListing(false, insecure);
    final folder = cfg.folderUrl;
    if (folder.isEmpty) return const DavListing(false, '先填 WebDAV 服务器地址');
    try {
      final req = http.Request('PROPFIND', Uri.parse(folder));
      req.headers.addAll(cfg.headers);
      req.headers['Depth'] = '1';
      req.headers['Content-Type'] = 'application/xml; charset=utf-8';
      req.body = '<?xml version="1.0" encoding="utf-8"?>'
          '<d:propfind xmlns:d="DAV:">'
          '<d:prop><d:getlastmodified/><d:getcontentlength/><d:resourcetype/></d:prop>'
          '</d:propfind>';
      final res = await _client.send(req).timeout(const Duration(seconds: 20));
      final bytes = await res.stream.toBytes();
      if (res.statusCode != 207 && res.statusCode != 200) {
        return DavListing(false, '读取备份列表失败 · 服务器返回 ${res.statusCode}');
      }
      final xml = utf8.decode(bytes, allowMalformed: true);
      return DavListing(true, '已读取备份列表', files: _parsePropfind(xml));
    } catch (e) {
      return DavListing(false, _explain(e, prefix: '读取备份列表失败'));
    }
  }

  List<DavFileInfo> _parsePropfind(String xml) {
    final out = <DavFileInfo>[];
    final blocks = RegExp(
      r'<[^>]*\bresponse\b[^>]*>([\s\S]*?)<\s*/[^>]*\bresponse\b\s*>',
      caseSensitive: false,
    ).allMatches(xml);
    for (final block in blocks) {
      final inner = block.group(1) ?? '';
      final hrefMatch = RegExp(
        r'<[^>]*\bhref\b[^>]*>([\s\S]*?)<\s*/[^>]*\bhref\b\s*>',
        caseSensitive: false,
      ).firstMatch(inner);
      if (hrefMatch == null) continue;
      final href = hrefMatch.group(1)!.trim();
      final name = _lastPathSegment(href);
      if (name.isEmpty) continue;
      final modifiedMatch = RegExp(
        r'<[^>]*\bgetlastmodified\b[^>]*>([\s\S]*?)<\s*/[^>]*\bgetlastmodified\b\s*>',
        caseSensitive: false,
      ).firstMatch(inner);
      final modText = modifiedMatch?.group(1)?.trim() ?? '';
      final lengthMatch = RegExp(
        r'<[^>]*\bgetcontentlength\b[^>]*>\s*(\d+)\s*<',
        caseSensitive: false,
      ).firstMatch(inner);
      out.add(DavFileInfo(
        name: name,
        modified: _parseDavDate(modText),
        bytes: int.tryParse(lengthMatch?.group(1) ?? '') ?? 0,
      ));
    }
    return out;
  }

  String _lastPathSegment(String href) {
    try {
      final uri = Uri.parse(href);
      final segs = uri.path.replaceAll(RegExp(r'/+$'), '').split('/');
      return Uri.decodeComponent(segs.isEmpty ? '' : segs.last);
    } catch (_) {
      final clean = href.replaceAll(RegExp(r'/+$'), '');
      return clean.substring(clean.lastIndexOf('/') + 1);
    }
  }

  DateTime? _parseDavDate(String text) {
    if (text.isEmpty) return null;
    final m = RegExp(
      r'(\d{1,2})\s+(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\s+(\d{4})\s+(\d{2}):(\d{2}):(\d{2})',
      caseSensitive: false,
    ).firstMatch(text);
    if (m != null) {
      const months = <String>[
        'jan',
        'feb',
        'mar',
        'apr',
        'may',
        'jun',
        'jul',
        'aug',
        'sep',
        'oct',
        'nov',
        'dec'
      ];
      final month = months.indexOf(m.group(2)!.toLowerCase()) + 1;
      if (month > 0) {
        return DateTime.utc(
          int.parse(m.group(3)!),
          month,
          int.parse(m.group(1)!),
          int.parse(m.group(4)!),
          int.parse(m.group(5)!),
          int.parse(m.group(6)!),
        );
      }
    }
    return DateTime.tryParse(text)?.toUtc();
  }

  /// 自动备份 + 手动备份的列表（按文件名过滤），按服务器修改时间从新到旧，
  /// 第一条就是最新一份。用于自动同步与「取最新一份」场景。
  Future<List<DavFileInfo>> listBackups() async {
    final listing = await listFolder();
    if (!listing.ok) return const [];
    final names = <String>{cfg.fileName, ...cfg.autoFileNames};
    return sortDavFilesNewestFirst(
        listing.files.where((f) => names.contains(f.name)));
  }

  /// 恢复时供用户挑选的备份文件：备份文件夹里所有 .json / .bak 文件，
  /// 按服务器修改时间从新到旧，最新一份固定排第一条。
  Future<List<DavFileInfo>> listRestoreCandidates() async {
    final listing = await listFolder();
    if (!listing.ok) return const [];
    return sortDavFilesNewestFirst(listing.files.where((f) {
      final name = f.name.toLowerCase();
      return name.endsWith('.json') || name.endsWith('.bak');
    }));
  }

  /// 读取云端最新一份备份：手动备份和 3 份自动备份里按服务器修改时间取最新。
  /// PROPFIND 不可用时回退到 [download]（手动文件名）。
  Future<DavResult> downloadNewest() async {
    final files = await listBackups();
    if (files.isEmpty) return download();
    final target = files.first;
    try {
      final res = await _get(_fileUrl(target.name));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return DavResult(
          true,
          '已读取云端最新备份（${target.name}）',
          body: utf8.decode(res.bodyBytes, allowMalformed: true),
        );
      }
    } catch (_) {}
    return download();
  }

  String _fileUrl(String name) {
    final folder = cfg.folderUrl;
    if (folder.isEmpty) return '';
    return '$folder/${Uri.encodeComponent(name)}';
  }

  /// 读取用户在恢复弹层里指定的那一份备份。
  /// 只有手动备份文件名才回退旧版根目录路径，自动槽位/自定义文件不回退。
  Future<DavResult> downloadNamed(String name) async {
    final insecure = cfg.securityError;
    if (insecure != null) return DavResult(false, insecure);
    final file = name.trim().replaceAll(RegExp(r'^/+'), '');
    if (file.isEmpty) return DavResult(false, '请选择要恢复的备份文件');
    final url = _fileUrl(file);
    if (url.isEmpty) return DavResult(false, '先填 WebDAV 服务器地址');
    try {
      final res = await _get(url);
      if (res.statusCode == 401 || res.statusCode == 403) {
        return DavResult(false, '账号或密码不对');
      }
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return DavResult(
          true,
          '已读取备份 $file',
          body: utf8.decode(res.bodyBytes, allowMalformed: true),
        );
      }
      if (res.statusCode == 404 && file == cfg.fileName) {
        final old = await _tryLegacyGet();
        if (old != null) {
          return DavResult(true, '已读取旧版根目录备份', body: old);
        }
      }
      return DavResult(false, '所选备份不可读 · 服务器返回 ${res.statusCode}');
    } catch (e) {
      return DavResult(false, _explain(e, prefix: '下载失败'));
    }
  }

  /// 自动上传到 3 个槽位之一：优先用空槽位；三份都满时覆盖服务器修改时间最早的一份。
  /// [knownAutoAt] 是本地记录的上次上传时间，PROPFIND 不可用时用于兜底轮换。
  Future<DavResult> uploadAuto(String body,
      {Map<int, DateTime>? knownAutoAt}) async {
    final insecure = cfg.securityError;
    if (insecure != null) return DavResult(false, insecure);
    if (cfg.baseUrl.isEmpty) return DavResult(false, '先填 WebDAV 服务器地址');
    final folderErr = await ensureFolder();
    if (folderErr != null) return DavResult(false, folderErr);

    final listing = await listFolder();
    final files = listing.files;
    final slots = <int, DavFileInfo>{};
    for (final f in files) {
      final slot = cfg.autoSlotOfName(f.name);
      if (slot != null) slots[slot] = f;
    }

    int? target;
    // 先填空槽位；服务器列表可用时以列表为准。
    for (var i = 0; i < 3; i++) {
      final exists = slots.containsKey(i) ||
          (!listing.ok && knownAutoAt != null && knownAutoAt.containsKey(i));
      if (!exists) {
        target = i;
        break;
      }
    }
    if (target == null) {
      // 三份都已有：按修改时间选最早；没有服务器时间就用本地记录兜底。
      DateTime? oldestAt;
      for (var i = 0; i < 3; i++) {
        final f = slots[i];
        final at = f?.modified ?? knownAutoAt?[i];
        if (target == null) {
          target = i;
          oldestAt = at;
          continue;
        }
        if (oldestAt == null) continue; // 当前已选中无时间的槽位，它算最早
        if (at == null) {
          target = i;
          oldestAt = null;
          continue;
        }
        if (at.isBefore(oldestAt)) {
          target = i;
          oldestAt = at;
        }
      }
      target ??= 0;
    }

    try {
      final res = await _put(cfg.autoFileUrl(target), body);
      if ((res.statusCode >= 200 && res.statusCode < 300) ||
          res.statusCode == 201 ||
          res.statusCode == 204) {
        return DavResult(
          true,
          '已自动上传到第 ${target + 1} 份备份 · 云端最多保留 3 份，超出覆盖最早一份',
          slot: target,
        );
      }
      if (res.statusCode == 404) {
        return DavResult(false, '自动上传失败 · 服务器返回 404（备份文件夹未创建成功或路径不可写）');
      }
      if (res.statusCode == 401 || res.statusCode == 403) {
        return DavResult(false, '自动上传失败 · 账号或密码不对，或无写入权限');
      }
      return DavResult(false, '自动上传失败 · 服务器返回 ${res.statusCode}');
    } catch (e) {
      return DavResult(false, _explain(e, prefix: '自动上传失败'));
    }
  }

  Future<DavResult> upload(String body) async {
    final insecure = cfg.securityError;
    if (insecure != null) return DavResult(false, insecure);
    if (cfg.baseUrl.isEmpty) return DavResult(false, '先填 WebDAV 服务器地址');
    // 关键：先创建默认备份文件夹，再往文件夹里写文件（坚果云根目录直接 PUT 会 404）
    final folderErr = await ensureFolder();
    if (folderErr != null) return DavResult(false, folderErr);
    final url = cfg.fileUrl;
    try {
      final res = await _put(url, body);
      if ((res.statusCode >= 200 && res.statusCode < 300) ||
          res.statusCode == 201 ||
          res.statusCode == 204) {
        return DavResult(true,
            '已上传到 ${WebDavConfig.defaultFolder} 文件夹 · ${utf8.encode(body).length} 字节');
      }
      if (res.statusCode == 404) {
        return DavResult(false, '上传失败 · 404（文件夹未创建或路径不可写，检查写入权限）');
      }
      if (res.statusCode == 401 || res.statusCode == 403) {
        return DavResult(false, '上传失败 · 账号或密码不对，或无写入权限');
      }
      return DavResult(false, '上传失败 · 服务器返回 ${res.statusCode}');
    } catch (e) {
      return DavResult(false, _explain(e, prefix: '上传失败'));
    }
  }

  Future<DavResult> download() async {
    final insecure = cfg.securityError;
    if (insecure != null) return DavResult(false, insecure);
    final url = cfg.fileUrl;
    if (url.isEmpty) return DavResult(false, '先填 WebDAV 服务器地址');
    try {
      final res = await _get(url);
      if (res.statusCode == 401 || res.statusCode == 403)
        return DavResult(false, '账号或密码不对');
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final text = utf8.decode(res.bodyBytes, allowMalformed: true);
        return DavResult(true, '已读取云端备份', body: text);
      }
      if (res.statusCode == 404) {
        // 回退旧版根目录路径，兼容早期上传的备份
        final old = await _tryLegacyGet();
        if (old != null) return DavResult(true, '已读取旧版根目录备份', body: old);
        return DavResult(false, '云端还没有备份文件（备份文件夹与根目录均未找到）');
      }
      return DavResult(false, '云端的备份文件不可读 · ${res.statusCode}');
    } catch (e) {
      return DavResult(false, _explain(e, prefix: '下载失败'));
    }
  }

  /// 尝试读取旧版根目录备份；返回 null 表示没有或不可读
  Future<String?> _tryLegacyGet() async {
    final legacy = cfg.legacyFileUrl;
    if (legacy.isEmpty || legacy == cfg.fileUrl) return null;
    try {
      final res = await _get(legacy, timeout: const Duration(seconds: 20));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return utf8.decode(res.bodyBytes, allowMalformed: true);
      }
    } catch (_) {}
    return null;
  }

  /// 把底层异常翻译成能照着做的提示
  String _explain(Object e, {String prefix = '请求失败'}) {
    final text = '$e';
    if (text.contains('SocketException') ||
        text.contains('Failed host lookup')) {
      return '$prefix：域名解析失败，检查联网、联网权限和服务器地址（坚果云用 https://dav.jianguoyun.com/dav/）';
    }
    if (e is TimeoutException) {
      return '$prefix：连接超时，换个网络或稍后重试';
    }
    if (text.contains('HandshakeException') || text.contains('CERTIFICATE')) {
      return '$prefix：HTTPS 证书异常，确认地址是 https 且证书有效';
    }
    if (text.contains('Connection refused')) {
      return '$prefix：服务器拒绝连接，检查端口与路径';
    }
    return '$prefix：$text';
  }
}
