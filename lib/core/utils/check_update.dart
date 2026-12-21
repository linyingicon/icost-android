import 'package:http/http.dart' as http;

import 'package:youshu_app/core/utils/app_update.dart';
import 'package:youshu_app/data/datasources/remote_config.dart';

/// 统一的「检查更新」结果：一次读取静态 version.json，同时给出
/// App 版本更新与配置更新两部分，全部免登录。
class UpdateCheckResult {
  final bool ok;
  final String message;
  final AppRelease? release;
  final bool appUpdate;
  final bool configUpdate;
  final RemoteConfigData? config;

  const UpdateCheckResult({
    required this.ok,
    required this.message,
    this.release,
    this.appUpdate = false,
    this.configUpdate = false,
    this.config,
  });

  factory UpdateCheckResult.fail(String msg) =>
      UpdateCheckResult(ok: false, message: msg);

  /// 两部分都没有更新
  bool get upToDate => ok && !appUpdate && !configUpdate;
}

/// 免登录检查服务。复用 AppUpdateClient 读取 version.json（含内嵌 config），
/// 对比本机 App 版本与本机配置版本。http.Client / 本机版本均可注入，便于测试。
class CheckUpdateService {
  final AppUpdateClient _client;

  CheckUpdateService({
    http.Client? client,
    String versionUrl = kDefaultVersionUrl,
  }) : _client = AppUpdateClient(
          versionUrl: versionUrl,
          client: client,
        );

  void close() => _client.close();

  /// 供下载使用（公开 url，免登录）
  AppUpdateClient get downloader => _client;

  Future<UpdateCheckResult> check({
    required int localCode,
    required int localConfigVersion,
  }) async {
    final r = await _client.check();
    if (!r.ok || r.release == null) return UpdateCheckResult.fail(r.message);
    final rel = r.release!;
    final appUpdate = rel.isNewerThan(localCode);

    RemoteConfigData? parsed;
    var configUpdate = false;
    final cfgMap = rel.config;
    if (cfgMap != null) {
      parsed = RemoteConfigData.fromJson(cfgMap);
      if (!parsed.isEmpty && parsed.version > localConfigVersion) {
        configUpdate = true;
      }
    }

    return UpdateCheckResult(
      ok: true,
      message: '检查完成',
      release: rel,
      appUpdate: appUpdate,
      configUpdate: configUpdate,
      config: parsed,
    );
  }
}
