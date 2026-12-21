/// 异常归类处理器：把任意异常映射为统一 [AppException]（不吞异常）。
library;

import 'app_exception.dart';
import 'error_codes.dart';

/// 把任意异常归类为 [AppException]。
///
/// - 已是 [AppException] 的原样返回（不重复包装）。
/// - [StateError] / [ArgumentError] / [FormatException] 归为校验类。
/// - SQLite 相关（异常文本含 sqlite / database locked / no such table）归为数据库类。
/// - 文件 / 权限 / 存储相关归为存储类。
/// - 其余归为 [fallbackCode]（默认 `unknown`）。
///
/// 只做归类，不吞异常；调用方应同时写入日志。
AppException mapToAppException(
  Object error, {
  StackTrace? stackTrace,
  AppErrorCode? fallbackCode,
  String? message,
}) {
  if (error is AppException) return error;
  final text = '$error';
  final lower = text.toLowerCase();
  final code = fallbackCode ??
      (error is StateError ||
              error is ArgumentError ||
              error is FormatException ||
              error is RangeError
          ? AppErrorCode.validation
          : lower.contains('sqlite') || lower.contains('database')
              ? AppErrorCode.database
              : lower.contains('path') ||
                      lower.contains('file') ||
                      lower.contains('disk') ||
                      lower.contains('permission') ||
                      lower.contains('storage')
                  ? AppErrorCode.storage
                  : lower.contains('decrypt') ||
                          lower.contains('cipher') ||
                          lower.contains('gcm') ||
                          lower.contains('encrypt')
                      ? AppErrorCode.crypto
                      : AppErrorCode.unknown);
  final msg = message ?? text;
  // StateError 在数据层用于携带面向用户的业务提示（如「金额必须大于零」），
  // 归类为校验异常时保留原文作用户提示，避免被通用提示覆盖。
  final userMsg = error is StateError && error.message.trim().isNotEmpty
      ? error.message.trim()
      : null;
  switch (code) {
    case AppErrorCode.validation:
      return ValidationException(msg,
          userMessage: userMsg, cause: error, stackTrace: stackTrace);
    case AppErrorCode.database:
      return DatabaseException(msg, cause: error, stackTrace: stackTrace);
    case AppErrorCode.storage:
      return StorageException(msg, cause: error, stackTrace: stackTrace);
    case AppErrorCode.migration:
      return MigrationException(msg, cause: error, stackTrace: stackTrace);
    case AppErrorCode.sync:
      return SyncException(msg, cause: error, stackTrace: stackTrace);
    case AppErrorCode.backup:
      return BackupException(msg, cause: error, stackTrace: stackTrace);
    case AppErrorCode.crypto:
      return CryptoException(msg, cause: error, stackTrace: stackTrace);
    case AppErrorCode.notFound:
    case AppErrorCode.conflict:
    case AppErrorCode.unknown:
      return AppException(
        code: code,
        message: msg,
        cause: error,
        stackTrace: stackTrace,
      );
  }
}
