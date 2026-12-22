/// 债务计算引擎（纯函数、整数「分」运算）。
///
/// - 等额本息：每期还款额相同；利息 = 期初剩余本金 × 月利率；末期本金兜底，
///   保证所有期次本金之和精确等于本金（不因四舍五入差 1 分）。
/// - 等额本金：每期本金递减（按累计取整法摊分，合计精确等于本金），
///   利息随剩余本金递减。
/// - 提前还款模拟：支持「缩短期限（月供不变）」与「减少月供（期限不变）」。
library;

class DebtScheduleRow {
  final int seq;
  final DateTime dueDate;
  final int paymentCents;
  final int principalCents;
  final int interestCents;
  final int remainingCents;

  const DebtScheduleRow({
    required this.seq,
    required this.dueDate,
    required this.paymentCents,
    required this.principalCents,
    required this.interestCents,
    required this.remainingCents,
  });

  Map<String, dynamic> toMap() => <String, dynamic>{
        'seq': seq,
        'dueDate': _dkey(dueDate),
        'paymentCents': paymentCents,
        'principalCents': principalCents,
        'interestCents': interestCents,
        'remainingCents': remainingCents,
      };

  static DebtScheduleRow fromMap(Map raw, {int fallbackSeq = 0}) {
    final due = DateTime.tryParse('${raw['dueDate'] ?? ''}') ?? DateTime(2000);
    return DebtScheduleRow(
      seq: raw['seq'] is num ? (raw['seq'] as num).toInt() : fallbackSeq,
      dueDate: DateTime(due.year, due.month, due.day),
      paymentCents: _int(raw['paymentCents']),
      principalCents: _int(raw['principalCents']),
      interestCents: _int(raw['interestCents']),
      remainingCents: _int(raw['remainingCents']),
    );
  }

  static int _int(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.round();
    return num.tryParse('$v')?.round() ?? 0;
  }

  static String _dkey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// 按月推进并处理短月（1/31 → 2/28 等）。
DateTime addMonthsClamped(DateTime from, int months) {
  final m0 = from.month + months;
  final y = from.year + (m0 - 1) ~/ 12;
  final m = (m0 - 1) % 12 + 1;
  final last = DateTime(y, m + 1, 0).day;
  return DateTime(y, m, from.day > last ? last : from.day);
}

class PrepayResult {
  final int extraCents;
  final int baselineInterestCents;
  final int newInterestCents;
  final int savedInterestCents;
  final int baselineMonths;
  final int newMonths;
  final DateTime? newEndDate;
  final int baselineMonthlyPaymentCents;
  final int newFirstPaymentCents;

  const PrepayResult({
    required this.extraCents,
    required this.baselineInterestCents,
    required this.newInterestCents,
    required this.savedInterestCents,
    required this.baselineMonths,
    required this.newMonths,
    required this.newEndDate,
    required this.baselineMonthlyPaymentCents,
    required this.newFirstPaymentCents,
  });
}

class DebtMath {
  DebtMath._();

  static int _int(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.round();
    return num.tryParse('$v')?.round() ?? 0;
  }

  static int totalInterestCents(List<DebtScheduleRow> rows) =>
      rows.fold(0, (s, r) => s + r.interestCents);

  static int totalPaymentCents(List<DebtScheduleRow> rows) =>
      rows.fold(0, (s, r) => s + r.paymentCents);

  /// 等额本息计划表。annualRatePct 为年利率百分数（如 4.5 表示 4.5%）。
  static List<DebtScheduleRow> equalInstallment({
    required int principalCents,
    required double annualRatePct,
    required int termMonths,
    required DateTime firstDueDate,
  }) {
    final p = principalCents < 0 ? 0 : principalCents;
    final n = termMonths < 1 ? 1 : termMonths;
    if (p == 0) return const [];
    final r = annualRatePct / 100.0 / 12.0;
    final payment = r <= 0
        ? (p / n).round()
        : (p * r * _pow(1 + r, n) / (_pow(1 + r, n) - 1)).round();
    final rows = <DebtScheduleRow>[];
    var balance = p;
    for (var i = 1; i <= n && balance > 0; i++) {
      final interest = r <= 0 ? 0 : (balance * r).round();
      var principal = payment - interest;
      if (i == n || principal <= 0 || principal >= balance) {
        // 末期兜底 / 防止负摊销：本金直接还清剩余
        principal = balance;
      }
      final pay = principal + interest;
      balance -= principal;
      rows.add(DebtScheduleRow(
        seq: i,
        dueDate: addMonthsClamped(firstDueDate, i - 1),
        paymentCents: pay,
        principalCents: principal,
        interestCents: interest,
        remainingCents: balance,
      ));
    }
    return rows;
  }

