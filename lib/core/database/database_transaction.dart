/// SQLite 写事务辅助：锁竞争识别与退避重试（P0-03 / 目录重构）。
library;

/// 判断异常是否为 SQLITE_BUSY / SQLITE_LOCKED 一类可重试的锁竞争错误。
bool isSqliteBusyError(Object e) {
  final t = '$e'.toLowerCase();
  return t.contains('sqlite_busy') ||
      t.contains('database is locked') ||
      t.contains('database table is locked') ||
      t.contains('locked');
}

/// 写事务遇到 SQLITE_BUSY / SQLITE_LOCKED 时短暂退避重试（最多 4 次）。
/// 每次重试都会重新开启事务，失败的事务由 sqflite 自动回滚。
Future<T> runWithSqliteBusyRetry<T>(Future<T> Function() action) async {
  var attempt = 0;
  while (true) {
    try {
      return await action();
    } catch (e) {
      if (!isSqliteBusyError(e) || attempt >= 3) rethrow;
      attempt++;
      await Future<void>.delayed(Duration(milliseconds: 40 * attempt));
    }
  }
}
