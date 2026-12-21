import 'package:youshu_app/core/errors/app_exception.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/repositories/repository.dart';

/// 收支账单（流水）的数据访问抽象（P1-02）。
class TransactionRepository extends Repository {
  TransactionRepository(super.storeProvider)
      : super(errorCode: AppErrorCode.database);

  /// 当前账本的全部流水（走 Store 索引缓存）。
  List<Record> all() => guard('record.list', () => store.records);

  List<Record> forMonth(String month) =>
      guard('record.forMonth', () => store.recordsForMonth(month));

  Record add(Map<String, dynamic> input) =>
      guard('record.add', () => store.addRecord(input));

  Record? update(String id, Map<String, dynamic> input) =>
      guard('record.update', () => store.updateRecord(id, input));

  bool delete(String id) =>
      guard('record.delete', () => store.deleteRecord(id));

  /// 汇总一组流水的收支 / 不计收支口径。
  Summary summary(List<Record> records) =>
      guard('record.summary', () => store.summary(records));

  Summary summaryOf(Iterable<Record> records) =>
      guard('record.summaryOf', () => store.summaryOf(records));

  /// 某个月的收支汇总。
  Summary monthSummary(String month) => guard(
      'record.monthSummary', () => store.summary(store.recordsForMonth(month)));
}
