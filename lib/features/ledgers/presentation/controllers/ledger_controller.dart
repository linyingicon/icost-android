import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/repositories/repositories.dart';
import 'package:youshu_app/core/di/controller_host.dart';

/// 账本业务控制器（P1-01）。
class LedgerController {
  LedgerController(this._host);

  final ControllerHost _host;

  LedgerRepository get _repo => _host.repositories.ledgers;

  List<Ledger> list() => _repo.list();

  String get current => _repo.current;

  int countOf(String name) => _repo.countOf(name);

  bool isClosed(String name) => _repo.isClosed(name);

  Ledger? create(String name) {
    final ledger = _repo.create(name);
    if (ledger != null) _host.commit();
    return ledger;
  }

  void rename(String id, String name) {
    _repo.rename(id, name);
    _host.commit();
  }

  bool delete(String id) {
    final ok = _repo.delete(id);
    if (ok) _host.commit();
    return ok;
  }

  void select(String name) {
    _repo.select(name);
    _host.commit();
  }

  bool setClosed(String id, bool closed) {
    final ok = _repo.setClosed(id, closed);
    if (ok) _host.commit();
    return ok;
  }
}
