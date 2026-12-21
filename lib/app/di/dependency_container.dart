/// 轻量依赖注入容器（P1-07）。
///
/// 负责一次性创建并持有 Repository 与各领域 Controller，明确依赖方向：
///   Controller → Repository → Store / StatePersistence
/// 并通过 [ControllerHost] 的受控出口访问应用状态，避免全局单例与循环依赖。
/// 生命周期与 AppController 一致：创建一次，随 AppController.dispose 释放。
library;

import 'package:youshu_app/features/accounts/presentation/controllers/account_controller.dart';
import 'package:youshu_app/features/analytics/presentation/controllers/analytics_controller.dart';
import 'package:youshu_app/features/assets/presentation/controllers/asset_controller.dart';
import 'package:youshu_app/features/backup_sync/presentation/controllers/backup_controller.dart';
import 'package:youshu_app/features/benefits/presentation/controllers/benefit_controller.dart';
import 'package:youshu_app/features/budgets/presentation/controllers/budget_controller.dart';
import 'package:youshu_app/core/di/controller_host.dart';
import 'package:youshu_app/features/ledgers/presentation/controllers/ledger_controller.dart';
import 'package:youshu_app/data/migrations/migration_controller.dart';
import 'package:youshu_app/features/settings/presentation/controllers/settings_controller.dart';
import 'package:youshu_app/core/sync/sync_engine.dart';
import 'package:youshu_app/features/records/presentation/controllers/transaction_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/data/repositories/repositories.dart';
import 'package:youshu_app/data/datasources/store.dart';

class AppDependencies {
  AppDependencies._();

  late final AppRepositories repositories;
  late final ControllerHost host;

  late final AccountController accounts;
  late final TransactionController transactions;
  late final BudgetController budgets;
  late final LedgerController ledgers;
  late final AnalyticsController analytics;
  late final AssetController assets;
  late final SettingsController settings;
  late final BenefitController benefits;
  late final BackupController backups;
  late final MigrationController migrations;
  late final SyncController sync;

  bool _disposed = false;
  bool get disposed => _disposed;

  factory AppDependencies.create({
    required Store Function() storeProvider,
    required StatePersistence? Function() persistenceProvider,
    required IcostState? Function() stateOf,
    required Store? Function() storeOf,
    required void Function() commit,
    required void Function() notify,
    required bool Function() readOnlyOf,
    required void Function(IcostState next, {bool keepSecurity}) replaceStateOf,
    required void Function(IcostState state) saveNow,
  }) {
    final deps = AppDependencies._();
    deps.repositories = AppRepositories(
      storeProvider: storeProvider,
      persistenceProvider: persistenceProvider,
    );
    deps.host = ControllerHost(
      stateOf: stateOf,
      storeOf: storeOf,
      repositoriesOf: () => deps.repositories,
      commit: commit,
      notify: notify,
      readOnlyOf: readOnlyOf,
      replaceStateOf: replaceStateOf,
      saveNow: saveNow,
      persistenceOf: persistenceProvider,
      exportJsonAsync: () => deps.backups.exportJsonTextAsync(),
    );
    deps.accounts = AccountController(deps.host);
    deps.transactions = TransactionController(deps.host);
    deps.budgets = BudgetController(deps.host);
    deps.ledgers = LedgerController(deps.host);
    deps.analytics = AnalyticsController(deps.host);
    deps.assets = AssetController(deps.host);
    deps.settings = SettingsController(deps.host);
    deps.benefits = BenefitController(deps.host);
    deps.backups = BackupController(deps.host);
    deps.migrations = MigrationController(
      storeOf: storeOf,
      readOnlyOf: readOnlyOf,
      saveNow: saveNow,
    );
    deps.sync = SyncController(deps.host);
    return deps;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    sync.dispose();
  }
}
