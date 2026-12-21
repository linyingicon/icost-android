/// 应用统一异常体系（P1-05）。
///
/// 原则：
/// - 业务 / 存储 / 迁移 / 同步 / 备份 / 校验错误都以 [AppException] 的子类抛出，
///   带稳定错误码 [AppErrorCode]，便于日志检索、埋点与用户提示映射。
/// - 不在此层吞掉任何异常：由调用方决定记录、降级或提示；
///   [mapToAppException] 仅做「归类 + 脱敏」，不改变原有错误语义。
/// - 面向用户的信息 [userMessage] 与内部诊断信息 [message] 分离，
///   用户提示不得包含文件路径、密钥、账号密码等敏感内容。
library;

import 'error_codes.dart';

export 'error_codes.dart';
export 'error_handler.dart';

/// 所有应用级异常的基类。
class AppException implements Exception {
  AppException({
    required this.code,
    required this.message,
    String? userMessage,
    this.cause,
    this.stackTrace,
  }) : _userMessage = userMessage;

  /// 稳定错误码。
  final AppErrorCode code;

  /// 面向开发者的技术描述（可含内部细节，仅用于日志，不直接展示给用户）。
  final String message;

  /// 可选的自定义用户提示；为空时回退 [AppErrorCode.defaultUserMessage]。
  final String? _userMessage;

  /// 原始异常（如有）。
  final Object? cause;

  /// 原始堆栈（如有）。
  final StackTrace? stackTrace;

  /// 面向用户的友好提示（不含内部路径、密钥等信息）。
  String get userMessage => _userMessage ?? code.defaultUserMessage;

  /// 是否属于可安全重试的瞬时错误（网络 / 存储竞争等）。
  bool get retryable =>
      code == AppErrorCode.storage ||
      code == AppErrorCode.sync ||
      code == AppErrorCode.database;

  @override
  String toString() {
    final causeText = cause == null ? '' : ', cause: $cause';
    return '${runtimeType.toString()}(${code.code}): $message$causeText';
  }
}

/// 数据库（SQLite / 投影表）相关异常。
class DatabaseException extends AppException {
  DatabaseException(String message,
      {String? userMessage, Object? cause, StackTrace? stackTrace})
      : super(
          code: AppErrorCode.database,
          message: message,
          userMessage: userMessage,
          cause: cause,
          stackTrace: stackTrace,
        );
}

/// 本地存储（JSON 文件 / 快照 / 权限 / 磁盘空间）相关异常。
class StorageException extends AppException {
  StorageException(String message,
      {String? userMessage, Object? cause, StackTrace? stackTrace})
      : super(
          code: AppErrorCode.storage,
          message: message,
          userMessage: userMessage,
          cause: cause,
          stackTrace: stackTrace,
        );
}

/// 数据迁移 / 旧数据升级失败。
class MigrationException extends AppException {
  MigrationException(String message,
      {String? userMessage, Object? cause, StackTrace? stackTrace})
      : super(
          code: AppErrorCode.migration,
          message: message,
          userMessage: userMessage,
          cause: cause,
          stackTrace: stackTrace,
        );
}

/// 云同步 / WebDAV 同步异常。
class SyncException extends AppException {
  SyncException(String message,
      {String? userMessage, Object? cause, StackTrace? stackTrace})
      : super(
          code: AppErrorCode.sync,
          message: message,
          userMessage: userMessage,
          cause: cause,
          stackTrace: stackTrace,
        );
}

/// 备份 / 恢复 / 快照异常。
class BackupException extends AppException {
  BackupException(String message,
      {String? userMessage, Object? cause, StackTrace? stackTrace})
      : super(
          code: AppErrorCode.backup,
          message: message,
          userMessage: userMessage,
          cause: cause,
          stackTrace: stackTrace,
        );
}

/// 业务校验异常（金额、必填项、状态约束等）。
class ValidationException extends AppException {
  ValidationException(String message,
      {String? userMessage, Object? cause, StackTrace? stackTrace})
      : super(
          code: AppErrorCode.validation,
          message: message,
          userMessage: userMessage,
          cause: cause,
          stackTrace: stackTrace,
        );
}

/// 加解密异常（AES-256-GCM 密钥缺失 / 密文损坏 / 认证失败）。
class CryptoException extends AppException {
  CryptoException(String message,
      {String? userMessage, Object? cause, StackTrace? stackTrace})
      : super(
          code: AppErrorCode.crypto,
          message: message,
          userMessage: userMessage,
          cause: cause,
          stackTrace: stackTrace,
        );
}
