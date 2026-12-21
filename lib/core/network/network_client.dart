/// 网络请求统一配置（P0-07 / 目录重构）。
library;

/// 云同步 / WebDAV 请求的统一超时配置。
class NetworkClientConfig {
  NetworkClientConfig._();

  /// 单次同步请求超时（与既有行为一致：45 秒）。
  static const Duration defaultTimeout = Duration(seconds: 45);
}
