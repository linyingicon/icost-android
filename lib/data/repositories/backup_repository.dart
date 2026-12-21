import 'package:youshu_app/core/errors/app_exception.dart';
import 'package:youshu_app/core/backup/backup_validator.dart';
import 'package:youshu_app/core/backup/restore_guard.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';

/// 提供当前持久化实现（可能为 null：尚未初始化 / Web 无文件）。
typedef PersistenceProvider = StatePersistence? Function();

/// 备份 / 快照 / 本地持久化的数据访问抽象（P1-02 / P1-06）。
///
/// 只负责与 [StatePersistence] 交互，不持有业务状态、不触发界面通知；
/// 恢复后的状态替换由 BackupController 完成。
class BackupRepository {
  BackupRepository(this.persistenceProvider);

  final PersistenceProvider persistenceProvider;

  StatePersistence? get persistence => persistenceProvider();

  bool get available => persistence != null;

  String? get dataPath => persistence?.path;

  String? get lastBackupText => persistence?.readBackupText();

  ({int count, int size})? get backupInfo => persistence?.backupInfo;

  int snapshotCount() => persistence?.snapshotCount() ?? 0;

  List<({String id, int count})> listSnapshots() =>
      persistence?.listSnapshots() ?? const [];

  String? readSnapshotText(String id) => persistence?.readSnapshotText(id);

  Future<String?> readSnapshotTextAsync(String id) async =>
      persistence?.readSnapshotTextAsync(id);

  Future<String?> readBackupTextAsync() async =>
      persistence?.readBackupTextAsync();

  Future<void> waitForWrites() async => persistence?.waitForWrites();

  Future<void> saveAsync(IcostState state) async {
    final p = persistence;
    if (p == null) return;
    try {
      await p.saveAsync(state);
    } catch (e, st) {
      throw mapToAppException(e,
          stackTrace: st, fallbackCode: AppErrorCode.storage);
    }
  }

  Future<String?> createSnapshot({int keep = 7}) async {
    final p = persistence;
    if (p == null) return null;
    try {
      await p.waitForWrites();
      return await p.snapshotAsync(keep: keep);
    } catch (e, st) {
      throw BackupException('创建快照失败', cause: e, stackTrace: st);
    }
  }

  /// 结构校验（委托 [BackupValidator]，保持原有 API）。
  bool isValidStateShape(Map<String, dynamic> raw) =>
      BackupValidator.isValidStateShape(raw);

  /// 解析并校验备份 / 快照内容：必须是 JSON 对象、`records` 为数组，且模型
  /// 版本不得高于当前应用（与异步路径 `RestoreService.validateParsed` 一致）。
  ///
  /// 校验失败返回 null（不修改任何现有数据）。
  IcostState? decodeValidatedPayload(String? text) =>
      RestoreGuard.decodeVerifiedSync(text).state;

  Future<void> wipe() async {
    final p = persistence;
    if (p == null) return;
    try {
      await p.wipeAsync();
    } catch (e, st) {
      throw BackupException('清空本地数据失败', cause: e, stackTrace: st);
    }
  }
}
