import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/repositories/repositories.dart';
import 'package:youshu_app/core/di/controller_host.dart';

/// 权益（券包）业务控制器（P1-01）。
class BenefitController {
  BenefitController(this._host);

  final ControllerHost _host;

  BenefitRepository get _repo => _host.repositories.benefits;

  List<BenefitPkg> list({bool includeArchived = true}) =>
      _repo.list(includeArchived: includeArchived);

  BenefitPkg? byId(String? id) => _repo.byId(id);

  BenefitPkg create(Map<String, dynamic> input) {
    final p = _repo.create(input);
    _host.commit();
    return p;
  }

  void update(String id, Map<String, dynamic> input) {
    _repo.update(id, input);
    _host.commit();
  }

  int delete(String id) {
    final n = _repo.delete(id);
    _host.commit();
    return n;
  }

  void removeKeepRecords(String id) {
    _repo.removeKeepRecords(id);
    _host.commit();
  }

  void setArchived(String id, bool archived, {bool auto = false}) {
    _repo.setArchived(id, archived, auto: auto);
    _host.commit();
  }

  Record recordPurchase({
    required String packageId,
    required String accountId,
    required String date,
  }) {
    final record = _repo.recordPurchase(
        packageId: packageId, accountId: accountId, date: date);
    _host.commit();
    return record;
  }

  Record recordSelfUse({
    String? packageId,
    required num charge,
    String? accountId,
    required String date,
    String? note,
    String? ledger,
    num couponThreshold = 0,
    num couponCut = 0,
  }) {
    final record = _repo.recordSelfUse(
      packageId: packageId,
      charge: charge,
      accountId: accountId,
      date: date,
      note: note,
      ledger: ledger,
      couponThreshold: couponThreshold,
      couponCut: couponCut,
    );
    _host.commit();
    return record;
  }

  List<Record> flows(String packageId) => _repo.flows(packageId);

  num net(String packageId) => _repo.net(packageId);

  num remainingCost(BenefitPkg p) => _repo.remainingCost(p);
}
