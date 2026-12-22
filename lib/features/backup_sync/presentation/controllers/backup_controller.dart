import 'dart:async';

import 'package:youshu_app/core/isolate/background_executor.dart';
import 'package:youshu_app/core/logging/app_logger.dart';
import 'package:youshu_app/core/backup/backup_cipher.dart';
import 'package:youshu_app/core/backup/backup_service.dart';
import 'package:youshu_app/core/backup/backup_diff.dart';
import 'package:youshu_app/core/backup/restore_service.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/data/repositories/backup_repository.dart';
import 'package:youshu_app/core/di/controller_host.dart';

/// P2 E2：选择性恢复预览明细。
class BackupRangePreview {
  final int matched;
  final int newCount;
  final int existingCount;
  final List<BackupRangeItem> items;

  const BackupRangePreview({
    required this.matched,
    required this.newCount,
    required this.existingCount,
    required this.items,
  });
}

class BackupRangeItem {
  final String id;
  final String date;
  final String note;
  final String type;
  final double amount;
  final String currency;
  final bool exists;

  const BackupRangeItem({
    required this.id,
    required this.date,
    required this.note,
    required this.type,
    required this.amount,
    required this.currency,
    required this.exists,
  });
}

/// 备份 / 快照 / 导入导出控制器（P1-01，从 AppController 拆出）。
///
/// 数据安全约束：
/// - 恢复前必须通过 [BackupRepository.decodeValidatedPayload] 完整性校验
///   （JSON 对象 + `records` 数组 + 关键集合类型正确），校验失败不改动任何数据；
/// - 恢复走 `replaceState(keepSecurity: true)`，保留本机锁屏与云同步登录凭据；
/// - 解析大备份在后台 isolate 执行，避免阻塞主线程。
class BackupController {
  BackupController(this._host);

  final ControllerHost _host;

  BackupRepository get _repo => _host.repositories.backups;

  /// 最近一次恢复操作失败的原因（诊断用，不直接展示给用户）。
  String? lastRestoreError;

