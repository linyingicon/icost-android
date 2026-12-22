/// 债务管理中心领域服务：把 store.debtAccounts 原始 Map 解释为可展示的视图，
/// 并生成 / 续算还款计划、汇总负债（与账户负债去重，绝不重复计入）。
library;
import 'package:youshu_app/core/utils/date_keys.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/domain/debt_math.dart';

class DebtView {
  final Map<String, dynamic> raw;
  DebtView(this.raw);

  String get id => '${raw['id']}';
  String get name => '${raw['name'] ?? ''}';
  String get type => '${raw['type'] ?? 'loan'}';
  String get method => '${raw['method'] ?? 'equal_installment'}';
  String get currency => '${raw['currency'] ?? 'CNY'}';
  String get status => '${raw['status'] ?? 'active'}';
  String get linkedAccountId => '${raw['linkedAccountId'] ?? ''}';
  String get note => '${raw['note'] ?? ''}';
  bool get settled => status == 'settled';
  int get principalCents => _i(raw['principalCents']);
  int get remainingCents => _i(raw['remainingCents']);
  int get termMonths => _i(raw['termMonths']);
  int get paymentDay => _i(raw['paymentDay']);
  double get annualRatePct => _d(raw['annualRatePct']);
  DateTime get startDate =>
      DateTime.tryParse('${raw['startDate'] ?? ''}') ?? DateTime(2000);
  DateTime get firstDueDate => DebtService.firstDueDateOf(raw);

  double get progress =>
      principalCents <= 0 ? 0 : (1 - remainingCents / principalCents).clamp(0.0, 1.0);

  static int _i(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.round();
    return num.tryParse('$v')?.round() ?? 0;
  }

  static double _d(dynamic v) {
    if (v is num) return v.toDouble();
    return num.tryParse('$v')?.toDouble() ?? 0;
  }
}

class DebtSummary {
  final double accountDebts; // 账户层面的负债（信用卡 + 应付，与 accountTotals 同口径）
  final double creditCardDebt; // 其中信用卡欠款
  final double payableDebt; // 其中应付/待付
  final double standaloneDebt; // 债务中心独立登记的贷款 / 借款剩余本金
  final double totalDebt; // 总负债 = 账户负债 + 独立债务（去重口径）
  final double thisMonthDue; // 本月应还（债务中心里的贷款/借款）
  final double next30DaysDue;
  final double avgMonthlyIncome; // 近 3 个完整月平均收入
  final double? pressureRatio; // 本月应还 / 平均月收入
  final int activeCount;

  const DebtSummary({
    required this.accountDebts,
    required this.creditCardDebt,
    required this.payableDebt,
    required this.standaloneDebt,
    required this.totalDebt,
    required this.thisMonthDue,
    required this.next30DaysDue,
    required this.avgMonthlyIncome,
    required this.pressureRatio,
    required this.activeCount,
  });
}

class DebtService {
  DebtService._();

  /// 首期还款日：显式 firstDueDate 优先；否则取「起始日之后的第一个还款日」。
  static DateTime firstDueDateOf(Map<String, dynamic> debt) {
    final explicit = DateTime.tryParse('${debt['firstDueDate'] ?? ''}');
    if (explicit != null) {
      return DateTime(explicit.year, explicit.month, explicit.day);
    }
    final start =
        DateTime.tryParse('${debt['startDate'] ?? ''}') ?? DateTime.now();
    final s = DateTime(start.year, start.month, start.day);
    final payDay = (debt['paymentDay'] is num && (debt['paymentDay'] as num) > 0)
        ? (debt['paymentDay'] as num).toInt()
        : s.day;
    DateTime inMonth(int y, int m) {
      final last = DateTime(y, m + 1, 0).day;
      return DateTime(y, m, payDay > last ? last : payDay);
    }

    var cand = inMonth(s.year, s.month);
    if (!cand.isAfter(s)) cand = inMonth(s.year, s.month + 1);
    return cand;
  }

  /// 截至 [today]（不含当天）已经到期的期数。
  static int elapsedPeriods(DateTime firstDue, DateTime today) {
    final t = DateTime(today.year, today.month, today.day);
    var n = 0;
    while (n < 600) {
      final d = addMonthsClamped(firstDue, n);
      if (!d.isBefore(t)) break;
      n++;
    }
    return n;
  }

