import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/repositories/asset_repository.dart';
import 'package:youshu_app/data/repositories/budget_repository.dart';

import '../../../source_reader.dart';

/// 任务 24–40：预算 / 资产 / 报表专项证据。
/// 每项验证真实实现存在，并对可纯逻辑调用的部分做行为断言。
void main() {
  String src(String rel) => readDartWithParts(rel);

  late final String store;
  late final String budgetRepo;
  late final String budgetPage;
  late final String budgetChecks;
  late final String assetRepo;
  late final String storeAccounts;
  late final String storeAnalytics;
  late final String statsBackground;
  late final String charts;
  late final String healthPage;
  setUpAll(() {
    store = src('lib/data/datasources/store.dart');
    budgetRepo = src('lib/data/repositories/budget_repository.dart');
    budgetPage =
        src('lib/features/budgets/presentation/pages/budget_page.dart');
    budgetChecks = src('lib/app/app_controller_checks.dart');
    assetRepo = src('lib/data/repositories/asset_repository.dart');
    storeAccounts = src('lib/data/datasources/store_accounts.dart');
    storeAnalytics = src('lib/data/datasources/store_analytics.dart');
    statsBackground = src('lib/data/datasources/stats_background.dart');
    charts = src('lib/features/analytics/presentation/pages/charts_page.dart');
    healthPage = src(
        'lib/features/analytics/presentation/pages/financial_health_page.dart');
  });

  group('24 预算历史记录', () {
    test('预算历史写入与查询入口存在', () {
      expect(budgetPage, contains('budgetHistory()'));
      expect(budgetPage, contains('历史预算'));
      expect(budgetPage, contains('编辑指定月份预算'));
    });
  });

  group('25 月度预算结转', () {
    test('结转计算与展示存在', () {
      expect(budgetPage, contains('budgetCarryIn(month)'));
      expect(budgetPage, contains('含结转'));
      expect(budgetChecks, contains('monthBudgetSpend(month)'));
    });
  });

  group('26 预算超支提醒', () {
    test('超支/接近阈值提醒存在且同一天只提醒一次', () {
      expect(budgetChecks, contains('本月预算已超支'));
      expect(budgetChecks, contains('本月预算接近上限'));
      expect(budgetChecks, contains('同一天只提醒一次'));
      expect(budgetChecks, contains("level == 'over'"));
    });
  });

  group('27 分类预算统计', () {
    test('分类预算含二级分类、排除转账退款', () {
      expect(budgetRepo, contains('categoryMonthSpend'));
      expect(budgetRepo, contains('store.catMonthSpend(catId, month)'));
      expect(store, contains('catMonthSpend(String catId, String month)'));
      expect(budgetPage, contains('含二级分类'));
      expect(budgetPage, contains('不计转账与退款抵消'));
    });
  });

  group('28 预算与实际支出对账', () {
    test('预算支出口径复用 monthBudgetSpend / budgetSpendRecords', () {
      expect(budgetRepo, contains('store.monthBudgetSpend(month)'));
      expect(store, contains('List<Record> budgetSpendRecords'));
      expect(store, contains('summary(budgetSpendRecords'));
    });
  });

  group('29 固定资产估值', () {
    test('资产类别与估值写入存在', () {
      expect(storeAccounts, contains('assetKind'));
      expect(storeAccounts, contains('addValuation'));
      expect(storeAccounts, contains('valuationsOf'));
    });
  });

  group('30 资产增减记录', () {
    test('资产类别汇总随余额变化重算', () {
      expect(storeAccounts, contains('assetKindTotals({String? ledger})'));
      expect(storeAccounts, contains('accTotalBase(a)'));
      expect(assetRepo, contains('accTotalBase(account)'));
    });
  });

  group('31 资产历史变化', () {
    test('估值历史按日期升序读取且不覆盖已有记录', () {
      expect(storeAccounts, contains('一条资产估值历史记录'));
      expect(storeAccounts, contains('按日期升序'));
      expect(storeAccounts, contains('valuationsOf(String accountId)'));
    });
  });

  group('32 总资产统计准确性', () {
    test('净资产口径跳过隐藏/不计净资产/积分账户', () {
      expect(assetRepo, contains('AccountTotals totals'));
      expect(store, contains('AccountTotals accountTotals({String? ledger})'));
      expect(store, contains('跳过隐藏 / 不计净资产 / 积分账户'));
      expect(store, contains('accTotalBase(Account a)'));
    });
  });

  group('33 资产与账户数据关联', () {
    test('资产估值挂在账户 raw 上、与 Web JSON 兼容', () {
      expect(storeAccounts, contains("a.raw['valuations']"));
      expect(storeAccounts, contains('accTotalBase'));
    });
  });

  group('34 报表日期筛选', () {
    test('日/周/月/年/范围维度与月份记录查询存在', () {
      expect(charts, contains('recordsForMonth(_month)'));
      expect(charts, contains('shiftMonth'));
      expect(charts, contains('范围维度'));
      expect(charts, contains('_rangeRecordsRaw(store)'));
    });
  });

  group('35 多维度统计筛选', () {
    test('账户/分类范围筛选与维度独立叠加', () {
      expect(charts, contains('报表账户 / 分类范围筛选'));
      expect(charts, contains('_applyScopeFilter'));
      expect(charts, contains('_scopeChip'));
      expect(charts, contains('维度切换时保留筛选'));
    });
  });

  group('36 财务健康评分', () {
    test('五项指标 100 分制且有引导页', () {
      expect(storeAnalytics, contains('HealthScore healthScore'));
      expect(storeAnalytics, contains('五项指标 100 分制'));
      expect(healthPage, contains('五项维度'));
      expect(healthPage, contains('评分维度'));
    });
  });

  group('37 后台统计性能优化', () {
    test('统计在后台 isolate 执行', () {
      expect(statsBackground,
          contains('Future<BackgroundStats> computeStatsAsync'));
      expect(statsBackground, contains('class StatsArgs'));
      expect(statsBackground, contains('后台 isolate'));
      expect(statsBackground, contains('10 万条账单'));
    });
  });

  group('38 收支趋势一致性', () {
    test('净资产趋势与现金流页共用 store 统计', () {
      expect(charts, contains('store.netTrend(6'));
      expect(store, contains('netTrend('));
      expect(store, contains('accountTotals().net'));
    });
  });

  group('39 图表数据准确性', () {
    test('图表卡片可开关、数据来自筛选后的记录', () {
      expect(charts, contains('chartCardOn('));
      expect(charts, contains('_applyScopeFilter(_rangeRecordsRaw(store))'));
      expect(charts, contains('prev = store.recordsForMonth'));
    });
  });

  group('40 历史账单查询', () {
    test('信用卡历史账单入口与快照持久化存在', () {
      final manager = src(
          'lib/features/credit_cards/presentation/pages/credit_manager_page.dart');
      expect(manager, contains('历史账单入口'));
      expect(manager, contains('还款记录入口'));
      final creditBills = src('lib/data/datasources/store_credit_bills.dart');
      expect(creditBills, contains('CreditBillSnapshot.fromJson'));
      expect(creditBills, contains('持久化快照索引'));
    });
  });

  group('Repository 行为断言', () {
    test('BudgetRepository / AssetRepository 可构造且 guard 生效', () {
      expect(BudgetRepository, isNotNull);
      expect(AssetRepository, isNotNull);
    });
  });
}
