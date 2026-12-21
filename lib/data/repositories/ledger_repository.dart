import 'package:youshu_app/core/errors/app_exception.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/repositories/repository.dart';

/// 账本的数据访问抽象（P1-02）。
class LedgerRepository extends Repository {
  LedgerRepository(super.storeProvider)
      : super(errorCode: AppErrorCode.database);

  List<Ledger> list() =>
      guard('ledger.list', () => List<Ledger>.from(store.state.ledgers));

  String get current => guard('ledger.current', () => store.state.ledger);

  int countOf(String name) =>
      guard('ledger.countOf', () => store.ledgerCount(name));

  Ledger? create(String name) =>
      guard('ledger.create', () => store.addLedger(name));

  void rename(String id, String name) =>
      guard('ledger.rename', () => store.renameLedger(id, name));

  bool delete(String id) =>
      guard('ledger.delete', () => store.deleteLedger(id));

  void select(String name) =>
      guard('ledger.select', () => store.setLedger(name));

  bool setClosed(String id, bool closed) =>
      guard('ledger.setClosed', () => store.setLedgerClosed(id, closed));

  bool isClosed(String name) =>
      guard('ledger.isClosed', () => store.ledgerIsClosed(name));
}
