/// 未来现金流预测引擎（7 / 30 / 90 天）。
///
/// 纳入：周期性收入、周期性支出、信用卡还款（本期账单应还）、贷款还款
/// （债务中心独立债务）、分期付款（未还期次）、已确认的待支付账单（延迟到账）。
/// 确定性分级：
/// - [CashflowCertainty.confirmed]：合同 / 账单 / 周期规则已确定金额与日期的
///   收支（周期账单、分期、信用卡本期应还、贷款月供、在途待结算账单）；
/// - [CashflowCertainty.predicted]：已登记但尚未实际扣款的订阅续费。
/// 预测金额只用于「预计余额」，绝不写入账本、不当作实际发生额。
library;

import 'package:youshu_app/core/utils/date_keys.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/features/finance_center/domain/debt_service.dart';

enum CashflowCertainty { confirmed, predicted }

class CashflowEvent {
  final DateTime date;
  final String title;
  final String kind; // periodicBill / installment / creditCard / loan / pendingSettlement / subscription
  final double amount; // 正 = 流入，负 = 流出（本位币）
  final CashflowCertainty certainty;
  final String sourceId;

  const CashflowEvent({
    required this.date,
    required this.title,
    required this.kind,
    required this.amount,
    required this.certainty,
    required this.sourceId,
  });

  bool get isIncome => amount >= 0;
  double get absAmount => amount.abs();
}

class CashflowDay {
  final DateTime date;
  final List<CashflowEvent> events;
  final double balanceBefore;
  final double balanceAfter;
  final double confirmedBalanceAfter;

  const CashflowDay({
    required this.date,
    required this.events,
    required this.balanceBefore,
    required this.balanceAfter,
    required this.confirmedBalanceAfter,
  });
}

class CashflowForecast {
  final DateTime startDate;
  final int days;
  final double startBalance;
  final List<CashflowEvent> events;
  final List<CashflowDay> dayList;
  final double confirmedIn;
  final double confirmedOut;
  final double predictedIn;
  final double predictedOut;
  final double endBalance;
  final double minBalance;
  final DateTime? minDate;
  final double minConfirmedBalance;
  final DateTime? firstGapDate; // 含预测口径下首次预计余额 < 0
  final DateTime? firstConfirmedGapDate; // 仅确定性收支下首次余额 < 0
  final double gapAmount; // 最大缺口（最低余额的相反数，无缺口为 0）

  const CashflowForecast({
    required this.startDate,
    required this.days,
    required this.startBalance,
    required this.events,
    required this.dayList,
    required this.confirmedIn,
    required this.confirmedOut,
    required this.predictedIn,
    required this.predictedOut,
    required this.endBalance,
    required this.minBalance,
    required this.minDate,
    required this.minConfirmedBalance,
    required this.firstGapDate,
    required this.firstConfirmedGapDate,
    required this.gapAmount,
  });

  bool get hasGapWarning => firstGapDate != null;
  bool get hasConfirmedGap => firstConfirmedGapDate != null;
}

class CashflowForecastService {
  CashflowForecastService._();

  static const Map<String, String> kindLabels = {
    'periodicBill': '周期收支',
    'installment': '分期付款',
    'creditCard': '信用卡还款',
    'loan': '贷款还款',
    'pendingSettlement': '待结算账单',
    'subscription': '订阅续费',
  };

  static double _num(dynamic v) {
    if (v is num) return v.isFinite ? v.toDouble() : 0;
    return num.tryParse('$v')?.toDouble() ?? 0;
  }