  /// 立即生成一份每日快照（同一天只生成一次），并记录备份时间。
  Future<String?> takeSnapshot() async {
    final snap = await _repo.createSnapshot();
    final state = _host.state;
    if (snap != null && state != null) {
      final n = DateTime.now();
      state.raw['lastBackup'] =
          '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')} '
          '${n.hour.toString().padLeft(2, '0')}:${n.minute.toString().padLeft(2, '0')}';
      try {
        await _repo.saveAsync(state);
      } catch (e) {
        AppLogger.warn('快照后回写 lastBackup 失败', scope: 'backup', error: e);
      }
      _host.notify();
    }
    return snap;
  }

  int get snapshotCount => _repo.snapshotCount();

  List<({String id, int count})> listSnapshots() => _repo.listSnapshots();

  ({int count, int size})? get backupInfo => _repo.backupInfo;

  /// 恢复指定日期的每日快照（同步路径：Web / 小数据）。成功返回记录条数。
  int? restoreSnapshot(String id) {
    final text = _repo.readSnapshotText(id);
    final next = _repo.decodeValidatedPayload(text);
    if (next == null) {
      lastRestoreError = text == null ? '快照不存在' : '快照内容未通过完整性校验';
      return null;
    }
    _preserveCurrentBeforeRestoreSync();
    _host.replaceState(next, keepSecurity: true);
    lastRestoreError = null;
    return next.records.length;
  }

  void _preserveCurrentBeforeRestoreSync() {
    try {
      unawaited(_repo.persistence?.snapshotAsync());
    } catch (_) {}
  }

  Future<void> _preserveCurrentBeforeRestore() async {
    try {
      await _repo.createSnapshot();
    } catch (e) {
      AppLogger.warn('恢复前保留当前数据副本失败: $e', scope: 'backup');
    }
  }

  /// 恢复指定日期的每日快照（异步路径：SQLite 密文需后台解密 / 解析）。
  Future<int?> restoreSnapshotAsync(String id) async {
    try {
      final text = await _repo.readSnapshotTextAsync(id);
      final next = await _parseAndValidate(text);
      if (next == null) {
        lastRestoreError = text == null ? '快照不存在' : '快照内容未通过完整性校验';
        return null;
      }
      await _preserveCurrentBeforeRestore();
      _host.replaceState(next, keepSecurity: true);
      lastRestoreError = null;
      return next.records.length;
    } catch (e) {
      lastRestoreError = '$e';
      AppLogger.error('恢复每日快照失败: $e', scope: 'backup');
      return null;
    }
  }

  /// 恢复 .bak 备份（同步路径）。
  bool restoreBackup() {
    final next = _repo.decodeValidatedPayload(_repo.lastBackupText);
    if (next == null) {
      lastRestoreError = '本地备份不存在或未通过完整性校验';
      return false;
    }
    _preserveCurrentBeforeRestoreSync();
    _host.replaceState(next, keepSecurity: true);
    lastRestoreError = null;
    return true;
  }

  /// 恢复 .bak 备份（异步路径，后台解析）。
  Future<bool> restoreBackupAsync() async {
    try {
      final text = await _repo.readBackupTextAsync();
      final next = await _parseAndValidate(text);
      if (next == null) return false;
      await _preserveCurrentBeforeRestore();
      _host.replaceState(next, keepSecurity: true);
      lastRestoreError = null;
      return true;
    } catch (e) {
      lastRestoreError = '恢复本地备份失败：$e';
      AppLogger.error('恢复本地备份失败: $e', scope: 'backup');
      return false;
    }
  }

  /// 本机保存的备份加密密码（空 = 明文 JSON 备份）。
  String get backupPassword => _host.store?.backupPassword() ?? '';

  /// 读取本地 .bak 备份文本（供选择性恢复使用）。
  Future<String?> readLocalBackupText() => _repo.readBackupTextAsync();

  bool _inRange(String date, String from, String to) {
    final d = date.length >= 10 ? date.substring(0, 10) : date;
    return d.compareTo(from) >= 0 && d.compareTo(to) <= 0;
  }

  bool _matchScope(Record r, IcostState backup,
      {Set<String>? accountIds, String? ledger}) {
    if (accountIds != null && accountIds.isNotEmpty) {
      final to = r.toAccountId ?? '';
      if (!accountIds.contains(r.accountId) && !accountIds.contains(to)) {
        return false;
      }
    }
    final lg = (ledger ?? '').trim();
    if (lg.isNotEmpty) {
      final recLedger = '${r.raw['ledger'] ?? ''}'.trim();
      final effective = recLedger.isEmpty ? backup.ledger : recLedger;
      if (effective != lg) return false;
    }
    return true;
  }

  BackupRangePreview _buildRangePreview(
      IcostState current, IcostState backup, String from, String to,
      {Set<String>? accountIds, String? ledger, int sampleLimit = 50}) {
    final currentIds = {for (final r in current.records) r.id};
    final matched = backup.records
        .where((r) =>
            _inRange(r.date, from, to) &&
            _matchScope(r, backup, accountIds: accountIds, ledger: ledger))
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    var fresh = 0, existing = 0;
    final items = <BackupRangeItem>[];
    for (final r in matched) {
      final exists = currentIds.contains(r.id);
      if (exists) {
        existing++;
      } else {
        fresh++;
      }
      if (items.length < sampleLimit) {
        items.add(BackupRangeItem(
          id: r.id,
          date: r.date,
          note: r.note,
          type: r.type,
          amount: r.amount.toDouble(),
          currency: r.currency,
          exists: exists,
        ));
      }
    }
    return BackupRangePreview(
      matched: matched.length,
      newCount: fresh,
      existingCount: existing,
      items: items,
    );
  }

  /// P2 E1/E2：选择性恢复预览（按日期 + 可选账户 / 账本范围），
  /// 返回命中总数、将新增 / 已存在条数以及逐条明细样本。
  Future<BackupRangePreview?> previewLocalBackupRange(String from, String to,
      {Set<String>? accountIds, String? ledger}) async {
    final text = await _repo.readBackupTextAsync();
    if (text == null) return null;
    final b = await decodeBackupText(text);
    if (b == null) return null;
    final cur = _host.state;
    if (cur == null) return null;
    return _buildRangePreview(cur, b, from, to,
        accountIds: accountIds, ledger: ledger);
  }

  /// 选择性恢复执行：把本地备份中 [from, to]（可按账户 / 账本过滤）范围的
  /// 账单并入当前。
  Future<int?> mergeLocalBackupRange(String from, String to,
      {Set<String>? accountIds,
      String? ledger,
      bool includePreferences = false}) async {
    final text = await _repo.readBackupTextAsync();
    if (text == null) return null;
    return mergeBackupRange(text,
        from: from,
        to: to,
        accountIds: accountIds,
        ledger: ledger,
        includePreferences: includePreferences);
  }

  /// P2 E2：本地 .bak 全量恢复前的差异预览（逐条级新增 / 缺失 / 变更统计）。
  Future<BackupDiff?> previewLocalBackupDiff() async {
    final text = await _repo.readBackupTextAsync();
    if (text == null) return null;
    final b = await decodeBackupText(text);
    if (b == null) return null;
    final cur = _host.state;
    if (cur == null) return null;
    return BackupDiff.compare(cur.toJson(), b.toJson());
  }

  /// P2 E2：指定日期快照恢复前的差异预览。
  Future<BackupDiff?> previewSnapshotDiff(String id) async {
    try {
      final text = await _repo.readSnapshotTextAsync(id);
      if (text == null) return null;
      final b = await decodeBackupText(text);
      if (b == null) return null;
      final cur = _host.state;
      if (cur == null) return null;
      return BackupDiff.compare(cur.toJson(), b.toJson());
    } catch (_) {
      return null;
    }
  }

  /// 选择性恢复：只把备份中 [from, to]（yyyy-MM-dd，含端点）日期范围内的
  /// 账单合并进当前数据，其余全部保持当前不变——**只增不删**，
  /// 不会用备份覆盖账户结构 / 设置 / 范围外账单。
  ///
  /// 备份账单引用的账户 / 分类 / 标签若当前缺失，会一并补齐，避免引用悬空。
  /// 同 id 的账单以当前版本为准（不覆盖用户在当前账本里的修改）。
  /// 返回导入条数；失败返回 null。
  Future<int?> mergeBackupRange(String text,
      {required String from,
      required String to,
      String? password,
      Set<String>? accountIds,
      String? ledger,
      bool includePreferences = false}) async {
    final backup = await _parseAndValidate(text, password: password);
    if (backup == null) return null;
    final store = _host.store;
    if (store == null) return null;
    final state = store.state;

    var preferencesChanged = false;
    if (includePreferences) {
      preferencesChanged = _mergePreferenceSettings(state, backup);
    }

    final picked = backup.records
        .where((r) =>
            _inRange(r.date, from, to) &&
            _matchScope(r, backup, accountIds: accountIds, ledger: ledger))
        .toList();
    if (picked.isEmpty) {
      if (preferencesChanged) _host.commit();
      return 0;
    }

    // 补齐被引用但当前缺失的账户 / 分类 / 标签（只增不改）
    final curAcc = {for (final a in state.accounts) a.id};
    for (final a in backup.accounts) {
      if (!curAcc.contains(a.id)) state.raw['accounts'].add(a.raw);
    }
    final curCat = {for (final c in state.categories) c.id};
    for (final c in backup.categories) {
      if (!curCat.contains(c.id)) state.raw['categories'].add(c.raw);
    }
    final curTag = {for (final t in state.tags) t.id};
    for (final t in backup.tags) {
      if (!curTag.contains(t.id)) state.raw['tags'].add(t.raw);
    }

    final existing = {for (final r in state.records) r.id};
    var added = 0;
    final list = state.raw['records'];
    if (list is! List) return null;
    for (final r in picked) {
      if (existing.contains(r.id)) continue;
      list.add(r.raw);
      existing.add(r.id);
      added++;
    }
    if (added > 0) {
      store.markRecordsChanged();
    }
    if (added > 0 || preferencesChanged) {
      _host.commit();
    }
    lastRestoreError = null;
    return added;
  }

  /// 选择性恢复时合并用户偏好设置。
  ///
  /// 仅恢复主题、金额显示、预算、汇率、周起始日、功能入口显隐等配置；
  /// 锁屏密码、备份密码、云同步与 WebDAV 登录凭据始终保留本机值，避免
  /// 选择性导入改变登录态或把旧设备凭据写入当前设备。
  bool _mergePreferenceSettings(IcostState current, IcostState backup) {
    var changed = false;

    const topLevelKeys = <String>[
      'theme',
      'hideAmounts',
      'budget',
      'categoryBudget',
    ];
    for (final key in topLevelKeys) {
      if (backup.raw.containsKey(key)) {
        current.raw[key] = backup.raw[key];
        changed = true;
      }
    }

    const protectedSettingKeys = <String>{
      'pin',
      'password',
      'faceId',
      'backupPass',
      'cloudbase',
      'webdav',
    };
    final incoming = backup.settings.raw;
    final target = current.settings.raw;
    for (final entry in incoming.entries) {
      if (protectedSettingKeys.contains(entry.key)) continue;
      target[entry.key] = entry.value;
      changed = true;
    }
    return changed;
  }

  /// 导入外部 JSON 备份文本（先做完整性校验，再替换状态并保留本机安全设置）。
  /// 加密备份（YSBK1:）自动用 [password] 或本机保存的备份密码解密。
  Future<bool> importJsonText(String text,
      {bool keepSecurity = true, String? password}) async {
    final next = await _parseAndValidate(text, password: password);
    if (next == null) return false;
    await _preserveCurrentBeforeRestore();
    _host.replaceState(next, keepSecurity: keepSecurity);
    lastRestoreError = null;
    return true;
  }

  /// 解析并校验云端/外部备份文本（支持明文 JSON 与 YSBK1 加密备份）。
  Future<IcostState?> decodeBackupText(String text, {String? password}) =>
      _parseAndValidate(text, password: password);

  /// 校验并解析一份备份文本：加密备份先在后台 isolate 解密，再在后台 isolate 解析。
  Future<IcostState?> _parseAndValidate(String? text,
      {String? password}) async {
    if (text == null || text.trim().isEmpty) {
      lastRestoreError = '备份内容为空';
      return null;
    }
    var body = text;
    try {
      if (BackupCipher.isEncrypted(body)) {
        final pass = (password ?? backupPassword).trim();
        if (pass.isEmpty) {
          lastRestoreError = '这是加密备份，请先输入备份密码';
          return null;
        }
        final plain = await openBackupTextAsync(body, pass);
        if (plain == null) {
          lastRestoreError = '备份密码错误或文件已损坏';
          return null;
        }
        body = plain;
      }
      // P0-02 / P0-06：解析只在后台 isolate 执行；失败或超时绝不在主线程
      // 同步解析整份大备份，也绝不带着未校验的数据覆盖现有账本。
      final parsed =
          await BackgroundTaskExecutor.instance.run<String, IcostState?>(
        entry: parseIcostStateText,
        message: body,
        label: 'backup.parseAndValidate',
        timeout: const Duration(seconds: 30),
      );
      if (parsed == null) {
        lastRestoreError = '备份不是有效的 JSON 数据对象';
        return null;
      }
      final validationError = RestoreService.validateParsed(parsed,
          isValidShape: _repo.isValidStateShape);
      if (validationError != null) {
        lastRestoreError = validationError;
        return null;
      }
      return parsed;
    } catch (e) {
      lastRestoreError = '备份解析失败（后台任务异常）：$e';
      AppLogger.error('备份解析失败: $e', scope: 'backup');
      return null;
    }
  }

  String exportJsonText() {
    final state = _host.state ?? IcostState.fromJson(<String, dynamic>{});
    final text = Exporter.json(state);
    final pass = backupPassword;
    if (pass.isEmpty) return text;
    return BackupCipher.seal(text, pass);
  }

  /// 整包导出（JSON 编码 / 密码加密都在后台 isolate），供同步上传 / 分享使用。
  /// 传 [password] 或本机设置了备份密码时导出为 YSBK1 加密备份。
  Future<String> exportJsonTextAsync({String? password}) async {
    final state = _host.state ?? IcostState.fromJson(<String, dynamic>{});
    final plain = await Exporter.jsonAsync(state);
    final pass = (password ?? backupPassword).trim();
    if (pass.isEmpty) return plain;
    return sealBackupTextAsync(plain, pass);
  }
}
