import 'package:youshu_app/data/repositories/repositories.dart';
import 'package:youshu_app/core/di/controller_host.dart';

/// 预算业务控制器（P1-01）。
class BudgetController {
  BudgetController(this._host);

  final ControllerHost _host;

  BudgetRepository get _repo => _host.repositories.budgets;

  double monthSpend(String month) => _repo.monthSpend(month);

  double categoryMonthSpend(String catId, String month) =>
      _repo.categoryMonthSpend(catId, month);

  void setMonthlyTotal(num value) {
    _repo.setMonthlyTotal(value);
    _host.commit();
  }

  void setCategoryBudget(String catId, num value) {
    _repo.setCategoryBudget(catId, value);
    _host.commit();
  }
}
