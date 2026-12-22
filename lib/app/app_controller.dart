import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/features/analytics/domain/usecases/spike_alert.dart';
import 'package:youshu_app/features/reminders/domain/entities/todo.dart';
import 'package:youshu_app/features/reminders/data/notifications.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/core/database/database_connection.dart';
import 'package:youshu_app/core/storage/file_storage.dart';
import 'package:youshu_app/data/data_health.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/data/home_widget_bridge.dart';
import 'package:youshu_app/features/investments/data/stock.dart';
import 'package:youshu_app/data/datasources/cloudbase.dart';
import 'package:youshu_app/data/datasources/remote_config.dart';
import 'package:youshu_app/core/utils/app_update.dart';
import 'package:youshu_app/core/utils/check_update.dart';
import 'package:youshu_app/core/utils/app_install.dart';
import 'package:youshu_app/data/migrations/boot_migration.dart';
import 'package:youshu_app/app/bootstrap/startup_coordinator.dart';
import 'package:youshu_app/app/bootstrap/dependency_initializer.dart';
import 'package:youshu_app/app/bootstrap/startup_recovery.dart';
import 'package:youshu_app/app/config/app_config.dart';
import 'package:youshu_app/app/di/dependency_container.dart';
import 'package:youshu_app/core/logging/app_logger.dart';
import 'package:youshu_app/features/accounts/presentation/controllers/account_controller.dart';
import 'package:youshu_app/features/analytics/presentation/controllers/analytics_controller.dart';
import 'package:youshu_app/features/assets/presentation/controllers/asset_controller.dart';
import 'package:youshu_app/core/backup/backup_diff.dart';
import 'package:youshu_app/features/backup_sync/presentation/controllers/backup_controller.dart';
import 'package:youshu_app/features/benefits/presentation/controllers/benefit_controller.dart';
import 'package:youshu_app/features/budgets/presentation/controllers/budget_controller.dart';
import 'package:youshu_app/features/ledgers/presentation/controllers/ledger_controller.dart';
import 'package:youshu_app/data/migrations/migration_controller.dart';
import 'package:youshu_app/features/settings/presentation/controllers/settings_controller.dart';
import 'package:youshu_app/core/sync/sync_engine.dart';
import 'package:youshu_app/features/records/presentation/controllers/transaction_controller.dart';
import 'package:youshu_app/data/repositories/repositories.dart';

// 每日检查逻辑（更新 / 预算 / 异常消费 / 待办提醒）拆到 part：app_controller_checks.dart
part 'app_controller_checks.dart';

/// 全应用唯一的数据入口：持有 state / store，写操作后统一落盘并通知界面刷新。
/// 全局「立即锁定」信号：密码页触发后，App 根部件切到锁屏页。
final ValueNotifier<int> lockNowTick = ValueNotifier<int>(0);

/// 请求立即锁定（仅在已设置密码时由根部件判定是否真的锁屏）。
void requestImmediateLock() => lockNowTick.value++;

/// 每日更新检测：发现新版本时把结果放到这里，由根部件弹「是否更新」提醒。
final ValueNotifier<AppRelease?> updatePromptTick =
    ValueNotifier<AppRelease?>(null);

/// 请求弹出更新提醒（供检查更新页 / 手动触发复用）。
void promptUpdate(AppRelease release) => updatePromptTick.value = release;

class AppController extends ChangeNotifier {
  AppController() {
    _deps = initializeAppDependencies(
      storeProvider: _repoStore,
      persistenceProvider: () => _file,
      stateOf: () => _state,
      storeOf: () => _store,
      commit: commit,
      notify: notifyListeners,
      readOnlyOf: () => _readOnly,
      replaceStateOf: (IcostState next, {bool keepSecurity = false}) =>
          replaceState(next, keepSecurity: keepSecurity),
      saveNow: _saveNow,
    );
  }

  late final AppDependencies _deps;

  /// 依赖容器（Repository 与领域控制器），生命周期与本控制器一致。
  AppDependencies get dependencies => _deps;

  /// 全部 Repository 的聚合入口（P1-02）。
  AppRepositories get repositories => _deps.repositories;

  AccountController get accountController => _deps.accounts;
  TransactionController get transactionController => _deps.transactions;
  BudgetController get budgetController => _deps.budgets;
  LedgerController get ledgerController => _deps.ledgers;
  AnalyticsController get analyticsController => _deps.analytics;
  AssetController get assetController => _deps.assets;
  SettingsController get settingsController => _deps.settings;
  BenefitController get benefitController => _deps.benefits;
  BackupController get backupController => _deps.backups;
  MigrationController get migrationController => _deps.migrations;
  SyncController get syncController => _deps.sync;

  Store _repoStore() {
    final s = _store;
    if (s != null) return s;
    final st = _state;
    if (st != null) return _store = Store(st);
    throw StateError('数据尚未就绪');
  }

  IcostState? _state;
  Store? _store;
  StatePersistence? _file;
  String? loadNote;

  /// 启动阶段状态机（P0-01）：每个阶段独立状态，失败时带明确原因。
  BootState _bootState = BootState.initial();
  BootState get bootState => _bootState;

  /// 最近一次数据健康检查报告（P0-10）：只报告，不自动清空 / 修改数据。
  DataHealthReport? _lastHealthReport;
  DataHealthReport? get lastHealthReport => _lastHealthReport;

  /// 启动 load 单飞：并发调用复用同一个 Future，防止重复初始化 / 互相等待。
  Future<void>? _loadFuture;

  /// 保存版本号：用于合并连续写入并确保最后一次修改一定落盘（P0-05）。
  int _saveDirtyVersion = 0;
  int _savedVersion = 0;
  Future<void>? _flushFuture;

  void _bootStart(BootPhase phase) {
    _bootState = _bootState.start(phase);
  }

  void _bootOk(BootPhase phase, {String? message}) {
    _bootState = _bootState.succeed(phase, message: message);
  }

