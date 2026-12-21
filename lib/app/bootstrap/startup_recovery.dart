/// 启动失败 / 超时的只读恢复策略（P0-01 / 目录重构）。
///
/// 原则：数据安全优先——超时或损坏时绝不覆盖原始账本，只进入只读保护，
/// 由用户通过「重试加载」「恢复备份」恢复。
library;

import '../../data/models/models.dart';

class StartupRecovery {
  StartupRecovery._();

  static const String timeoutNote = '数据加载超时，已以只读模式启动；请检查网络或存储空间';
  static const String corruptNote = '数据文件损坏，已进入只读保护';
  static const String fallbackEmptyNote = '载入异常，已以干净状态启动（只读保护，未写盘）';

  /// 只读兜底用的空状态（不落盘）。
  static IcostState emptyFallbackState() =>
      IcostState.fromJson(<String, dynamic>{});
}
