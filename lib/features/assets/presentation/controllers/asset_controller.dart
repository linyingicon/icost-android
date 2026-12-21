import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/repositories/asset_repository.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/core/di/controller_host.dart';

/// 资产 / 净资产控制器（P1-01）：只读汇总 + 权益剩余成本。
class AssetController {
  AssetController(this._host);

  final ControllerHost _host;

  AssetRepository get _repo => _host.repositories.assets;

  AccountTotals totals({String? ledger}) => _repo.totals(ledger: ledger);

  double liquidTotal() => _repo.liquidTotal();

  double totalOf(Account account) => _repo.totalOf(account);

  num benefitRemainingCostInTotals({String? ledger}) =>
      _repo.benefitRemainingCostInTotals(ledger: ledger);

  List<HealthIssue> healthCheck() => _repo.healthCheck();
}
