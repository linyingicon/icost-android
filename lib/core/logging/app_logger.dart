/// 统一日志与敏感信息脱敏（P1-05）。
///
/// - 分级：debug / info / warn / error。
/// - 输出到 dart:developer log（release 模式保留 warn 及以上，可接入系统日志）。
/// - 所有进入日志的文本都会经过 [redactSensitive] 脱敏，避免账号密码、密钥、
///   Token、Authorization 等敏感信息落盘或进入日志采集。
/// - 维护最近若干条日志的内存环形缓存，供诊断页 / 测试读取；不写文件。
library;

import 'dart:developer' as developer;

import 'log_config.dart';

enum AppLogLevel { debug, info, warn, error }

/// 单条日志（脱敏后的安全副本）。
class AppLogEntry {
  AppLogEntry({
    required this.level,
    required this.scope,
    required this.message,
    this.error,
    this.time,
  });

  final AppLogLevel level;
  final String scope;
  final String message;
  final String? error;
  final DateTime? time;

  bool get isError => level == AppLogLevel.error;

  @override
  String toString() =>
      '[${level.name.toUpperCase()}]${scope.isEmpty ? '' : '($scope)'} $message${error == null ? '' : ' | $error'}';
}

class AppLogger {
  AppLogger._();

  /// 是否输出 debug / info。release（dart.vm.product）下只保留 warn / error。
  static bool verbose = !const bool.fromEnvironment('dart.vm.product');

  /// 内存中最多保留的最近日志条数。
  static const int maxRecentEntries = AppLogConfig.maxRecentEntries;

  static final List<AppLogEntry> _recent = <AppLogEntry>[];

  /// 最近日志的只读快照（已脱敏）。
  static List<AppLogEntry> get recent =>
      List<AppLogEntry>.unmodifiable(_recent);

  /// 清空最近日志缓存（测试 / 退出登录时使用）。
  static void clearRecent() => _recent.clear();

  /// 脱敏：把文本里的密码、密钥、Token、鉴权头等替换为 `***`（规则见 [AppLogConfig]）。
  static String redactSensitive(String text) =>
      AppLogConfig.redactSensitive(text);

  static void debug(String message,
      {String scope = 'app',
      Object? error,
      StackTrace? stackTrace,
      Map<String, Object?>? data}) {
    if (!verbose) return;
    _write(AppLogLevel.debug, message,
        scope: scope, error: error, stackTrace: stackTrace, data: data);
  }

  static void info(String message,
      {String scope = 'app',
      Object? error,
      StackTrace? stackTrace,
      Map<String, Object?>? data}) {
    if (!verbose) return;
    _write(AppLogLevel.info, message,
        scope: scope, error: error, stackTrace: stackTrace, data: data);
  }

  static void warn(String message,
      {String scope = 'app',
      Object? error,
      StackTrace? stackTrace,
      Map<String, Object?>? data}) {
    _write(AppLogLevel.warn, message,
        scope: scope, error: error, stackTrace: stackTrace, data: data);
  }

  static void error(String message,
      {String scope = 'app',
      Object? error,
      StackTrace? stackTrace,
      Map<String, Object?>? data}) {
    _write(AppLogLevel.error, message,
        scope: scope, error: error, stackTrace: stackTrace, data: data);
  }

  static void _write(
    AppLogLevel level,
    String message, {
    required String scope,
    Object? error,
    StackTrace? stackTrace,
    Map<String, Object?>? data,
  }) {
    final safeMessage = redactSensitive(message);
    final safeError = error == null ? null : redactSensitive(error.toString());
    String? safeData;
    if (data != null && data.isNotEmpty) {
      safeData = redactSensitive(
          data.entries.map((e) => '${e.key}=${e.value}').join(', '));
    }
    final entry = AppLogEntry(
      level: level,
      scope: scope,
      message: safeData == null ? safeMessage : '$safeMessage {$safeData}',
      error: safeError,
      time: DateTime.now(),
    );
    _recent.add(entry);
    while (_recent.length > maxRecentEntries) {
      _recent.removeAt(0);
    }
    // 统一输出到 dart:developer；控制台 / 系统日志由引擎处理。
    developer.log(
      entry.error == null ? entry.message : '${entry.message} | ${entry.error}',
      name: 'youshu.$scope',
      level: switch (level) {
        AppLogLevel.debug => 500,
        AppLogLevel.info => 800,
        AppLogLevel.warn => 900,
        AppLogLevel.error => 1000,
      },
      error: safeError,
      stackTrace: level == AppLogLevel.error ? stackTrace : null,
    );
  }
}