  /// 下一个还款日（>= 今天）。
  static DateTime nextDueDate(Map<String, dynamic> debt, {DateTime? now}) {
    final t0 = now ?? DateTime.now();
    final today = DateTime(t0.year, t0.month, t0.day);
    final first = firstDueDateOf(debt);
    final elapsed = elapsedPeriods(first, today);
    return addMonthsClamped(first, elapsed);
  }

  static int remainingMonths(Map<String, dynamic> debt, {DateTime? now}) {
    final term = debt['termMonths'] is num ? (debt['termMonths'] as num).toInt() : 1;
    final elapsed = elapsedPeriods(firstDueDateOf(debt), now ?? DateTime.now());
    final left = term - elapsed;
    return left < 1 ? 1 : left;
  }

  /// 按登记的本金、利率、期数、还款方式生成的完整计划表。
  static List<DebtScheduleRow> fullSchedule(Map<String, dynamic> debt) {
    final v = DebtView(debt);
    if (v.method == 'custom') {
      final raw = debt['customSchedule'];
      if (raw is List && raw.isNotEmpty) {
        return [
          for (var i = 0; i < raw.length; i++)
            if (raw[i] is Map)
              DebtScheduleRow.fromMap(
                  (raw[i] as Map).cast<String, dynamic>(),
                  fallbackSeq: i + 1)
        ];
      }
    }
    final first = firstDueDateOf(debt);
    if (v.method == 'equal_principal') {
      return DebtMath.equalPrincipal(
        principalCents: v.principalCents,
        annualRatePct: v.annualRatePct,
        termMonths: v.termMonths,
        firstDueDate: first,
      );
    }
    return DebtMath.equalInstallment(
      principalCents: v.principalCents,
      annualRatePct: v.annualRatePct,
      termMonths: v.termMonths,
      firstDueDate: first,
    );
  }

  /// 从今天起的剩余还款计划：以「剩余本金 + 剩余期数 + 下个还款日」重算。
  static List<DebtScheduleRow> upcomingSchedule(
    Map<String, dynamic> debt, {
    DateTime? now,
  }) {
    final v = DebtView(debt);
    if (v.remainingCents <= 0) return const [];
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    if (v.method == 'custom') {
      final raw = debt['customSchedule'];
      if (raw is List) {
        return [
          for (var i = 0; i < raw.length; i++)
            if (raw[i] is Map &&
                (DateTime.tryParse('${(raw[i] as Map)['dueDate'] ?? ''}')
                        ?.isBefore(today) ??
                    false) ==
                    false)
              DebtScheduleRow.fromMap(
                  (raw[i] as Map).cast<String, dynamic>(),
                  fallbackSeq: i + 1)
        ];
      }
    }
    final next = nextDueDate(debt, now: today);
    final months = remainingMonths(debt, now: today);
    return v.method == 'equal_principal'
        ? DebtMath.equalPrincipal(
            principalCents: v.remainingCents,
            annualRatePct: v.annualRatePct,
            termMonths: months,
            firstDueDate: next,
          )
        : DebtMath.equalInstallment(
            principalCents: v.remainingCents,
            annualRatePct: v.annualRatePct,
            termMonths: months,
            firstDueDate: next,
          );
  }

  /// 把剩余还款计划写进 store.debtRepaymentPlans（持久化，供查看与报告）。
  static void saveSchedule(Store store, String debtId, {DateTime? now}) {
    final d = store.debtAccountRaw(debtId);
    if (d == null) return;
    final rows = upcomingSchedule(d, now: now);
    store.saveDebtPlan(debtId, [for (final r in rows) r.toMap()]);
  }

  /// 该债务是否已关联到账户层面的负债账户（信用卡 / 应付）。
  /// 关联后它的欠款已在账户负债里，汇总时不再重复计入。
  static bool linkedToAccountLiability(Store store, Map<String, dynamic> debt) {
    final linked = '${debt['linkedAccountId'] ?? ''}';
    if (linked.isEmpty) return false;
    final a = store.account(linked);
    return a != null && a.isDebt;
  }

