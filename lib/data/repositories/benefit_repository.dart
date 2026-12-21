import 'package:youshu_app/core/errors/app_exception.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/repositories/repository.dart';

/// 权益（券包）的数据访问抽象（P1-02，业务专属领域）。
class BenefitRepository extends Repository {
  BenefitRepository(super.storeProvider)
      : super(errorCode: AppErrorCode.database);

  List<BenefitPkg> list({bool includeArchived = true}) => guard(
        'benefit.list',
        () => includeArchived
            ? List<BenefitPkg>.from(store.benefitPackages)
            : store.activeBenefitPackages,
      );

  List<BenefitPkg> archived() =>
      guard('benefit.archived', () => store.archivedBenefitPackages);

  BenefitPkg? byId(String? id) =>
      guard('benefit.byId', () => store.benefit(id));

  BenefitPkg create(Map<String, dynamic> input) =>
      guard('benefit.create', () => store.addBenefit(input));

  void update(String id, Map<String, dynamic> input) =>
      guard('benefit.update', () => store.updateBenefit(id, input));

  int delete(String id) =>
      guard('benefit.delete', () => store.deleteBenefit(id));

  void removeKeepRecords(String id) => guard(
      'benefit.removeKeepRecords', () => store.removeBenefitKeepRecords(id));

  void setArchived(String id, bool archived, {bool auto = false}) => guard(
      'benefit.setArchived',
      () => store.setBenefitArchived(id, archived, auto: auto));

  /// 登记购买账单（买券成本允许为 0，见 v1.6.0 改动）。
  Record recordPurchase({
    required String packageId,
    required String accountId,
    required String date,
  }) =>
      guard(
        'benefit.recordPurchase',
        () => store.recordBenefitPurchase(
          packageId: packageId,
          accountId: accountId,
          date: date,
        ),
      );

  Record recordSelfUse({
    String? packageId,
    required num charge,
    String? accountId,
    required String date,
    String? note,
    String? ledger,
    num couponThreshold = 0,
    num couponCut = 0,
  }) =>
      guard(
        'benefit.recordSelfUse',
        () => store.recordBenefitSelfUse(
          packageId: packageId,
          charge: charge,
          accountId: accountId,
          date: date,
          note: note,
          ledger: ledger,
          couponThreshold: couponThreshold,
          couponCut: couponCut,
        ),
      );

  List<Record> flows(String packageId) =>
      guard('benefit.flows', () => store.benefitFlows(packageId));

  bool hasPurchase(String packageId) =>
      guard('benefit.hasPurchase', () => store.hasBenefitPurchase(packageId));

  int usedCount(String packageId) =>
      guard('benefit.usedCount', () => store.benefitUsedCount(packageId));

  num net(String packageId) =>
      guard('benefit.net', () => store.benefitNet(packageId));

  num remainingCost(BenefitPkg p) =>
      guard('benefit.remainingCost', () => store.benefitRemainingCost(p));

  num totalRemainingCost(Iterable<BenefitPkg> packages) => guard(
      'benefit.totalRemainingCost',
      () => store.benefitRemainingCostOf(packages));
}
