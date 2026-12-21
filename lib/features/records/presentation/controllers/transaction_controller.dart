import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/repositories/repositories.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/core/di/controller_host.dart';

/// 记账 / 流水业务控制器（P1-01）。
class TransactionController {
  TransactionController(this._host);

  final ControllerHost _host;

  TransactionRepository get _repo => _host.repositories.transactions;

  List<Record> get all => _repo.all();

  List<Record> forMonth(String month) => _repo.forMonth(month);

  Record add(Map<String, dynamic> input) {
    final record = _repo.add(input);
    _host.commit();
    return record;
  }

  Record? update(String id, Map<String, dynamic> input) {
    final record = _repo.update(id, input);
    if (record != null) _host.commit();
    return record;
  }

  bool delete(String id) {
    final ok = _repo.delete(id);
    if (ok) _host.commit();
    return ok;
  }

  Summary summary(List<Record> records) => _repo.summary(records);

  Summary monthSummary(String month) => _repo.summary(_repo.forMonth(month));

  /// 在事务中执行涉及账单与账户余额的多步操作（失败时回滚）。
  T transaction<T>(String name, T Function() body) => _host.repositories
      .runInTransaction(name, const ['records', 'accounts'], body);
}
