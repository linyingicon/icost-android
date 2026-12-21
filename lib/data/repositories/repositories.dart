import 'package:youshu_app/data/repositories/account_repository.dart';
import 'package:youshu_app/data/repositories/asset_repository.dart';
import 'package:youshu_app/data/repositories/backup_repository.dart';
import 'package:youshu_app/data/repositories/benefit_repository.dart';
import 'package:youshu_app/data/repositories/budget_repository.dart';
import 'package:youshu_app/data/repositories/category_repository.dart';
import 'package:youshu_app/data/repositories/ledger_repository.dart';
import 'package:youshu_app/data/repositories/repository.dart';
import 'package:youshu_app/data/repositories/settings_repository.dart';
import 'package:youshu_app/data/repositories/transaction_repository.dart';

export 'package:youshu_app/data/repositories/repository.dart'
    show Repository, RepositoryTransaction, StoreProvider;
export 'package:youshu_app/data/repositories/account_repository.dart';
export 'package:youshu_app/data/repositories/asset_repository.dart';
export 'package:youshu_app/data/repositories/backup_repository.dart';
export 'package:youshu_app/data/repositories/benefit_repository.dart';
export 'package:youshu_app/data/repositories/budget_repository.dart';
export 'package:youshu_app/data/repositories/category_repository.dart';
export 'package:youshu_app/data/repositories/ledger_repository.dart';
export 'package:youshu_app/data/repositories/settings_repository.dart';
export 'package:youshu_app/data/repositories/transaction_repository.dart';

/// 应用全部 Repository 的聚合入口（P1-02 / P1-07）。
///
/// 构造一次、随 AppController 生命周期存在；通过函数闭包始终取到最新的
/// Store / 持久化实例，状态整体替换（导入 / 恢复 / 重置）后无需重建仓库。
class AppRepositories {
  AppRepositories({
    required StoreProvider storeProvider,
    PersistenceProvider? persistenceProvider,
  })  : accounts = AccountRepository(storeProvider),
        transactions = TransactionRepository(storeProvider),
        budgets = BudgetRepository(storeProvider),
        ledgers = LedgerRepository(storeProvider),
        assets = AssetRepository(storeProvider),
        categories = CategoryRepository(storeProvider),
        settings = SettingsRepository(storeProvider),
        benefits = BenefitRepository(storeProvider),
        backups = BackupRepository(persistenceProvider ?? () => null),
        transactionsScope = RepositoryTransactions(storeProvider);

  final AccountRepository accounts;
  final TransactionRepository transactions;
  final BudgetRepository budgets;
  final LedgerRepository ledgers;
  final AssetRepository assets;
  final CategoryRepository categories;
  final SettingsRepository settings;
  final BenefitRepository benefits;
  final BackupRepository backups;

  /// 跨仓库事务管理。
  final RepositoryTransactions transactionsScope;

  /// 在事务中执行多步写操作；失败时按 [sections] 回滚。
  T runInTransaction<T>(
          String name, Iterable<String> sections, T Function() body) =>
      transactionsScope.run(name, sections, body);
}