  /// 债务总会话：总负债（去重）+ 本月应还 + 月还款压力。
  static DebtSummary summary(Store store, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final monthEnd = DateTime(n.year, n.month + 1, 0);
    final in30 = today.add(const Duration(days: 30));
    final totals = store.accountTotals();
    var credit = 0.0;
    var payable = 0.0;
    for (final a in store.state.accounts) {
      if (a.hidden || a.includeInNet == false) continue;
      if (!a.isDebt) continue;
      final bal = store.accTotalBase(a);
      if (bal >= 0) continue;
      if (a.type == 'credit') {
        credit += -bal;
      } else {
        payable += -bal;
      }
    }
    final standaloneYuan = store.standaloneDebtCents() / 100.0;
    var thisMonth = 0.0;
    var next30 = 0.0;
    var active = 0;
    for (final d in store.debtAccounts) {
      final v = DebtView(d);
      if (v.settled) continue;
      active++;
      if (linkedToAccountLiability(store, d)) continue;
      final rows = upcomingSchedule(d, now: today);
      if (rows.isEmpty) continue;
      final cur = v.currency.isEmpty ? store.baseCurrency() : v.currency;
      for (final r in rows) {
        final amt = store.toBase(r.paymentCents / 100.0, cur);
        if (!r.dueDate.isAfter(monthEnd)) thisMonth += amt;
        if (!r.dueDate.isAfter(in30)) next30 += amt;
      }
    }
    // 近 3 个完整月平均收入
    var incSum = 0.0;
    for (var i = 1; i <= 3; i++) {
      final dt = DateTime(n.year, n.month - i, 1);
      final ym = monthKeyOf(dt);
      final recs = store.records.where((r) => r.monthKey == ym).toList();
      incSum += store.summaryOf(recs).income;
    }
    final avgIncome = round2(incSum / 3);
    final ratio =
        avgIncome > 0 ? (thisMonth / avgIncome) : null;
    return DebtSummary(
      accountDebts: totals.debts,
      creditCardDebt: round2(credit),
      payableDebt: round2(payable),
      standaloneDebt: round2(standaloneYuan),
      totalDebt: round2(totals.debts + standaloneYuan),
      thisMonthDue: round2(thisMonth),
      next30DaysDue: round2(next30),
      avgMonthlyIncome: avgIncome,
      pressureRatio: ratio == null ? null : round2(ratio * 100) / 100,
      activeCount: active,
    );
  }

  /// 提前还款模拟（以当前剩余本金、剩余期数、下个还款日重算）。
  static PrepayResult simulatePrepay(
    Map<String, dynamic> debt,
    int extraCents,
    String mode, {
    DateTime? now,
  }) {
    final v = DebtView(debt);
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final next = nextDueDate(debt, now: today);
    final months = remainingMonths(debt, now: today);
    return DebtMath.simulatePrepay(
      remainingCents: v.remainingCents,
      annualRatePct: v.annualRatePct,
      remainingMonths: months,
      nextDueDate: next,
      extraCents: extraCents,
      mode: mode,
      method: v.method == 'equal_principal' ? 'equal_principal' : 'equal_installment',
    );
  }

  /// 类型中文名
  static String typeLabel(String type) {
    switch (type) {
      case 'borrow':
        return '借款';
      case 'other':
        return '其他负债';
      case 'loan':
      default:
        return '贷款';
    }
  }

  static String methodLabel(String method) {
    switch (method) {
      case 'equal_principal':
        return '等额本金';
      case 'custom':
        return '自定义';
      case 'equal_installment':
      default:
        return '等额本息';
    }
  }
}

/// 供页面展示的便捷金额格式化（分 → 元字符串）。
String centsToYuanText(int cents, {int decimals = 2}) {
  final v = cents / 100.0;
  return v.toStringAsFixed(decimals);
}

/// 金额（元）→ 分，走 Money 保证四舍五入一致。
int yuanTextToCents(String text) {
  final v = num.tryParse(text.trim()) ?? 0;
  return Money.fromYuan(v).cents;
}