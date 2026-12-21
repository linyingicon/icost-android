/// 云同步冲突判定（P0-07 / 目录重构）。
///
/// 规则：若云端较新，且本机与云端都在「上次同步成功」之后修改过，
/// 则谁覆盖谁都可能丢数据，判定为冲突并保留双方数据，由用户手动选择。
library;

class ConflictResolver {
  ConflictResolver._();

  /// 云端版本是否严格新于本机版本。
  static bool isRemoteNewer({
    required String localVersion,
    required String remoteVersion,
    required DateTime? localAt,
    required DateTime? remoteAt,
  }) {
    if (remoteVersion.isEmpty) return false;
    if (localAt != null && remoteAt != null) {
      return remoteAt.isAfter(localAt);
    }
    return localVersion.isEmpty || remoteVersion.compareTo(localVersion) > 0;
  }

  /// 是否判定为「两端均在上次同步后修改」的冲突。
  static bool isConflict({
    required DateTime? localAt,
    required DateTime? remoteAt,
    required DateTime? lastSyncAt,
  }) {
    return lastSyncAt != null &&
        localAt != null &&
        remoteAt != null &&
        localAt.isAfter(lastSyncAt) &&
        remoteAt.isAfter(lastSyncAt);
  }
}
