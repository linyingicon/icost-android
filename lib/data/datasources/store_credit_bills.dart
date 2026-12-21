part of 'store.dart';

/// P2 D2：历史账单逐期快照。
///
/// 每期账单按账单日切分，记录：本期账单金额（出账时欠款）、已还金额、
/// 剩余待还、到期日与账期起止。扫描当前流水可还原任意历史期次；
/// 持久化在账户 `billSnapshots` 字段内，出账后的金额不会因为后续删改
/// 旧流水而丢失（旧数据没有该字段时自动按流水推导，向前兼容）。
class CreditBillSnapshot {
  final String currency;
  final DateTime periodStart;
  final DateTime periodEnd;
  final DateTime statementDate;
  final DateTime? dueDate;

  /// 出账时账单金额（正数=欠款）
  final double statementAmount;

  /// 出账后累计已还 / 退款抵扣
  final double paidAmount;

  /// 剩余待还（= statementAmount - paidAmount，不小于 0）
  final double remaining;

  /// 当前总欠款（仅当前期有意义，历史期按当时推算）
  final double totalDebt;

  const CreditBillSnapshot({
    required this.currency,
    required this.periodStart,
    required this.periodEnd,
    required this.statementDate,
    required this.dueDate,
    required this.statementAmount,
    required this.paidAmount,
    required this.remaining,
    required this.totalDebt,
  });

  String get statementKey => dateKey(statementDate);

  bool get settled => remaining <= 0.005;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'currency': currency,
        'statementDate': statementKey,
        'periodStart': dateKey(periodStart),
        'periodEnd': dateKey(periodEnd),
        'dueDate': dueDate == null ? null : dateKey(dueDate!),
        'statementAmount': statementAmount,
        'paidAmount': paidAmount,
        'remaining': remaining,
        'totalDebt': totalDebt,
      };

  static CreditBillSnapshot? fromJson(dynamic v) {
    if (v is! Map) return null;
    final m = v is Map<String, dynamic> ? v : Map<String, dynamic>.from(v);
    final st = DateTime.tryParse('${m['statementDate'] ?? ''}');
    if (st == null) return null;
    final ps = DateTime.tryParse('${m['periodStart'] ?? ''}') ?? st;
    final pe = DateTime.tryParse('${m['periodEnd'] ?? ''}') ?? st;
    final dueRaw = '${m['dueDate'] ?? ''}';
    num n(String k) => num.tryParse('${m[k] ?? 0}') ?? 0;
    final amount = round2(n('statementAmount'));
    final paid = round2(n('paidAmount'));
    return CreditBillSnapshot(
      currency: '${m['currency'] ?? 'CNY'}',
      periodStart: ps,
      periodEnd: pe,
      statementDate: st,
      dueDate: dueRaw.isEmpty ? null : DateTime.tryParse(dueRaw),
      statementAmount: amount,
      paidAmount: paid,
      remaining: round2(n('remaining')),
      totalDebt: round2(n('totalDebt')),
    );
  }
}

extension StoreCreditBills on Store {
  List<String> _billCurrencies(Account card) {
    final out = <String>[];
    for (final s in accSubs(card)) {
      if (s.code.isNotEmpty && !out.contains(s.code)) out.add(s.code);
    }
    if (out.isEmpty) out.add(accMain(card));
    return out;
  }

  DateTime _nextBillDueDate(DateTime statement, int dueDay) {
    if (dueDay < 1) return statement;
    var due = Store._dayInMonth(statement.year, statement.month, dueDay);
    if (!due.isAfter(statement)) {
      due = Store._dayInMonth(statement.year, statement.month + 1, dueDay);
    }
    return due;
  }

