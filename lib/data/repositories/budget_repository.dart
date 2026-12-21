import 'package:youshu_app/core/errors/app_exception.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/repositories/repository.dart';

/// 预算的数据访问抽象（P1-02）。
class BudgetRepository extends Repository {
  BudgetRepository(super.storeProvider)
      : super(errorCode: AppErrorCode.database);

  /// 指定月份的总预算支出。
  double monthSpend(String month) =>
      guard('budget.monthSpend', () => store.monthBudgetSpend(month));

  /// 指定分类在某月的支出。
  double categoryMonthSpend(String catId, String month) => guard(
      'budget.categoryMonthSpend', () => store.catMonthSpend(catId, month));

  /// 设置每月预算总额（元）。
  void setMonthlyTotal(num value) =>
      guard('budget.setMonthlyTotal', () => store.setBudgetMonthly(value));

  /// 设置分类预算（元）。
  void setCategoryBudget(String catId, num value) => guard(
      'budget.setCategoryBudget', () => store.setCategoryBudget(catId, value));
}
