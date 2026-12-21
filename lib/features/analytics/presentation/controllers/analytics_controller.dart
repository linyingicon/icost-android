import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/core/di/controller_host.dart';

/// 统计分析控制器（P1-01）：只读聚合查询，不修改数据。
class AnalyticsController {
  AnalyticsController(this._host);

  final ControllerHost _host;

  Store _requireStore() {
    final s = _host.store;
    if (s == null) throw StateError('数据尚未就绪');
    return s;
  }

  Summary monthSummary(String month) =>
      _host.repositories.transactions.monthSummary(month);

  ReviewData review(String mode, String period) =>
      _requireStore().reviewData(mode, period);

  List<ReviewInsight> reviewInsights(String month) =>
      _requireStore().reviewInsights(month);

  HealthScore healthScore([DateTime? now]) => _requireStore().healthScore(now);

  List<TagStat> tagStats() => _requireStore().tagStats();

  List<CurrencyNetPosition> currencyNetWorth() =>
      _requireStore().currencyNetWorth();

  double monthlyNetFlow(int months, DateTime now) =>
      _requireStore().monthlyNetFlow(months, now);

  List<TrendPoint> netTrend(int count, DateTime now) =>
      _host.repositories.assets.netTrend(count, now);

  List<CategorySlice> categoryBreakdown(String month) =>
      _host.repositories.assets.categoryBreakdown(month);
}