  /// 按当前流水推导某张卡最近 [count] 期账单（新→旧）。
  ///
  /// 每期口径与 [creditStatement] 同源：
  /// 出账时欠款 = 当前余额按「账单日之后流水」倒推；
  /// 已还 = 账单日之后的还款 / 退款（正向 delta）。
  /// 若账户已有持久化快照且期次匹配，优先采用快照里的出账金额，
  /// 避免事后删改旧流水把历史账单改掉。
  List<CreditBillSnapshot> creditBillHistory(
    Account card, {
    String? currency,
    DateTime? now,
    int count = 12,
  }) {
    if (card.type != 'credit' && card.type != 'huabei') return const [];
    final billDay = card.billDay.toInt();
    if (billDay < 1) return const [];
    final code =
        (currency == null || currency.isEmpty) ? accMain(card) : currency;
    CurrencySub? sub;
    for (final s in accSubs(card)) {
      if (s.code == code) {
        sub = s;
        break;
      }
    }
    if (sub == null) return const [];

    final today = now ?? DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    var latest = Store._dayInMonth(todayDate.year, todayDate.month, billDay);
    if (latest.isAfter(todayDate)) {
      latest = Store._dayInMonth(todayDate.year, todayDate.month - 1, billDay);
    }
    final billInPeriod = card.billInPeriod;
    final dueDay = card.dueDay.toInt();

    // 持久化快照索引：币种|账单日
    final stored = <String, CreditBillSnapshot>{};
    final rawSnaps = card.raw['billSnapshots'];
    if (rawSnaps is List) {
      for (final e in rawSnaps) {
        final snap = CreditBillSnapshot.fromJson(e);
        if (snap != null && snap.currency == code) {
          stored[snap.statementKey] = snap;
        }
      }
    }

    final out = <CreditBillSnapshot>[];
    for (var k = 0; k < count; k++) {
      final stDate = Store._dayInMonth(latest.year, latest.month - k, billDay);
      final prevBill = Store._dayInMonth(stDate.year, stDate.month - 1, billDay);
      final sKey = dateKey(stDate);
      var balanceAtStatement = sub.balance.toDouble();
      var creditsAfter = 0.0;
      for (final r in records) {
        if (r.date.length < 10) continue;
        if (r.accountId != card.id && r.toAccountId != card.id) continue;
        final key = r.date.substring(0, 10);
        final after =
            billInPeriod ? key.compareTo(sKey) > 0 : key.compareTo(sKey) >= 0;
        if (!after) continue;
        final delta = _cardDelta(r, card, code);
        if (delta == 0) continue;
        balanceAtStatement -= delta;
        if (delta > 0) creditsAfter += delta;
      }
      final derivedStatement = round2(
          (-balanceAtStatement).clamp(0.0, double.infinity).toDouble());
      final storedSnap = stored[sKey];
      final statementAmount = storedSnap != null
          ? storedSnap.statementAmount
          : derivedStatement;
      final paid = round2(creditsAfter < 0 ? 0 : creditsAfter);
      final remaining = round2(
          (statementAmount - paid).clamp(0.0, double.infinity).toDouble());
      final periodStart = billInPeriod
          ? DateTime(prevBill.year, prevBill.month, prevBill.day)
              .add(const Duration(days: 1))
          : prevBill;
      final periodEnd =
          billInPeriod ? stDate : stDate.subtract(const Duration(days: 1));
      out.add(CreditBillSnapshot(
        currency: code,
        periodStart: periodStart,
        periodEnd: periodEnd,
        statementDate: stDate,
        dueDate: dueDay >= 1 ? _nextBillDueDate(stDate, dueDay) : null,
        statementAmount: statementAmount,
        paidAmount: paid,
        remaining: remaining,
        totalDebt: round2(
            sub.balance < 0 ? -sub.balance.toDouble() : 0.0),
      ));
    }
    return out;
  }

  /// 把最近各期账单写入账户 `billSnapshots`（最新一期实时刷新，
  /// 历史期只补缺不覆盖，保证已出账金额稳定）。
  /// 返回新增/更新的快照条数；没有信用卡或无需改动时返回 0。
  int captureCreditBillSnapshots({DateTime? now}) {
    var changed = 0;
    final today = now ?? DateTime.now();
    for (final card in state.accounts) {
      if (card.type != 'credit' && card.type != 'huabei') continue;
      if (card.billDay < 1) continue;
      final list = <Map<String, dynamic>>[];
      final existing = <String, Map<String, dynamic>>{};
      final rawSnaps = card.raw['billSnapshots'];
      if (rawSnaps is List) {
        for (final e in rawSnaps) {
          if (e is! Map) continue;
          final m = Map<String, dynamic>.from(e);
          list.add(m);
          existing['${m['currency']}|${m['statementDate']}'] = m;
        }
      }
      var localChanged = false;
      for (final code in _billCurrencies(card)) {
        final hist = creditBillHistory(card, currency: code, now: today);
        for (var i = 0; i < hist.length; i++) {
          final snap = hist[i];
          final key = '${snap.currency}|${snap.statementKey}';
          final map = snap.toJson();
          final old = existing[key];
          if (old == null) {
            list.add(map);
            existing[key] = map;
            localChanged = true;
          } else if (i == 0) {
            // 最新一期：允许跑完还款后刷新已还 / 待还
            bool diff(String k) =>
                (num.tryParse('${old[k] ?? 0}') ?? 0) !=
                (num.tryParse('${map[k] ?? 0}') ?? 0);
            if (diff('paidAmount') ||
                diff('remaining') ||
                diff('statementAmount') ||
                diff('totalDebt')) {
              old.addAll(map);
              localChanged = true;
            }
          }
        }
      }
      if (localChanged) {
        card.raw['billSnapshots'] = list;
        changed++;
      }
    }
    return changed;
  }
}
