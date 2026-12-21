import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/repositories/repositories.dart';
import 'package:youshu_app/core/di/controller_host.dart';

/// 账户业务控制器（P1-01）。
///
/// 职责：账户增删改查用例 + 变更后统一提交（落盘 / 通知）。
/// 数据读写一律通过 [AccountRepository]，不直接操作存储。
class AccountController {
  AccountController(this._host);

  final ControllerHost _host;

  AccountRepository get _repo => _host.repositories.accounts;

  List<Account> list({bool includeHidden = true}) =>
      _repo.list(includeHidden: includeHidden);

  Account? byId(String? id) => _repo.byId(id);

  Account create(Map<String, dynamic> input) {
    final account = _repo.create(input);
    _host.commit();
    return account;
  }

  bool update(String id, Map<String, dynamic> patch) {
    final ok = _repo.update(id, patch);
    if (ok) _host.commit();
    return ok;
  }

  void applyBalanceTargets(Account account, Map<String, double> targets) {
    _repo.applyBalanceTargets(account, targets);
    _host.commit();
  }

  void setHidden(String id, bool hidden) {
    _repo.setHidden(id, hidden);
    _host.commit();
  }

  void setAssetSetting(String key, dynamic value) {
    _repo.setAssetSetting(key, value);
    _host.commit();
  }

  /// 删除账户：成功返回 null；失败返回中文原因（不提交、不改状态）。
  String? delete(String id,
      {bool keepRecords = false, bool withRecords = false}) {
    final error =
        _repo.delete(id, keepRecords: keepRecords, withRecords: withRecords);
    if (error == null) _host.commit();
    return error;
  }

  double liquidTotal() => _repo.liquidTotal();

  double creditDebt() => _repo.creditDebt();

  /// 在事务中执行涉及账户与账单的多步操作（失败时回滚）。
  T transaction<T>(String name, T Function() body) =>
      _host.repositories.runInTransaction(
          name, const ['accounts', 'records', 'categories'], body);
}