  /// 等额本金计划表：每期本金按累计取整摊分，合计精确等于本金。
  static List<DebtScheduleRow> equalPrincipal({
    required int principalCents,
    required double annualRatePct,
    required int termMonths,
    required DateTime firstDueDate,
  }) {
    final p = principalCents < 0 ? 0 : principalCents;
    final n = termMonths < 1 ? 1 : termMonths;
    if (p == 0) return const [];
    final r = annualRatePct / 100.0 / 12.0;
    final rows = <DebtScheduleRow>[];
    var balance = p;
    var prevCum = 0;
    for (var i = 1; i <= n && balance > 0; i++) {
      final cum = (p * i / n).round();
      var principal = i == n ? balance : (cum - prevCum);
      prevCum = cum;
      if (principal <= 0) principal = 0;
      if (principal > balance) principal = balance;
      final interest = r <= 0 ? 0 : (balance * r).round();
      balance -= principal;
      rows.add(DebtScheduleRow(
        seq: i,
        dueDate: addMonthsClamped(firstDueDate, i - 1),
        paymentCents: principal + interest,
        principalCents: principal,
        interestCents: interest,
        remainingCents: balance,
      ));
    }
    return rows;
  }

  /// 自定义计划：按用户填写的每期还款额（至少填 [paymentCents] 或本金）
  /// 生成计划表。只填每期还款额时，利息按年利率逐期计算、本金 = 还款 − 利息。
  static List<DebtScheduleRow> custom({
    required int principalCents,
    required double annualRatePct,
    required List<Map<String, dynamic>> drafts,
    required DateTime firstDueDate,
  }) {
    final p = principalCents < 0 ? 0 : principalCents;
    if (p == 0) return const [];
    final r = annualRatePct / 100.0 / 12.0;
    final rows = <DebtScheduleRow>[];
    var balance = p;
    var i = 0;
    for (final d in drafts) {
      if (balance <= 0) break;
      i++;
      final due = DateTime.tryParse('${d['dueDate'] ?? ''}') ??
          addMonthsClamped(firstDueDate, i - 1);
      var pay = _int(d['paymentCents']);
      if (pay <= 0) continue;
      final hasSplit = d['principalCents'] is num && (d['principalCents'] as num) > 0;
      int principal;
      int interest;
      if (hasSplit) {
        principal = _int(d['principalCents']);
        interest = d['interestCents'] is num
            ? _int(d['interestCents'])
            : (r <= 0 ? 0 : (balance * r).round());
      } else {
        interest = r <= 0 ? 0 : (balance * r).round();
        principal = pay - interest;
      }
      if (principal <= 0) principal = 0;
      if (principal > balance) principal = balance;
      interest = pay - principal;
      if (interest < 0) interest = 0;
      balance -= principal;
      rows.add(DebtScheduleRow(
        seq: i,
        dueDate: DateTime(due.year, due.month, due.day),
        paymentCents: principal + interest,
        principalCents: principal,
        interestCents: interest,
        remainingCents: balance,
      ));
    }
    return rows;
  }

  /// 固定每期还款额（等额本息口径）的摊销模拟，返回计划表；
  /// 每期还款不足以覆盖利息时，末期一次性还清（最多 600 期）。
  static List<DebtScheduleRow> fixedPayment({
    required int principalCents,
    required double annualRatePct,
    required int paymentCents,
    required DateTime firstDueDate,
  }) {
    final p = principalCents < 0 ? 0 : principalCents;
    if (p == 0 || paymentCents <= 0) return const [];
    final r = annualRatePct / 100.0 / 12.0;
    final rows = <DebtScheduleRow>[];
    var balance = p;
    for (var i = 1; i <= 600 && balance > 0; i++) {
      final interest = r <= 0 ? 0 : (balance * r).round();
      var principal = paymentCents - interest;
      if (principal <= 0) principal = 0;
      if (principal >= balance) principal = balance;
      final pay = principal + interest;
      balance -= principal;
      rows.add(DebtScheduleRow(
        seq: i,
        dueDate: addMonthsClamped(firstDueDate, i - 1),
        paymentCents: pay,
        principalCents: principal,
        interestCents: interest,
        remainingCents: balance,
      ));
    }
    return rows;
  }

