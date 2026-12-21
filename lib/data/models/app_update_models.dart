/// 版本清单模型与更新结果：纯数据，不含平台相关代码，
/// 移动端 / Web 端共用（Web 端只做「检查更新」提示，不下载安装包）。

/// 默认版本清单地址（静态托管公开目录）。可在构造时覆盖以便测试 / 换地址。
const String kDefaultVersionUrl =
    'https://screeching-frog-d5fl0rxy356a5c9f-1251244144.tcloudbaseapp.com/apk/version.json';

class AppRelease {
  final int versionCode;
  final String versionName;

  /// 公开下载地址（静态托管）。免登录直接下载。
  final String url;

  /// 私有存储对象 ID（cloud://...）。兼容旧版本清单；有新值时仍需登录换签名地址。
  final String cloudObjectId;
  final String notes;
  final int size;

  /// 完整安装包的 SHA256（小写十六进制）。为空表示清单未提供，跳过校验。
  /// 下载完成后必须比对，防止静态托管被换包。
  final String sha256;
  final bool required;

  /// 随版本清单一起下发的配置包（汇率 / 分类预设）。无则为 null。
  final Map<String, dynamic>? config;

  /// 增量补丁清单：key 为基准 versionCode 字符串，value 为补丁信息
  /// （url / size / sha256 补丁校验 / newSha256 合成结果校验）。
  final Map<String, dynamic> patches;

  const AppRelease({
    required this.versionCode,
    required this.versionName,
    required this.url,
    required this.notes,
    required this.size,
    this.sha256 = '',
    this.cloudObjectId = '',
    this.required = false,
    this.config,
    this.patches = const <String, dynamic>{},
  });

  factory AppRelease.fromJson(Map<String, dynamic> m) => AppRelease(
        versionCode: _toInt(m['versionCode']),
        versionName: '${m['versionName'] ?? ''}',
        url: '${m['url'] ?? ''}',
        cloudObjectId: '${m['cloudObjectId'] ?? ''}',
        notes: '${m['notes'] ?? ''}',
        size: _toInt(m['size']),
        sha256: '${m['sha256'] ?? ''}'.trim().toLowerCase(),
        required: m['required'] == true,
        config: m['config'] is Map
            ? Map<String, dynamic>.from(
                (m['config'] as Map).map((k, v) => MapEntry('$k', v)))
            : null,
        patches: m['patches'] is Map
            ? Map<String, dynamic>.from(
                (m['patches'] as Map).map((k, v) => MapEntry('$k', v)))
            : const <String, dynamic>{},
      );

  /// 是否走私有存储（兼容旧清单；新清单用公开 url，此值为 false）
  bool get isPrivate => cloudObjectId.isNotEmpty && url.isEmpty;

  static int _toInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? 0;
  }

  /// 云端版本是否比本机新
  bool isNewerThan(int localCode) => versionCode > localCode;

  /// 是否存在从 [fromCode] 到本版的增量补丁
  bool hasPatchFrom(int fromCode) => patches['$fromCode'] is Map;

  /// 取从 [fromCode] 到本版的补丁信息
  Map<String, dynamic>? patchFrom(int fromCode) {
    final p = patches['$fromCode'];
    return p is Map
        ? Map<String, dynamic>.from(p.map((k, v) => MapEntry('$k', v)))
        : null;
  }

  String get sizeLabel {
    if (size <= 0) return '';
    if (size < 1024 * 1024) return '${(size / 1024).round()} KB';
    return '${(size / 1024 / 1024).toStringAsFixed(1)} MB';
  }
}

class UpdateResult {
  final bool ok;
  final String message;
  final AppRelease? release;
  final String? apkPath;

  /// 是否通过增量补丁合成得到（UI 展示"已省流量"用）
  final bool viaPatch;

  UpdateResult(this.ok, this.message,
      {this.release, this.apkPath, this.viaPatch = false});
}
