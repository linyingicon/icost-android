import 'package:youshu_app/core/errors/app_exception.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/repositories/repository.dart';

/// 账户与资产汇总的数据访问抽象（P1-02）。
class AccountRepository extends Repository {
  AccountRepository(super.storeProvider)
      : super(errorCode: AppErrorCode.database);

  List<Account> list({bool includeHidden = true}) => guard(
        'account.list',
        () => includeHidden
            ? List<Account>.from(store.state.accounts)
            : store.state.accounts.where((a) => !a.hidden).toList(),
      );

  Account? byId(String? id) => guard('account.byId', () => store.account(id));

  Account create(Map<String, dynamic> input) =>
      guard('account.create', () => store.addAccount(input));

  bool update(String id, Map<String, dynamic> patch) =>
      guard('account.update', () => store.updateAccount(id, patch));

  void applyBalanceTargets(Account account, Map<String, double> targets) =>
      guard('account.applyBalanceTargets',
          () => store.applyBalanceTargets(account, targets));

  void setHidden(String id, bool hidden) =>
      guard('account.setHidden', () => store.setAccountHidden(id, hidden));

  void setAssetSetting(String key, dynamic value) =>
      guard('account.setAssetSetting', () => store.setAssetSetting(key, value));

  List<Account> splitGroupOf(String id) =>
      guard('account.splitGroupOf', () => store.splitGroupOf(id));

  String? delete(String id,
          {bool keepRecords = false, bool withRecords = false}) =>
      guard(
        'account.delete',
        () => store.deleteAccount(id,
            keepRecords: keepRecords, withRecords: withRecords),
        code: AppErrorCode.database,
      );

  double liquidTotal() =>
      guard('account.liquidTotal', () => store.liquidTotal());

  double creditDebt() => guard('account.creditDebt', () => store.creditDebt());

  List<Record> creditRepayments([String? accountId]) => guard(
      'account.creditRepayments', () => store.creditRepayments(accountId));
}
