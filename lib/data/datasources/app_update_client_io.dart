import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'package:youshu_app/core/utils/app_install.dart';
import 'package:youshu_app/data/models/app_update_models.dart';
import 'package:youshu_app/core/utils/bspatch.dart';

/// 移动端在线更新：从静态托管读取 version.json（匿名可读），对比本机版本，
/// 下载最新 APK 到应用目录，再交给原生安装器。
///
/// 与 CloudBase 登录 / WebDAV 完全独立——检查更新与下载都不需要任何账号，
/// 只要能上网即可。version.json、APK 与配置包都放在静态托管的公开目录。
class AppUpdateClient {
  final String versionUrl;
  final http.Client _client;

  /// 下载目录（可注入以便测试；默认用应用临时目录）
  final Future<Directory> Function()? _dirProvider;

  AppUpdateClient({
    this.versionUrl = kDefaultVersionUrl,
    http.Client? client,
    Future<Directory> Function()? dirProvider,
  })  : _client = client ?? http.Client(),
        _dirProvider = dirProvider;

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
      if (rel.versionCode <= 0 ||
          (rel.url.isEmpty && rel.cloudObjectId.isEmpty)) {
        return UpdateResult(false, '版本信息不完整');
      }
      return UpdateResult(true, '已获取云端版本', release: rel);
    } catch (e) {
      return UpdateResult(false, _explain(e, prefix: '检查更新失败'));
    }
  }

  /// 下载 APK 到应用目录，返回本地路径。支持进度回调（0~1）。
  ///
  /// 优先走增量：当 [rel] 含 [localCode] 对应的补丁且能读到本机基准 APK 时，
  /// 只下载几 MB 的补丁并在本机合成，失败自动回退全量下载。
  ///
  /// [signedUrlProvider] 存在时优先调用它换取带凭证的签名下载地址（私有 APK），
  /// 返回值可以是签名 URL（String）或错误文案（以 'ERR:' 开头）。
  /// 不传则直接用 [rel] 里的 url（公开地址，向后兼容）。
  Future<UpdateResult> download(
    AppRelease rel, {
    void Function(double progress)? onProgress,
    Future<String> Function()? signedUrlProvider,
    int? localCode,
    Future<String?> Function()? baseApkPathProvider,
  }) async {
    // 增量优先：有补丁 + 有本机基准包时尝试
    if (localCode != null && rel.hasPatchFrom(localCode)) {
      final inc = await _tryPatch(
        rel,
        localCode,
        onProgress: onProgress,
        baseApkPathProvider: baseApkPathProvider,
      );
      if (inc != null) return inc; // 增量成功；失败返回 null 继续回退全量
    }
    return _downloadFull(
      rel,
      onProgress: onProgress,
      signedUrlProvider: signedUrlProvider,
    );
  }

  /// 尝试增量更新。成功返回结果；任何环节失败返回 null（由调用方回退全量）。
  Future<UpdateResult?> _tryPatch(
    AppRelease rel,
    int localCode, {
    void Function(double progress)? onProgress,
    Future<String?> Function()? baseApkPathProvider,
  }) async {
    final patch = rel.patchFrom(localCode);
    if (patch == null) return null;
    final patchUrl = '${patch['url'] ?? ''}';
    if (patchUrl.isEmpty) return null;
    try {
      final provider = baseApkPathProvider ?? AppInstaller.baseApkPath;
      final basePath = await provider();
      if (basePath == null || basePath.isEmpty) return null;
      final baseFile = File(basePath);
      if (!await baseFile.exists()) return null;

      // 补丁下载 0~0.85，合成 0.85~1
      final dl = await _fetchBytes(
        patchUrl,
        _toInt(patch['size']),
        'icost-update.patch',
        minBytes: 32, // 补丁可能只有几十 KB，不能用 APK 的 100KB 阈值
        expectedSha256: '${patch['sha256'] ?? ''}',
        onProgress: (p) => onProgress?.call(p * 0.85),
      );
      if (!dl.ok || dl.apkPath == null) return null;
      final patchPath = dl.apkPath!;
      final dir = await _resolveDir();
      final outPath = '${dir.path}/icost-update.apk';
      await _patchFile(
        basePath: basePath,
        patchPath: patchPath,
        outPath: outPath,
        // 补丁清单没给 newSha256 时回退用全量包清单摘要校验：
        // 合成结果与全量包应完全一致，不能因为补丁侧缺字段就免校验。
        expectedSha256: '${patch['newSha256'] ?? ''}'.isEmpty
            ? rel.sha256
            : '${patch['newSha256']}',
        onProgress: (p) => onProgress?.call(0.85 + p * 0.15),
      );
      final len = await File(outPath).length();
      if (len < 1024 * 100) return null;
      // 清理临时补丁
      try {
        await File(patchPath).delete();
      } catch (_) {}
      final patchSize = _toInt(patch['size']);
      return UpdateResult(
        true,
        '增量更新完成 · 仅下载 ${_mb(patchSize)}（完整包 ${rel.sizeLabel}）',
        release: rel,
        apkPath: outPath,
        viaPatch: true,
      );
    } catch (e) {
      // 增量失败（校验不过 / 基准版本不匹配 / 合成异常）→ 清理后回退全量
      try {
        final dir = await _resolveDir();
        final pp = File('${dir.path}/icost-update.patch');
        if (await pp.exists()) await pp.delete();
      } catch (_) {}
      return null;
    }
  }

  /// 用旧版 APK + BSDIFF40 补丁合成新版 APK，并按需校验 SHA256。
  Future<void> _patchFile({
    required String basePath,
    required String patchPath,
    required String outPath,
    String? expectedSha256,
    void Function(double progress)? onProgress,
  }) async {
    final oldBytes = await File(basePath).readAsBytes();
    final patchBytes = await File(patchPath).readAsBytes();
    final out = BsPatch.patch(oldBytes, patchBytes, onProgress: onProgress);
    if (expectedSha256 != null && expectedSha256.isNotEmpty) {
      final digest = sha256.convert(out).toString().toLowerCase();
      if (digest != expectedSha256.toLowerCase()) {
        throw BsPatchException('合成校验失败（期望 $expectedSha256，实际 $digest）');
      }
    }
    await File(outPath).writeAsBytes(out, flush: true);
  }

  /// 全量下载 APK（原有逻辑，向后兼容）。
  Future<UpdateResult> _downloadFull(
    AppRelease rel, {
    void Function(double progress)? onProgress,
    Future<String> Function()? signedUrlProvider,
  }) async {
    var downloadUrl = rel.url;
    if (signedUrlProvider != null) {
      final provided = await signedUrlProvider();
      if (provided.startsWith('ERR:')) {
        return UpdateResult(false, provided.substring(4));
      }
      downloadUrl = provided;
    }
    if (downloadUrl.isEmpty) return UpdateResult(false, '下载地址为空');
    final r = await _fetchBytes(
      downloadUrl,
      rel.size,
      'icost-update.apk',
      expectedSha256: rel.sha256,
      onProgress: onProgress,
    );
    if (!r.ok) return r;
    return UpdateResult(true, r.message, release: rel, apkPath: r.apkPath);
  }

  /// 通用流式下载：确认 HTTP 成功后再解析目录并写入 [fileName]，
  /// 返回 ok + 文案 + apkPath（完整路径）。这样 404 等错误不会触碰 path_provider。
  Future<UpdateResult> _fetchBytes(
    String url,
    int expectedSize,
    String fileName, {
    int minBytes = 1024 * 100,
    String expectedSha256 = '',
    void Function(double progress)? onProgress,
  }) async {
    try {
      final req = http.Request('GET', Uri.parse(url));
      final res = await _client.send(req).timeout(const Duration(seconds: 180));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        await res.stream.drain<void>();
        return UpdateResult(false, '下载失败 · 服务器返回 ${res.statusCode}');
      }
      final total = res.contentLength ?? expectedSize;
      final dir = await _resolveDir();
      final path = '${dir.path}/$fileName';
      final file = File(path);
      if (await file.exists()) await file.delete();
      final sink = file.openWrite();
      // 边下边算 SHA256，下载结束即可比对，不用再把整个安装包读一遍
      final digestSink = _DigestSink();
      final digestInput = sha256.startChunkedConversion(digestSink);
      int received = 0;
      // 大小上限：有清单大小时留 8MB 余量；未知时封顶 512MB，
      // 防止恶意服务器用超大响应拖死磁盘 / 内存。
      final maxBytes =
          expectedSize > 0 ? expectedSize + 8 * 1024 * 1024 : 512 * 1024 * 1024;
      var overflow = false;
      // chunk 间 60s 无数据即中止：原先 listen 没有任何超时，
      // 连接卡死后下载永远挂起，更新流程无法继续也无法取消。
      await res.stream.timeout(const Duration(seconds: 60)).listen((chunk) {
        if (overflow) return;
        received += chunk.length;
        if (received > maxBytes) {
          overflow = true;
          return;
        }
        sink.add(chunk);
        digestInput.add(chunk);
        if (total > 0) onProgress?.call((received / total).clamp(0.0, 1.0));
      }).asFuture<void>();
      digestInput.close();
      await sink.close();
      if (overflow) {
        try {
          await file.delete();
        } catch (_) {}
        return UpdateResult(false, '下载内容超出预期大小，已中止并清理');
      }
      final len = await file.length();
      if (len < minBytes) {
        return UpdateResult(false, '下载的文件太小（${len}B），可能不是有效的安装包');
      }
      final expect = expectedSha256.trim().toLowerCase();
      if (expect.isNotEmpty) {
        final actual = '${digestSink.value}'.toLowerCase();
        if (actual != expect) {
          try {
            await file.delete();
          } catch (_) {}
          return UpdateResult(false, '安装包校验失败（SHA256 不匹配），已删除，请重试');
        }
      }
      return UpdateResult(true, '下载完成 · ${_mb(len)}', apkPath: path);
    } catch (e) {
      return UpdateResult(false, _explain(e, prefix: '下载失败'));
    }
  }

  static int _toInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? 0;
  }

  Future<Directory> _resolveDir() async {
    final p = _dirProvider;
    return p != null ? await p() : await getTemporaryDirectory();
  }

  String _mb(int bytes) => '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

  String _explain(Object e, {required String prefix}) {
    if (e is SocketException) return '$prefix：网络不可用，请检查网络后重试';
    if (e is TimeoutException) return '$prefix：连接超时，请稍后重试';
    final s = e.toString();
    return '$prefix：${s.length > 80 ? s.substring(0, 80) : s}';
  }
}

/// 收一个 Digest 的最小 Sink：sha256.startChunkedConversion 需要它。
class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
