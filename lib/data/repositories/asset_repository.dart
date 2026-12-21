import 'package:youshu_app/core/errors/app_exception.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/repositories/repository.dart';

/// 资产 / 净资产 / 健康度等统计汇总的数据访问抽象（P1-02）。
class AssetRepository extends Repository {
  AssetRepository(super.storeProvider)
      : super(errorCode: AppErrorCode.database);

  /// 资产 / 负债 / 净资产汇总。
  AccountTotals totals({String? ledger}) =>
      guard('asset.totals', () => store.accountTotals(ledger: ledger));

  double liquidTotal() => guard('asset.liquidTotal', () => store.liquidTotal());

  double totalOf(Account account) =>
      guard('asset.totalOf', () => store.accTotalBase(account));

  /// 计入净资产的剩余权益成本。
  num benefitRemainingCostInTotals({String? ledger}) => guard(
        'asset.benefitRemainingCostInTotals',
        () => store.benefitRemainingCostInTotals(ledger: ledger),
      );

  List<CreditUsage> creditUtilizations() =>
      guard('asset.creditUtilizations', () => store.creditUtilizations());

  List<HealthIssue> healthCheck() =>
      guard('asset.healthCheck', () => store.healthCheck());

  List<CategorySlice> categoryBreakdown(String month) =>
      guard('asset.categoryBreakdown', () => store.categoryBreakdown(month));

  /// 近 N 个月净资产趋势（TrendPoint 版本；Store 上有两个同名扩展，显式指定）。
  List<TrendPoint> netTrend(int count, DateTime now) =>
      guard('asset.netTrend', () => StoreAnalytics(store).netTrend(count, now));
}
