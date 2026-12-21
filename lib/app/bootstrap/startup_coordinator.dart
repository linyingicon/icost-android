/// 启动阶段状态机（P0-01）。
///
/// 把启动过程拆成明确的顺序阶段，每个阶段独立记录
/// `pending → running → success | failed | recoverable`，供界面与日志
/// 精确判断卡在哪个阶段，而不是只看到一个无限转圈。
library;

enum BootPhase {
  flutterInit('Flutter 初始化'),
  configRead('本地配置读取'),
  databaseInit('数据库初始化'),
  decrypt('数据解密'),
  dataLoad('数据加载'),
  dataValidate('数据校验'),
  stateInit('状态初始化'),
  homeReady('首页就绪');

  const BootPhase(this.label);
  final String label;
}

enum BootPhaseStatus { pending, running, success, failed, recoverable }

class BootPhaseRecord {
  const BootPhaseRecord({
    required this.phase,
    required this.status,
    this.message,
    this.updatedAt,
  });

  final BootPhase phase;
  final BootPhaseStatus status;
  final String? message;
  final DateTime? updatedAt;

  BootPhaseRecord copyWith({
    BootPhaseStatus? status,
    String? message,
    DateTime? updatedAt,
  }) =>
      BootPhaseRecord(
        phase: phase,
        status: status ?? this.status,
        message: message ?? this.message,
        updatedAt: updatedAt ?? this.updatedAt,
      );
}

/// 不可变启动快照：每次阶段变化返回新实例，方便测试与界面监听。
class BootState {
  BootState._(this._phases);

  factory BootState.initial() => BootState._({
        for (final p in BootPhase.values)
          p: BootPhaseRecord(phase: p, status: BootPhaseStatus.pending),
      });

  final Map<BootPhase, BootPhaseRecord> _phases;

  BootPhaseRecord recordOf(BootPhase phase) =>
      _phases[phase] ??
      BootPhaseRecord(phase: phase, status: BootPhaseStatus.pending);

  List<BootPhaseRecord> get phases =>
      [for (final p in BootPhase.values) recordOf(p)];

  BootPhaseStatus statusOf(BootPhase phase) => recordOf(phase).status;

  /// 当前正在执行的阶段（没有则返回最后完成的阶段）。
  BootPhase? get currentRunning {
    for (final p in BootPhase.values) {
      if (statusOf(p) == BootPhaseStatus.running) return p;
    }
    return null;
  }

  bool get isReady => statusOf(BootPhase.homeReady) == BootPhaseStatus.success;

  bool get hasFailure => _phases.values.any((r) =>
      r.status == BootPhaseStatus.failed ||
      r.status == BootPhaseStatus.recoverable);

  /// 是否存在可恢复失败（允许用户重试 / 恢复备份）。
  bool get recoverable =>
      _phases.values.any((r) => r.status == BootPhaseStatus.recoverable);

  String? get failureMessage {
    for (final p in BootPhase.values) {
      final r = recordOf(p);
      if ((r.status == BootPhaseStatus.failed ||
              r.status == BootPhaseStatus.recoverable) &&
          (r.message?.trim().isNotEmpty ?? false)) {
        return r.message!.trim();
      }
    }
    return null;
  }

  /// 首个失败阶段（用于错误定位）。
  BootPhase? get failedPhase {
    for (final p in BootPhase.values) {
      final s = statusOf(p);
      if (s == BootPhaseStatus.failed || s == BootPhaseStatus.recoverable) {
        return p;
      }
    }
    return null;
  }

  BootState _set(BootPhase phase, BootPhaseStatus status, {String? message}) {
    final next = Map<BootPhase, BootPhaseRecord>.from(_phases);
    next[phase] = next[phase]!.copyWith(
      status: status,
      message: message ?? next[phase]!.message,
      updatedAt: DateTime.now(),
    );
    return BootState._(next);
  }

  BootState start(BootPhase phase) =>
      _set(phase, BootPhaseStatus.running, message: null);

  BootState succeed(BootPhase phase, {String? message}) =>
      _set(phase, BootPhaseStatus.success, message: message ?? '');

  BootState fail(BootPhase phase, String message,
          {bool isRecoverable = true}) =>
      _set(phase,
          isRecoverable ? BootPhaseStatus.recoverable : BootPhaseStatus.failed,
          message: message);

  @override
  String toString() =>
      'BootState(${phases.map((r) => '${r.phase.name}:${r.status.name}').join(', ')})';
}