  void _bootFail(BootPhase phase, String message, {bool recoverable = true}) {
    _bootState = _bootState.fail(phase, message, isRecoverable: recoverable);
  }

  IcostState? get state => _state;
  Store? get store => _store;

  /// 只读保护：读盘失败 / 文件损坏时置 true，禁止任何回退状态写回磁盘，
  /// 等待用户显式恢复备份或清空数据后再解除。
  bool _readOnly = false;
  bool get readOnly => _readOnly;

  /// 把某个状态安全装配成可用的 store：先建 store，再逐项跑迁移，
  /// 任何一步失败都不会阻断后续步骤，也不会把异常抛出去卡住启动。
  /// [persist] 为 false 时只装配内存，不回写磁盘（异常兜底路径必须传 false，
  /// 否则会用空状态 / 样本状态覆盖掉可能还能恢复的原文件）。
  void _assemble(IcostState st,
      {bool persist = true, bool runMigrations = true}) {
    _state = st;
    // 关键：store 必须最先就绪且绑定最新 state。启动页只等 store，等不到就一直转圈。
    // Store 构造很轻（仅持有引用），重复装配无副作用。
    _store = Store(st);
    if (runMigrations) {
      _runMigrations(st);
      _checkHealthQuietly(st);
      safeRun(() => _runDueJobs());
      // 迁移可能修正了余额（例如积分虚高），立即落盘，避免下次启动重复计算
      if (persist) safeRun(() => _saveNow(st));
    }
    // 首屏必须在同步装配完成后立刻通知一次：旧实现把迁移放在通知之前，
    // 迁移一旦在真实老数据上卡住，notifyListeners 永远到不了，界面就停在
    // 「有数 + 转圈」，且 store 已非 null 让看门狗/逃生按钮判定失效。
    notifyListeners();
    debugPrint('BOOT_DIAG assemble_notified store=${_store != null}');
  }

  /// 统一落盘入口：只读保护期间（文件损坏 / 读盘失败 / 超时兜底）
  /// 所有迁移和启动任务都不得写盘，避免把空状态或样本状态覆盖到原文件。
  /// 最近一次保存失败横幅的文案（成功后只清除这一条，不影响健康检查提示）。
  String? _saveErrorNote;

  void _saveNow(IcostState st) {
    if (_readOnly) return;
    final file = _file;
    if (file == null) return;
    // 保存失败不得静默吞掉：写入日志并提示用户导出备份（P0-05）。
    unawaited(file.saveAsync(st).then((_) {
      _savedVersion = _saveDirtyVersion;
      _clearSaveErrorIfResolved();
      // v1.5.22：数据落盘成功后顺手刷新桌面小组件快照（失败静默，不影响保存）
      final store = _store;
      if (store != null) unawaited(HomeWidgetBridge.update(store));
    }).catchError((Object e, StackTrace st) {
      _reportSaveFailure(e, st);
    }));
  }

  /// 保存已成功落盘时自动收起旧的「保存失败」横幅，避免一次偶发失败永久显示。
  void _clearSaveErrorIfResolved() {
    final note = _saveErrorNote;
    if (note != null && loadNote == note) {
      _saveErrorNote = null;
      loadNote = null;
      notifyListeners();
    }
  }