  static CashflowForecast build(Store store, {int days = 30, DateTime? now}) {
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    // 预测窗口含今天，共 days 天
    final int span = days < 1 ? 1 : days;
    final end = DateTime(today.year, today.month, today.day + span - 1);
    final base = store.baseCurrency();
    final events = <CashflowEvent>[];

    // ---- 1) 周期性收入 / 支出（已启用的周期账单规则） ----
    for (final p in store.periodicBillList) {
      if (p['enabled'] == false || p['archived'] == true) continue;
      final ledger = '${p['ledger'] ?? store.state.ledger}';
      if (store.ledgerIsClosed(ledger)) continue;
      final amount = _num(p['amount']);
      if (amount <= 0) continue;
      final isIncome = '${p['type']}' == 'income';
      final cur = '${p['currency'] ?? base}';
      final amtBase = store.toBase(amount, cur);
      final id = '${p['id']}';
      for (var d = today;
          !d.isAfter(end);
          d = DateTime(d.year, d.month, d.day + 1)) {
        if (!store.periodicBillMatches(p, d)) continue;
        // 本月/本期已记过账的，不再预测（避免把已发生当预计）
        if (store.periodicBillDoneThisMonth(id, monthKeyOf(d)) > 0) continue;
        events.add(CashflowEvent(
          date: d,
          title: '${p['name'] ?? '周期账单'}'.trim().isEmpty
              ? '周期账单'
              : '${p['name']}',
          kind: 'periodicBill',
          amount: isIncome ? amtBase : -amtBase,
          certainty: CashflowCertainty.confirmed,
          sourceId: id,
        ));
      }
    }

    // ---- 2) 分期付款（未还期次；逾期未还的挂在今天提醒） ----
    for (final p in store.periodicList) {
      if (p['archived'] == true) continue;
      final ledger = '${p['ledger'] ?? store.state.ledger}';
      if (store.ledgerIsClosed(ledger)) continue;
      final isIncome = '${p['type']}' == 'income';
      final cur = '${p['currency'] ?? base}';
      final pid = '${p['id']}';
      final periods = p['periods'] is num ? (p['periods'] as num).toInt() : 0;
      for (final inst in store.ensureInstallments(p)) {
        final st = store.installmentState(inst, today: today);
        if (st != 'pending' && st != 'overdue') continue;
        final due = DateTime.tryParse('${inst['dueDate'] ?? ''}');
        if (due == null) continue;
        final dueDay = DateTime(due.year, due.month, due.day);
        final eff = dueDay.isBefore(today) ? today : dueDay;
        if (eff.isAfter(end)) continue;
        final amt = _num(inst['amount']);
        if (amt <= 0) continue;
        final amtBase = store.toBase(amt, cur);
        final seq = inst['seq'] is num ? (inst['seq'] as num).toInt() : 0;
        events.add(CashflowEvent(
          date: eff,
          title: '分期 · ${p['name'] ?? ''}${periods > 0 ? '（$seq/$periods）' : ''}',
          kind: 'installment',
          amount: isIncome ? amtBase : -amtBase,
          certainty: CashflowCertainty.confirmed,
          sourceId: '$pid#$seq',
        ));
      }
    }

    // ---- 3) 信用卡还款（当前账期应还金额，到期日） ----
    for (final a in store.state.accounts) {
      if (a.hidden || a.type != 'credit') continue;
      if (!store.canAccessAccount(a)) continue;
      final st = store.creditStatement(a, now: today);
      if (st == null || st.dueDate == null || st.amount <= 0) continue;
      final cur = st.currency.isEmpty ? base : st.currency;
      final amtBase = store.toBase(st.amount, cur);
      final due = st.dueDate!;
      final dueDay = DateTime(due.year, due.month, due.day);
      final eff = dueDay.isBefore(today) ? today : dueDay;
      if (eff.isAfter(end)) continue;
      events.add(CashflowEvent(
        date: eff,
        title: '信用卡还款 · ${a.name}',
        kind: 'creditCard',
        amount: -amtBase,
        certainty: CashflowCertainty.confirmed,
        sourceId: a.id,
      ));
    }

    // ---- 4) 贷款 / 借款还款（债务中心独立债务的剩余计划） ----
    for (final d in store.debtAccounts) {
      final v = DebtView(d);
      if (v.settled) continue;
      // 已关联信用卡 / 应付账户的债务：其还款已由账户负债口径覆盖，不重复预测
      if (DebtService.linkedToAccountLiability(store, d)) continue;
      final rows = DebtService.upcomingSchedule(d, now: today);
      if (rows.isEmpty) continue;
      final cur = v.currency.isEmpty ? base : v.currency;
      for (final r in rows) {
        final dueDay = DateTime(r.dueDate.year, r.dueDate.month, r.dueDate.day);
        final eff = dueDay.isBefore(today) ? today : dueDay;
        if (eff.isAfter(end)) continue;
        final amtBase = store.toBase(r.paymentCents / 100.0, cur);
        events.add(CashflowEvent(
          date: eff,
          title: '${DebtService.typeLabel(v.type)}还款 · ${v.name}',
          kind: 'loan',
          amount: -amtBase,
          certainty: CashflowCertainty.confirmed,
          sourceId: '${v.id}#${r.seq}',
        ));
      }
    }

    // ---- 5) 已确认的待支付 / 待到账账单（延迟到账、尚未入账） ----
    for (final r in store.records) {
      if (!r.pendingSettlement) continue;
      if (r.type != 'expense' && r.type != 'income') continue;
      final exp = r.settlementExpectedAt.trim();
      if (exp.isEmpty) continue;
      final d0 = DateTime.tryParse(exp.length >= 10 ? exp.substring(0, 10) : exp);
      if (d0 == null) continue;
      final day = DateTime(d0.year, d0.month, d0.day);
      if (day.isBefore(today) || day.isAfter(end)) continue;
      final amt = store.baseOf(r);
      if (amt <= 0) continue;
      events.add(CashflowEvent(
        date: day,
        title: '${r.type == 'income' ? '待到账' : '待支付'} · ${r.note.isEmpty ? '账单' : r.note}',
        kind: 'pendingSettlement',
        amount: r.type == 'income' ? amt : -amt,
        certainty: CashflowCertainty.confirmed,
        sourceId: r.id,
      ));
    }

    // ---- 6) 订阅续费（预测性：已登记但尚未实际扣款） ----
    for (final s in store.subscriptions) {
      if ('${s['status'] ?? 'active'}' != 'active') continue;
      final next = DateTime.tryParse('${s['nextDate'] ?? ''}');
      if (next == null) continue;
      final day = DateTime(next.year, next.month, next.day);
      final eff = day.isBefore(today) ? today : day;
      if (eff.isAfter(end)) continue;
      final cents = s['amountCents'] is num ? (s['amountCents'] as num).toInt() : 0;
      if (cents <= 0) continue;
      final cur = '${s['currency'] ?? ''}'.trim().isEmpty
          ? base
          : '${s['currency']}';
      final amtBase = store.toBase(cents / 100.0, cur);
      events.add(CashflowEvent(
        date: eff,
        title: '订阅续费 · ${s['name'] ?? ''}',
        kind: 'subscription',
        amount: -amtBase,
        certainty: CashflowCertainty.predicted,
        sourceId: '${s['id']}',
      ));
    }

    events.sort((a, b) {
      final c = a.date.compareTo(b.date);
      if (c != 0) return c;
      // 同一天：流入在前（收入先到账），再按金额绝对值降序
      return b.amount.compareTo(a.amount);
    });

    // ---- 逐日余额 ----
    final startBalance = round2(store.liquidTotal());
    final dayList = <CashflowDay>[];
    var bal = startBalance;
    var confirmedBal = startBalance;
    var confirmedIn = 0.0;
    var confirmedOut = 0.0;
    var predictedIn = 0.0;
    var predictedOut = 0.0;
    var minBalance = startBalance;
    DateTime? minDate;
    DateTime? firstGapDate;
    DateTime? firstConfirmedGapDate;
    var minConfirmed = startBalance;

    for (var d = today; !d.isAfter(end); d = DateTime(d.year, d.month, d.day + 1)) {
      final dayEvents = [
        for (final e in events)
          if (e.date.year == d.year && e.date.month == d.month && e.date.day == d.day)
            e
      ];
      final before = bal;
      for (final e in dayEvents) {
        bal += e.amount;
        if (e.certainty == CashflowCertainty.confirmed) {
          confirmedBal += e.amount;
          if (e.amount >= 0) {
            confirmedIn += e.amount;
          } else {
            confirmedOut += -e.amount;
          }
        } else if (e.amount >= 0) {
          predictedIn += e.amount;
        } else {
          predictedOut += -e.amount;
        }
      }
      bal = round2(bal);
      confirmedBal = round2(confirmedBal);
      if (bal < minBalance - 0.004) {
        minBalance = bal;
        minDate = d;
      }
      if (confirmedBal < minConfirmed - 0.004) minConfirmed = confirmedBal;
      if (bal < -0.004 && firstGapDate == null) firstGapDate = d;
      if (confirmedBal < -0.004 && firstConfirmedGapDate == null) {
        firstConfirmedGapDate = d;
      }
      dayList.add(CashflowDay(
        date: d,
        events: dayEvents,
        balanceBefore: round2(before),
        balanceAfter: bal,
        confirmedBalanceAfter: confirmedBal,
      ));
    }

    return CashflowForecast(
      startDate: today,
      days: span,
      startBalance: startBalance,
      events: events,
      dayList: dayList,
      confirmedIn: round2(confirmedIn),
      confirmedOut: round2(confirmedOut),
      predictedIn: round2(predictedIn),
      predictedOut: round2(predictedOut),
      endBalance: round2(bal),
      minBalance: round2(minBalance),
      minDate: minDate,
      minConfirmedBalance: round2(minConfirmed),
      firstGapDate: firstGapDate,
      firstConfirmedGapDate: firstConfirmedGapDate,
      gapAmount: minBalance < 0 ? round2(-minBalance) : 0,
    );
  }

  /// 预测快照（存 settings / cashflowForecasts 用，只存汇总不存流水明细）。
  static Map<String, dynamic> snapshotOf(CashflowForecast f) => <String, dynamic>{
        'days': f.days,
        'startDate': dateKey(f.startDate),
        'startBalance': f.startBalance,
        'endBalance': f.endBalance,
        'minBalance': f.minBalance,
        'minDate': f.minDate == null ? '' : dateKey(f.minDate!),
        'gapDate': f.firstGapDate == null ? '' : dateKey(f.firstGapDate!),
        'confirmedIn': f.confirmedIn,
        'confirmedOut': f.confirmedOut,
        'predictedOut': f.predictedOut,
        'eventCount': f.events.length,
      };
}