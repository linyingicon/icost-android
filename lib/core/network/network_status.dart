/// 网络状态粗略追踪（P0-07 / 目录重构）。
///
/// 不引入额外连通性插件：根据最近一次同步请求成功 / 失败推断，
/// 用于诊断与同步日志，不阻断离线使用。
library;

enum NetworkStatus {
  unknown,
  online,
  offline;

  static NetworkStatus fromError(Object error) {
    final t = '$error'.toLowerCase();
    if (t.contains('timeout') ||
        t.contains('socket') ||
        t.contains('network') ||
        t.contains('connection') ||
        t.contains('failed host') ||
        t.contains('offline')) {
      return NetworkStatus.offline;
    }
    return NetworkStatus.offline;
  }
}