  /// 去掉异常里过长/换行的技术细节，保留能定位问题的关键原因。
  static String _shortSaveError(Object e) {
    final text = '$e'.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.length <= 140) return text;
    return '${text.substring(0, 140)}…';
  }

  void _reportSaveFailure(Object e, [StackTrace? st]) {
    AppLogger.error('保存失败: $e', scope: 'storage', stackTrace: st);
    final note = '保存失败：${_shortSaveError(e)}；数据仍保留在内存中，请先导出备份';
    _saveErrorNote = note;
    if (loadNote != note) {
      loadNote = note;
      notifyListeners();
    }
  }

  void _checkHealthQuietly(IcostState st) {
    try {
      final report = DataHealthChecker.check(st);
      _lastHealthReport = report;
      if (report.issues.isNotEmpty) {
        AppLogger.warn('数据健康检查: ${report.summary}', scope: 'health');
      }
      if (report.hasFatalIssues) {
        loadNote = '数据校验发现异常：${report.summary}';
      } else if (report.hasRecoverableIssues && loadNote == null) {
        // 只提示，不自动清空或修改；用户可从备份页恢复或导出备份。
        loadNote = '数据检查发现异常：${report.summary}';
      }
    } catch (e) {
      // 健康检查失败不影响加载，但记录日志，绝不因此清空数据。
      AppLogger.warn('数据健康检查异常: $e', scope: 'health');
    }
  }

  /// 重新执行启动加载（供启动失败 / 只读兜底后的「重试加载」入口使用）。
  /// 单飞复用：正在加载时直接返回同一个 Future；重试失败不会覆盖当前可用状态。
  Future<void> retryLoad() {
    final existing = _loadFuture;
    if (existing != null) return existing;
    _bootState = BootState.initial();
    return load();
  }

  /// 执行数据迁移：委托 MigrationController（每项独立容错，失败不阻断启动）。
  void _runMigrations(IcostState st) {
    _deps.migrations.runAll(st);
  }

  /// 单项安全执行：吞掉异常，避免一个迁移失败阻断其余步骤或启动。
  void safeRun(void Function() fn) {
    try {
      fn();
    } catch (e, st) {
      // 不阻断主流程，但必须留日志便于排查（脱敏，不带用户数据）。
      AppLogger.warn('safeRun 捕获异常: $e', scope: 'boot', stackTrace: st);
    }
  }

  /// 手动触发：把当前数据按最新规则重新规范化（数据中心入口）。
  /// 返回本次是否改动了数据。
  bool syncLegacyDataToCurrentRules() {
    final st = _state;
    final store = _store;
    if (st == null || store == null) return false;
    // 强制重跑，忽略版本标记
    final changed = store.normalizeRulesToCurrent();
    st.raw['ruleSchemaVersion'] = MigrationController.kRuleSchemaVersion;
    commit();
    if (changed) _saveNow(st);
    return changed;
  }

  /// 启动加载（P0-01 单飞）：重复调用复用同一个 Future，防止重复初始化与死锁。
  Future<void> load() {
    final existing = _loadFuture;
    if (existing != null) return existing;
    late final Future<void> task;
    task = _loadOnce().whenComplete(() {
      if (identical(_loadFuture, task)) _loadFuture = null;
    });
    _loadFuture = task;
    return task;
  }

  Future<void> _loadOnce() async {
    debugPrint('BOOT_DIAG load_start');
    _bootOk(BootPhase.flutterInit, message: 'Flutter 已初始化');
    // 终极兜底：无论内部发生什么（异常、插件卡死、脏数据），
    // 都在超时后强制装配一个可用 store 并通知，绝不停在启动转圈页。
    //
    // 看门狗：覆盖安装旧数据时，SQLite 打开 / 旧快照读取这一链路曾在真机上
    // 挂起，导致下面的 await 一直没有返回、首屏永久转圈。这里用一个独立
    // 计时器在 12 秒后强制让界面可交互（只读、不落盘）；若 load 随后成功
    // 返回，会被正常状态替换。看门狗只兜底 store 装配，不影响正常流程。
    final watchdog = Timer(AppConfig.controllerBootWatchdogTimeout, () {
      debugPrint('BOOT_DIAG controller_watchdog store=${_store != null}');
      if (!_disposed && _store == null) {
        forceBootReady();
        notifyListeners();
      }
    });
    try {
      await _loadInner().timeout(AppConfig.loadHardTimeout);
    } catch (e, st) {
      AppLogger.error('启动加载异常: $e', scope: 'boot', stackTrace: st);
      _bootFail(_bootState.currentRunning ?? BootPhase.dataLoad, '启动加载失败：$e');
      if (_store == null) {
        IcostState? fresh;
        try {
          fresh = await buildFreshState().timeout(const Duration(seconds: 4));
        } catch (_) {}
        _readOnly = true;
        _assemble(fresh ?? IcostState.fromJson(<String, dynamic>{}),
            persist: false);
        loadNote = '载入异常，已以干净状态启动（只读保护，未写盘）';
      }
    } finally {
      debugPrint(
          'BOOT_DIAG load_finally cancel_controller_watchdog store=${_store != null}');
      watchdog.cancel();
      // finally 保证即使上面再次抛错，只要有 state 就一定补上 store
      if (_state != null && _store == null) {
        _store = Store(_state!);
      }
      if (_store != null && !_readOnly && !_bootState.hasFailure) {
        _bootOk(BootPhase.homeReady, message: '首页就绪');
      }
      notifyListeners();
      // 首屏已经可以交互：每日备份（文件复制）放到之后异步做，
      // 不再占用冷启动的关键路径。
      _snapshotInBackground();
      // 开启自动同步时，启动后立即双向同步一次：既补传上次退出前的改动，
      // 也拉取其它设备较新的数据（多端同步）。延后 2 秒避开首屏渲染。
      if (autoSyncEnabled || webdavAutoSyncEnabled) {
        Timer(const Duration(seconds: 2), () {
          if (autoSyncEnabled) unawaited(autoSyncNow(force: true));
          if (webdavAutoSyncEnabled) unawaited(webdavAutoSyncNow(force: true));
        });
      } else {
        _deps.sync.scheduleAutoSync();
      }
      // 按用户设定的时间定时同步
      _deps.sync.ensureTimedSyncTimer();
      // 前台每分钟检查一次到期的延迟到账，跨过到期日也能自动入账
      _ensureAutoArrivalTimer();
    }
  }

  Timer? _autoArrivalTimer;

  /// 前台定时检查到期自动到账：App 一直停在前台跨过到期日时，_runDueJobs
  /// 不会再次触发，这里每分钟补一次，做到「到时间自动到账、无需手动操作」。
  void _ensureAutoArrivalTimer() {
    _autoArrivalTimer?.cancel();
    _autoArrivalTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      final s = _store;
      if (s == null || _disposed) return;
      try {
        final n = s.runAutoArrivals();
        if (n > 0) commit();
      } catch (_) {
        // 定时入账失败保持页面可用，下一次 tick 或启动/回前台会重试
      }
    });
  }

  void _snapshotInBackground() {
    final f = _file;
    final st = _state;
    if (f == null || st == null || !st.settings.autoBackup || _readOnly) return;
    unawaited(Future<void>(() async {
      try {
        await f.waitForWrites();
        await f.snapshotAsync();
      } catch (_) {}
    }));
  }

  Future<void> _loadInner() async {
    try {
      _bootStart(BootPhase.configRead);
      final path = await appStatePath();
      final dbPath = await appDatabasePath();
      // 旧 JSON 与新 SQLite 共用原密钥；旧 JSON/.bak/每日快照始终保留作回退。
      final keyPath = await appKeyPath();
      _bootOk(BootPhase.configRead);
      _bootStart(BootPhase.databaseInit);
      _file = createStateStore(dbPath, path, keyPath: keyPath);
      _bootOk(BootPhase.databaseInit);
      _bootStart(BootPhase.decrypt);
      _bootStart(BootPhase.dataLoad);
      debugPrint('BOOT_DIAG storage_load_start');
      final result = await _file!.loadAsync();
      debugPrint('BOOT_DIAG storage_load_done status=${result.status}');
      if (result.status == LoadStatus.ok && result.state != null) {
        _bootOk(BootPhase.decrypt);
        _bootOk(BootPhase.dataLoad);
        _bootStart(BootPhase.dataValidate);
        final fromBackup = result.error != null && result.error!.isNotEmpty;
        // loadNote 是「异常/只读保护」横幅专用字段：正常加载成功必须清空，
        // 否则「本地数据 N 笔」这类正常统计会误显示为红色警告。
        // 仅当确实从 .bak 恢复（有明确 error 说明）时才提示用户。
        loadNote = fromBackup
            ? '${result.error}（${result.state!.records.length} 笔，已避免覆盖备份）'
            : null;
        // 数据校验：只读检查，不修改原始数据（P0-10）。
        _checkHealthQuietly(result.state!);
        _bootOk(BootPhase.dataValidate);
        _bootStart(BootPhase.stateInit);
        // 从 .bak 恢复出来的是可解析数据，允许正常迁移并写回主文件；
        // 底层 _healthy=false 保证不会把损坏主文件复制成 .bak。
        // 只要错误原因来自 SQLite 自身（打开失败 / 校验失败 / 结构无效 /
        // 读取超时），一律进入只读保护，避免用旧 JSON 覆盖可能仍可恢复的主数据。
        final err = result.error ?? '';
        _readOnly = err.contains('SQLite 打开失败') ||
            err.contains('SQLite 数据校验失败') ||
            err.contains('SQLite 数据结构无效') ||
            err.contains('本地数据库读取超时');
        // 先把原始数据轻量装配并通知，UI 立即离开转圈页、可交互；
        // 迁移 / 到期补记移到后台 isolate，绝不占死主 isolate。
        _assemble(result.state!, persist: false, runMigrations: false);
        await _applyBootMigrationsInBackground(result.state!,
            persist: !_readOnly);
        _bootOk(BootPhase.stateInit);
      } else if (result.status == LoadStatus.corrupt) {
        _bootOk(BootPhase.decrypt);
        _bootFail(BootPhase.dataLoad, result.error ?? '数据损坏，已进入只读保护');
        _bootFail(BootPhase.dataValidate, '数据未通过校验');
        // 存储层会给出更具体的原因（如加密密钥丢失），没有时用通用文案
        if (_store != null) {
          // 重试加载遇到损坏：保留当前已装配状态，避免把兜底空状态固化覆盖。
          loadNote = result.error ?? '数据文件损坏，请从备份恢复（只读保护）';
          _readOnly = true;
          throw StateError(loadNote!);
        }
        loadNote = result.error ?? '数据文件损坏，已进入只读保护';
        _readOnly = true;
        _assemble(IcostState.fromJson(<String, dynamic>{}), persist: false);
      } else {
        // 首次启动：写入干净的空状态，不再塞入任何示例数据
        _bootOk(BootPhase.decrypt);
        _bootOk(BootPhase.dataLoad);
        _bootStart(BootPhase.dataValidate);
        final fresh = await buildFreshState();
        _checkHealthQuietly(fresh);
        _bootOk(BootPhase.dataValidate);
        _bootStart(BootPhase.stateInit);
        loadNote = '空数据（首次启动）';
        _readOnly = false;
        _assemble(fresh);
        _bootOk(BootPhase.stateInit);
      }
    } catch (e, errStack) {
      // 读盘/插件异常：退回干净初始状态，仍然保证 store 就绪
      AppLogger.error('本地数据加载失败: $e', scope: 'boot', stackTrace: errStack);
      _bootFail(_bootState.currentRunning ?? BootPhase.dataLoad, '本地数据加载失败：$e');
      if (_store != null) {
        // 已有可用状态（重试场景）：保留现状，不覆盖用户数据。
        loadNote = '重新加载失败：$e（已保留当前数据）';
        rethrow;
      }
      IcostState? st;
      try {
        st = await buildFreshState();
        loadNote = '空数据（本地存储不可用：$e）';
      } catch (_) {
        st = IcostState.fromJson(<String, dynamic>{});
        loadNote = '载入失败：$e';
      }
      _readOnly = true;
      _assemble(st, persist: false);
    }
  }

  /// 把启动迁移 + 到期补记放到后台 isolate 执行。
  ///
  /// 主线程在调用前已经用 [_assemble](runMigrations:false) 让 store 就绪并
  /// notifyListeners，界面已可交互。这里即使因真实老数据在某个迁移步骤上
  /// 极慢甚至卡死，也只占住后台 isolate，主界面始终可点、可退出，彻底根治
  /// 「覆盖安装后停在转圈页、按钮点不动」。迁移结果带超时保护，超时/异常时
  /// 直接放弃（保留未迁移但可读的原始数据），绝不反写主线程。
  Future<void> _applyBootMigrationsInBackground(IcostState st,
      {bool persist = true}) async {
    // 迁移在后台 isolate 对「调用时快照」执行；此时界面已可交互，用户可能
    // 就地修改了同一个 IcostState（实例身份不变）。用保存版本号记录这段
    // 时间有没有新写入，有则放弃回填，避免覆盖用户刚记的账。
    final versionBefore = _saveDirtyVersion;
    Map<String, dynamic>? result;
    try {
      // 参数与返回值都直接用模型对象：json 编解码在后台 isolate 内部完成，
      // 主线程不再同步 encode/decode 几十 MB 的账本 JSON。
      result = await compute<Map<String, dynamic>, Map<String, dynamic>>(
        runBootMigrationsEntry,
        st.toJson(),
      ).timeout(const Duration(seconds: 120));
    } catch (_) {
      // 后台迁移超时 / 崩溃：保留未迁移的原始数据，界面依然可用。
      return;
    }
    if (_disposed) return;

    // 若 state 已被替换成别的实例，放弃回填。
    if (!identical(_state, st)) return;
    // 迁移窗口内用户已就地修改（版本前进）：放弃回填，避免覆盖新数据。
    if (_saveDirtyVersion != versionBefore) return;

    final errs = result['errors'];
    if (errs is List && errs.isNotEmpty) {
      AppLogger.warn('启动迁移部分步骤失败(${errs.length}): ${errs.take(3).join('; ')}',
          scope: 'boot');
    }
    final migrated = result['state'];
    if (migrated is! IcostState) return;

    _state = migrated;
    _store = Store(migrated);
    _checkHealthQuietly(migrated);
    // 不写 loadNote：补记是正常行为，loadNote 专用于异常/只读横幅，
    // 写普通统计文案会被 AppShell 当成红色警告弹出来。
    if (persist) safeRun(() => _saveNow(migrated));
    notifyListeners();
  }

  /// 股票每日盈亏：闭市后首次打开应用时刷新行情，并生成当日盈亏记录。
  /// 记录不改余额、不计收支与预算；网络失败静默跳过，不影响启动。
  Future<void> syncStockDailyPnl() async {
    final store = _store;
    if (store == null) return;
    var changed = false;
    for (final acc in List<Account>.from(store.state.accounts)) {
      if (acc.type != 'invest') continue;
      final hs =
          stockHoldings(acc).where((h) => h.code.trim().isNotEmpty).toList();
      if (hs.isEmpty) continue;
      try {
        final quotes = await fetchStockQuotes(hs);
        if (quotes.isEmpty) continue;
        final n = applyStockQuotes(acc, quotes);
        final made = generateStockDailyPnl(store, acc, quotes);
        if (n > 0 || made > 0) {
          syncStockBalance(store, acc);
          changed = true;
        }
      } catch (_) {
        // 行情接口失败时保持上次价格，不生成盈亏记录
      }
    }
    if (changed) commit();
  }

  /// 在线热更新：静默拉取并应用远程配置。供启动后后台调用，任何失败都吞掉。
  /// 返回是否成功应用了新配置。
  Future<bool> silentUpdateRemoteConfig() async {
    final store = _store;
    if (store == null) return false;
    final m = store.cloudbaseMap();
    final cfg = CloudBaseConfig.fromMap(<String, dynamic>{
      'env': m['env'] ?? '',
      'region': m['region'] ?? 'cn',
      'username': m['username'] ?? '',
      'password': m['password'] ?? '',
      'deviceId': store.cloudbaseDeviceId(),
    });
    if (cfg.env.trim().isEmpty ||
        cfg.username.trim().isEmpty ||
        cfg.password.isEmpty) {
      return false;
    }
    final fetcher = RemoteConfigFetcher(cfg);
    try {
      final result = await fetcher.fetch();
      if (!result.ok || result.data == null) return false;
      final changed = store.applyRemoteConfig(result.data!);
      if (changed) {
        commit();
        unawaited(flush());
      }
      return changed;
    } catch (_) {
      return false;
    } finally {
      fetcher.close();
    }
  }

  /// 日期键（本地时区），用于「每天只检测一次」去重。可传入 now 便于测试。
  static String updateCheckDay({DateTime? now}) {
    final n = now ?? DateTime.now();
    String p(int v) => v.toString().padLeft(2, '0');
    return '${n.year}-${p(n.month)}-${p(n.day)}';
  }

  /// 启动时补记到期的分期 / 周期账单 / 自动存钱（对齐 Web app.js 启动逻辑）。
  /// 全部在 store 上原地执行，任何异常都不影响 App 正常打开。
  void _runDueJobs() {
    final s = _store;
    if (s == null) return;
    try {
      final n = s.runPeriodic() + s.runAutoSaving() + s.runDueSubscriptions();
      // 到期自动全额入账（转账 / 收支 / 退款 / 报销，仅勾选过的记录）
      final auto = s.runAutoArrivals();
      // Pulse 积分到期转入 Reward+ 积分账户
      final posted = s.postPendingRcPoints();
      // 仅在已有载入异常时追加说明；loadNote 是给异常横幅看的，
      // 正常启动时不能凭空造出「· 自动生成 n 笔」这种以分隔符开头的假异常。
      if (n > 0 && loadNote != null) loadNote = '$loadNote · 自动生成 $n 笔';
      if (auto > 0 && loadNote != null) loadNote = '$loadNote · 自动入账 $auto 笔';
      if (n > 0 || auto > 0 || posted > 0) _saveNow(_state!);
    } catch (_) {
      // 调度失败保持页面可用，不阻断启动
    }
    _snapNet();
  }

  /// 每日净资产快照（对齐 Web snapNet）：每天首次打开 / 保存时记一次
  void _snapNet() {
    final s = _store;
    final st = _state;
    if (s == null || st == null) return;
    try {
      final n = DateTime.now();
      final key =
          '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
      final netChanged = s.snapNet(key);
      final debtChanged = s.snapDebt(key);
      if (netChanged || debtChanged) _saveNow(st);
    } catch (_) {
      // 快照失败不影响主流程
    }
  }

  /// 回到前台时再跑一次（跨天 / 跨月补记）
  void resume() {
    _runDueJobs();
    notifyListeners();
  }

  bool _saveScheduled = false;

  /// 每次写操作后调用：先让界面第一时间响应，再把落盘合并到帧绘制完成后执行。
  ///
  /// 之前是「同步落盘 → notifyListeners」，开关/按钮点击要等磁盘 IO 完成才刷新，
  /// 表现为「卡卡的、功能不能第一时间变」。现在内存状态已就地更新，先通知刷新，
  /// 落盘延后并合并（连续操作只写一次盘），既不卡交互也不丢数据。
  void commit() {
    final s = _state;
    if (s == null) return;
    _saveDirtyVersion++;
    // 1) 内存已更新，先刷新界面，交互第一时间响应
    notifyListeners();
    // 2) 落盘延后到当前帧绘制完成后，并合并短时间内的多次写入
    _scheduleFlush();
  }

  /// 调度一次延后落盘；已排队 / 正在保存时不重复挂回调。
  void _scheduleFlush() {
    if (_saveScheduled) return;
    _saveScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_flushSave());
    });
  }

  /// 立即落盘。应用切后台 / 退出前调用，作为延后落盘的兜底，保证数据不丢。
  Future<void> flush() => _flushSave();

  /// 非业务配置（WebDAV 账号密码等）变更后的轻量保存：
  /// 只静默落盘，不触发全局 notifyListeners（避免输入时整树重建卡顿），
  /// 也不前进 syncUpdatedAt（配置不是业务数据，不应触发云端同步竞争）。
  void commitQuietly() {
    final st = _state;
    if (st == null || _readOnly) return;
    _saveNow(st);
  }

  /// 恢复 / 导入后的一次落盘不刷新同步版本时间：保留数据自身携带的版本，
  /// 避免把云端较旧的数据误标成"本机最新"而反向覆盖别的设备。
  bool _skipSyncTouchOnce = false;

  Future<void> _flushSave() {
    final existing = _flushFuture;
    if (existing != null) return existing;
    late final Future<void> task;
    task = _doFlushSave().whenComplete(() {
      if (identical(_flushFuture, task)) _flushFuture = null;
    });
    _flushFuture = task;
    return task;
  }

  Future<void> _doFlushSave() async {
    // 循环到没有新的脏版本为止。旧实现把「保存期间又有修改」写成再次调用
    // _flushSave()，但此刻 _flushFuture 仍指向当前任务，会直接复用同一个
    // Future，随后 _saveScheduled 被卡在 true，之后所有 commit() 都在
    // _saveScheduled 检查处提前返回 -> 后续修改永远不落盘。这里改为循环
    // 继续下一轮，保证最后一次修改一定写入磁盘。
    try {
      while (true) {
        final s = _state;
        final f = _file;
        // 只读保护：损坏 / 读盘失败的状态绝不回写，避免把坏数据固化成主文件
        if (s == null || _readOnly) return;
        final targetVersion = _saveDirtyVersion;
        _snapNet();
        // 数据版本时间：本机每次变更都前进，供多端"新胜旧"比较
        if (_skipSyncTouchOnce) {
          _skipSyncTouchOnce = false;
        } else {
          s.setSyncUpdatedAt(DateTime.now().toUtc().toIso8601String());
        }
        // 偶发 IO/isolate 抖动自动重试一次，避免用户白操作；仍失败才提示导出备份。
        for (var attempt = 0;; attempt++) {
          try {
            await f?.saveAsync(s);
            break;
          } catch (_) {
            if (attempt >= 1) rethrow;
            await Future<void>.delayed(const Duration(milliseconds: 250));
          }
        }
        _savedVersion = targetVersion;
        _clearSaveErrorIfResolved();
        // 写入成功后安排自动同步：防抖合并连续操作，避免频繁上传
        _deps.sync.scheduleAutoSync();
        // 保存期间又有新修改：继续下一轮；否则本次落盘完成。
        if (_saveDirtyVersion <= _savedVersion) return;
      }
    } catch (e, st) {
      _reportSaveFailure(e, st);
    } finally {
      _saveScheduled = false;
    }
  }

  String? get dataFilePath => _file?.path;

  /// 导出到应用目录；Web 端无文件系统时返回 null，由界面退化为剪贴板
  Future<String?> writeExport(String name, String text) =>
      writeExportFile(name, text);

  /// 导出二进制文件（Excel .xlsx）到应用目录；Web 端返回 null。
  Future<String?> writeExportBytes(String name, List<int> bytes) =>
      writeExportBytesFile(name, bytes);

  /// 覆盖当前状态（导入 / 云端恢复 / 示例重置共用）
  ///
  /// [keepSecurity] 为 true 时先取本机锁屏凭据、整包替换后写回。
  /// 备份包按设计清空了 pin/password/faceId（防止凭据随备份外泄），
  /// 恢复时不写回就等于把用户的应用锁静默关掉，所以云恢复 / 导入都要带上。
  void replaceState(IcostState next, {bool keepSecurity = false}) {
    // 恢复 / 导入 / 合并前先留一份当前快照：误操作后可回退，避免整包覆盖
    // 后只剩滚动 .bak。同日已有快照时底层会忽略，不产生重复。
    try {
      _file?.snapshot();
    } catch (_) {}
    final security = keepSecurity
        ? (store?.securitySnapshot() ?? const <String, dynamic>{})
        : const <String, dynamic>{};
    // 用户显式恢复 / 导入 / 重置：解除只读保护
    _readOnly = false;
    _state = next;
    _store = Store(next);
    if (security.isNotEmpty) _store!.applySecurity(security);
    // 恢复 / 导入数据自带版本时间，本次落盘不覆盖它
    _skipSyncTouchOnce = true;
    // 关键：恢复 / 导入的老数据来自旧版本，必须按最新规则重新规范化，
    // 否则历史账单仍是旧口径（缺字段 / 系统账单计入收支等）。
    // 这里只跑「规则口径」同步（幂等、无一次性标记），不跑主题 / 图标 /
    // 债务符号等本机升级专用的一次性迁移，避免把恢复数据的标记位提前置位。
    safeRun(() => _deps.migrations.syncRulesToCurrent(next));
    commit();
    // 整体替换（导入/恢复/重置）是低频关键操作，立即落盘避免初始化竞态
    unawaited(flush());
  }

  // ─── 备份 / 快照 / 导出（委托 BackupController） ───

  Future<String?> takeSnapshot() => _deps.backups.takeSnapshot();

  /// 选择性恢复预览：本地 .bak 中 [from, to]（yyyy-MM-dd）范围内、可按账户/账本
  /// 过滤的账单明细（总数 / 将新增 / 已存在 + 样本）。
  /// 返回 null 表示备份不存在或未通过校验。
  Future<BackupRangePreview?> previewLocalBackupRange(String from, String to,
          {Set<String>? accountIds, String? ledger}) =>
      _deps.backups.previewLocalBackupRange(from, to,
          accountIds: accountIds, ledger: ledger);

  /// 选择性恢复执行：把本地 .bak 中 [from, to] 范围（可限定账户 / 账本）的账单
  /// **并入**当前数据（只增不删，同 id 以当前为准，补齐被引用的账户/分类/标签）。
  /// 返回导入条数；null 表示备份不可用。
  Future<int?> mergeLocalBackupRange(String from, String to,
          {Set<String>? accountIds,
          String? ledger,
          bool includePreferences = false}) =>
      _deps.backups.mergeLocalBackupRange(from, to,
          accountIds: accountIds,
          ledger: ledger,
          includePreferences: includePreferences);

  /// P2 E2：本地 .bak 全量恢复前的差异预览。
  Future<BackupDiff?> previewLocalBackupDiff() =>
      _deps.backups.previewLocalBackupDiff();

  /// P2 E2：指定日期快照恢复前的差异预览。
  Future<BackupDiff?> previewSnapshotDiff(String id) =>
      _deps.backups.previewSnapshotDiff(id);

  int get snapshotCount => _deps.backups.snapshotCount;

  List<({String id, int count})> listSnapshots() =>
      _deps.backups.listSnapshots();

  int? restoreSnapshot(String id) => _deps.backups.restoreSnapshot(id);

  Future<int?> restoreSnapshotAsync(String id) =>
      _deps.backups.restoreSnapshotAsync(id);

  ({int count, int size})? get backupInfo => _deps.backups.backupInfo;

  bool restoreBackup() => _deps.backups.restoreBackup();

  Future<bool> restoreBackupAsync() => _deps.backups.restoreBackupAsync();

  String exportJsonText() => _deps.backups.exportJsonText();

  Future<String> exportJsonTextAsync({String? password}) =>
      _deps.backups.exportJsonTextAsync(password: password);

  // ─── 更新检查设置（保留在 AppController，读写 settings） ───

  /// 启动时是否自动检查更新（默认跟随云端通道开关）。
  bool get autoCheckUpdateEnabled {
    final v = store?.state.settings.raw['autoCheckUpdate'];
    if (v is bool) return v;
    return kCloudBaseEnabled;
  }

  void setAutoCheckUpdate(bool enabled) {
    store?.state.settings.raw['autoCheckUpdate'] = enabled;
    commit();
  }

  /// 用户点过「稍后」的版本号：同版本不再弹（强制更新除外），换版本后重新提示
  int get skippedUpdateCode =>
      (store?.state.settings.raw['skipUpdateCode'] as num?)?.toInt() ?? 0;

  void skipUpdateVersion(int code) {
    if (code <= 0) return;
    store?.state.settings.raw['skipUpdateCode'] = code;
    commit();
  }

  // ─── 自动同步 / WebDAV（委托 SyncController） ───

  bool get cloudLoggedIn => _deps.sync.cloudLoggedIn;

  bool get autoSyncEnabled => _deps.sync.autoSyncEnabled;

  bool get webdavAutoSyncEnabled => _deps.sync.webdavAutoSyncEnabled;

  /// 上一次同步是否因冲突而放弃覆盖（供界面提示）。
  bool get lastSyncConflict => _deps.sync.lastSyncConflict;

  /// P2 F4：待处理同步冲突摘要（null = 无冲突）。
  Map<String, dynamic>? get pendingSyncConflict =>
      _deps.sync.pendingSyncConflict;

  bool get hasPendingSyncConflict => _deps.sync.hasPendingSyncConflict;

  /// P2 F4：用户选择处理冲突：local 保留本机 / remote 采用云端 / merge 合并。
  Future<String> resolveSyncConflict(String choice) =>
      _deps.sync.resolveSyncConflict(choice);

  /// P2 F5：同步进度展示（阶段文案 / 0~1 进度 / 退避重试状态）。
  bool get syncInProgress => _deps.sync.syncInProgress;

  double get syncProgress => _deps.sync.syncProgress;

  String get syncStage => _deps.sync.syncStage;

  bool get retryScheduled => _deps.sync.retryScheduled;

  DateTime? get nextSyncRetryAt => _deps.sync.nextRetryAt;

  int get syncRetryAttempt => _deps.sync.retryAttemptCount;

  bool enableWebdavAutoSyncOnFirstUpload() =>
      _deps.sync.enableWebdavAutoSyncOnFirstUpload();

  String get autoSyncTime => _deps.sync.autoSyncTime;

  void rescheduleAutoSync() => _deps.sync.rescheduleAutoSync();

  Future<void> webdavAutoSyncNow({bool force = false, List<String>? log}) =>
      _deps.sync.webdavAutoSyncNow(force: force, log: log);

  Future<void> autoSyncNow({bool force = false, List<String>? log}) =>
      _deps.sync.autoSyncNow(force: force, log: log);

  Future<String?> manualSyncNow() => _deps.sync.manualSyncNow();

  void markSyncedNow({bool webdav = false, required String info}) =>
      _deps.sync.markSyncedNow(webdav: webdav, info: info);

  Future<bool> applyRemoteIfNewer(String? remoteText,
          {required String channel}) =>
      _deps.sync.applyRemoteIfNewer(remoteText, channel: channel);

  Future<CloudResult> syncAllBeforeLogout() => _deps.sync.syncAllBeforeLogout();

  /// 首屏看门狗兜底：加载路径被旧数据迁移 / 存储插件卡住时，超时后由 UI
  /// 强制调用，立即装配一个只读的空状态，让界面离开「有数 + 转圈」页。
  /// 只读保护确保这份空状态绝不写盘，不会覆盖可能仍可恢复的原数据；
  /// 若原本的 load() 之后又成功返回，会被正常状态替换。
  void forceBootReady() {
    if (_store != null) return;
    _readOnly = true;
    final phase = _bootState.currentRunning ?? BootPhase.dataLoad;
    _bootFail(phase, StartupRecovery.timeoutNote);
    loadNote = StartupRecovery.timeoutNote;
    // 兜底路径自身绝不能抛：Timer / 逃生按钮只会调用一次，抛出去就等于
    // store 永久为 null，界面永远停在「有数 + 转圈」。先用空 Map 装配，
    // 失败再退到一份最小可用结构，保证 _store 一定就绪。
    try {
      _state = StartupRecovery.emptyFallbackState();
      _store = Store(_state!);
    } catch (e) {
      try {
        _state = IcostState(<String, dynamic>{
          'version': 1,
          'ledger': '默认账本',
          'records': <dynamic>[],
          'accounts': <dynamic>[],
          'categories': <dynamic>[],
          'settings': <String, dynamic>{},
        });
        _store = Store(_state!);
        loadNote = '启动异常，已以空账本启动：$e';
      } catch (_) {}
    }
    // 自古兜底必须自己通知一次：早期实现只设字段、依赖调用方 notifyListeners，
    // 任一调用方遗漏（或通知时序在 mount 之前）界面就会停在转圈页。
    // 顶层 _onControllerChanged 有签名去重，重复通知无害。
    notifyListeners();
  }

  bool _disposed = false;

  /// dispose 后仍可能有在途同步（最长 45s）完成并回调，
  /// 统一在此拦截，避免向已释放的 ChangeNotifier 通知导致异常。
  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _deps.dispose();
    _autoArrivalTimer?.cancel();
    super.dispose();
  }

  Future<void> resetToSample() async {
    final text = await rootBundle.loadString('assets/sample_state.json');
    _readOnly = false;
    _state = IcostState.fromJson(jsonDecode(text) as Map<String, dynamic>);
    _store = Store(_state!);
    commit();
  }

  /// 构造一份干净的初始状态：无账单 / 账户 / 标签 / 预算 / 存钱计划 / 模板 / 周期，
  /// 只保留默认分类与一套默认设置（分类是记账功能骨架，不能为空）。
  /// 首次启动与「清空数据」共用，保证新装 App 不带任何演示数据。
  Future<IcostState> buildFreshState() async {
    final cats = await _defaultCategories();
    return IcostState.fromJson(<String, dynamic>{
      'version': 1,
      'ledger': '默认账本',
      'ledgers': [
        {'id': 'default', 'name': '默认账本', 'icon': 'svg:book'}
      ],
      'records': <dynamic>[],
      'accounts': <dynamic>[],
      // 权益包：保险 / 信用卡赠送的券。首次安装给两个示例，方便体验回本追踪。
      'benefits': <dynamic>[
        <String, dynamic>{
          'id': 'bmpl_charge',
          'name': '充电券（满31减30）',
          'source': '某安保险 · 车主险附赠',
          'icon': 'lbadge:⚡:#F0DBFA',
          'purpose': 'charge',
          'cardId': null,
          'cost': 128,
          'total': 12,
          'charge': 31,
          'cut': 30,
          'perMonth': 3,
        },
        <String, dynamic>{
          'id': 'bmpl_fuel',
          'name': '加油券（满1000减200）',
          'source': '某行信用卡 · 车主权益',
          'icon': 'lbadge:⛽:#FFEAD0',
          'purpose': 'fuel',
          'cardId': null,
          'cost': 600,
          'total': 8,
          'charge': 1000,
          'cut': 200,
          'perMonth': 1,
        },
      ],
      'categories': cats,
      'templates': <dynamic>[],
      'combos': <dynamic>[],
      'periodic': <dynamic>[],
      'periodicBills': <dynamic>[],
      'budget': {'enabled': true, 'monthly': 0},
      'hideAmounts': false,
      'theme': 'light',
      'settings': <String, dynamic>{
        'precisionMinute': true,
        'weekStart': 1,
        'password': false,
        'faceId': false,
        'pin': '',
        'autoBackup': true,
        'remind': false,
        'reminder': <String, dynamic>{},
        'budgetEnabled': true,
        'ledgerEnabled': true,
        'appMode': 'full',
        'savingEnabled': true,
        'assetsEnabled': true,
        'statsEnabled': true,
        'language': 'zh-Hans',
        'defaultStatPeriod': 'month',
        'chartColors': true,
        'pctDecimals': false,
        'baseCurrency': 'CNY',
        'rates': <String, dynamic>{},
        'autoRateEnabled': true,
        'autoRates': null,
        'categoryBudgetEnabled': false,
        'accentColor': '#3F4F7A',
        'refundEnabled': true,
        'showHiddenInEditor': false,
        'priorityExpenseAccount': '',
        'priorityIncomeAccount': '',
        'cloudbase': <String, dynamic>{
          'env': 'screeching-frog-d5fl0rxy356a5c9f',
          'region': 'cn',
          // 不内置任何默认账号/密码：登录信息一律由用户输入
          'username': '',
          'password': '',
          'loggedIn': false,
        },
      },
      'savingPlans': <dynamic>[],
      'lastBackup': null,
      'profile': {'name': '有数用户', 'signature': ''},
      'categoryBudget': <String, dynamic>{},
      'tags': <dynamic>[],
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// 清空本机全部数据（对齐 Web Store.reset）：账单 / 账户 / 标签 / 预算 / 存钱计划 /
  /// 模板 / 周期 / 快照全部删除，只保留默认分类与干净的默认设置。
  Future<void> resetAll() async {
    // 先清掉磁盘上的主文件、备份与每日快照，再写一份干净状态，避免重启又读回旧数据
    await _file?.wipeAsync();
    // 用户显式清空即解除只读保护，否则 _doFlushSave 会直接 return，
    // 新状态与后续记账永远不落盘。
    _readOnly = false;
    _state = await buildFreshState();
    _store = Store(_state!);
    commit();
    // 清空是关键操作：立即落盘，避免刚清空就杀进程导致空状态未写入。
    await flush();
    try {
      await Notifier.cancelDaily();
    } catch (_) {
      // 提醒取消失败不影响数据清空
    }
    // commit() 已在替换状态时通知过；此处状态未再变化，不再重复通知整树。
  }

  /// 兼容旧调用：忘记密码时清空全部数据
  Future<void> clearAllData() => resetAll();

  /// 默认分类取自内置示例数据（分类属于功能骨架，不随用户数据清空）
  Future<List<dynamic>> _defaultCategories() async {
    try {
      final text = await rootBundle.loadString('assets/sample_state.json');
      final data = jsonDecode(text) as Map<String, dynamic>;
      final cats = data['categories'];
      if (cats is List) return List<dynamic>.from(cats);
    } catch (_) {
      // 读不到示例数据时退回空分类，至少不阻塞清空
    }
    return <dynamic>[];
  }
}