  /// 固定每期本金（等额本金口径）的摊销模拟（用于「缩短期限」）。
  static List<DebtScheduleRow> fixedPrincipal({
    required int principalCents,
    required double annualRatePct,
    required int principalPerPeriodCents,
    required DateTime firstDueDate,
  }) {
    final p = principalCents < 0 ? 0 : principalCents;
    if (p == 0 || principalPerPeriodCents <= 0) return const [];
    final r = annualRatePct / 100.0 / 12.0;
    final rows = <DebtScheduleRow>[];
    var balance = p;
    for (var i = 1; i <= 600 && balance > 0; i++) {
      final principal =
          principalPerPeriodCents >= balance ? balance : principalPerPeriodCents;
      final interest = r <= 0 ? 0 : (balance * r).round();
      balance -= principal;
      rows.add(DebtScheduleRow(
        seq: i,
        dueDate: addMonthsClamped(firstDueDate, i - 1),
        paymentCents: principal + interest,
        principalCents: principal,
        interestCents: interest,
        remainingCents: balance,
      ));
    }
    return rows;
  }

  /// 提前还款模拟。
  /// [mode]='shorten'：月供基本不变、缩短期限；'reduce'：期限不变、降低月供。
  static PrepayResult simulatePrepay({
    required int remainingCents,
    required double annualRatePct,
    required int remainingMonths,
    required DateTime nextDueDate,
    required int extraCents,
    required String mode,
    String method = 'equal_installment',
  }) {
    final p = remainingCents < 0 ? 0 : remainingCents;
    final n = remainingMonths < 1 ? 1 : remainingMonths;
    final isEqualPrincipal = method == 'equal_principal';
    final base = isEqualPrincipal
        ? equalPrincipal(
            principalCents: p,
            annualRatePct: annualRatePct,
            termMonths: n,
            firstDueDate: nextDueDate)
        : equalInstallment(
            principalCents: p,
            annualRatePct: annualRatePct,
            termMonths: n,
            firstDueDate: nextDueDate);
    final baseInterest = totalInterestCents(base);
    final extra = extraCents < 0 ? 0 : (extraCents > p ? p : extraCents);
    final newP = p - extra;
    List<DebtScheduleRow> after;
    if (newP <= 0) {
      after = const [];
    } else if (mode == 'reduce') {
      after = isEqualPrincipal
          ? equalPrincipal(
              principalCents: newP,
              annualRatePct: annualRatePct,
              termMonths: n,
              firstDueDate: nextDueDate)
          : equalInstallment(
              principalCents: newP,
              annualRatePct: annualRatePct,
              termMonths: n,
              firstDueDate: nextDueDate);
    } else {
      // shorten：保持原月供（等额本息）或原每期本金（等额本金）
      if (isEqualPrincipal) {
        final per = base.isEmpty ? newP : base.first.principalCents;
        after = fixedPrincipal(
            principalCents: newP,
            annualRatePct: annualRatePct,
            principalPerPeriodCents: per,
            firstDueDate: nextDueDate);
      } else {
        final pay = base.isEmpty ? newP : base.first.paymentCents;
        after = fixedPayment(
            principalCents: newP,
            annualRatePct: annualRatePct,
            paymentCents: pay,
            firstDueDate: nextDueDate);
      }
    }
    final newInterest = totalInterestCents(after);
    return PrepayResult(
      extraCents: extra,
      baselineInterestCents: baseInterest,
      newInterestCents: newInterest,
      savedInterestCents: baseInterest - newInterest,
      baselineMonths: base.length,
      newMonths: after.length,
      newEndDate: after.isEmpty ? nextDueDate : after.last.dueDate,
      baselineMonthlyPaymentCents: base.isEmpty ? 0 : base.first.paymentCents,
      newFirstPaymentCents: after.isEmpty ? 0 : after.first.paymentCents,
    );
  }

  static double _pow(double base, int exp) {
    var result = 1.0;
    for (var i = 0; i < exp; i++) {
      result *= base;
    }
    return result;
  }
}