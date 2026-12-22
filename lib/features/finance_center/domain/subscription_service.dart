/// 订阅管理视图与统计：把原始订阅配置解释为「月均成本 / 下次续费 / 即将到期」。
library;

import 'package:youshu_app/core/utils/date_keys.dart';
import 'package:youshu_app/data/datasources/store.dart';

class SubscriptionView {
  final Map<String, dynamic> raw;
  SubscriptionView(this.raw);

  String get id => '${raw['id']}';
  String get name => '${raw['name'] ?? ''}';
  int get amountCents =>
      raw['amountCents'] is num ? (raw['amountCents'] as num).toInt() : 0;
  String get currency => '${raw['currency'] ?? 'CNY'}';
  String get cycle => '${raw['cycle'] ?? 'month'}';
  int get interval => (raw['interval'] is num && (raw['interval'] as num) >= 1)
      ? (raw['interval'] as num).toInt()
      : 1;
  int get cycleDays => raw['cycleDays'] is num ? (raw['cycleDays'] as num).toInt() : 0;
  String get accountId => '${raw['accountId'] ?? ''}';
  String get catId => '${raw['catId'] ?? ''}';
  String get status => '${raw['status'] ?? 'active'}';
  bool get active => status == 'active';
  bool get paused => status == 'paused';
  bool get cancelled => status == 'cancelled';
  bool get autoPost => raw['autoPost'] == true;
  int get remindDays => raw['remindDays'] is num ? (raw['remindDays'] as num).toInt() : 3;
  String get note => '${raw['note'] ?? ''}';

  DateTime? get nextDate {
    final d = DateTime.tryParse('${raw['nextDate'] ?? ''}');
    return d == null ? null : DateTime(d.year, d.month, d.day);
  }

  int get monthlyAverageCents =>
      SubscriptionService.monthlyAverageCents(amountCents, cycle,
          interval: interval, cycleDays: cycleDays);

  String get cycleLabel => SubscriptionService.cycleLabel(cycle, interval, cycleDays);

  int? daysUntil([DateTime? now]) {
    final n = nextDate;
    if (n == null) return null;
    final t = now ?? DateTime.now();
    final today = DateTime(t.year, t.month, t.day);
    return n.difference(today).inDays;
  }

  bool dueSoon([DateTime? now]) {
    if (!active) return false;
    final d = daysUntil(now);
    return d != null && d >= 0 && d <= remindDays;
  }

  bool overdue([DateTime? now]) {
    if (!active) return false;
    final d = daysUntil(now);
    return d != null && d < 0;
  }

  static String statusLabelOf(String s) {
    switch (s) {
      case 'paused':
        return '已暂停';
      case 'cancelled':
        return '已取消';
      case 'active':
      default:
        return '生效中';
    }
  }

  String get statusLabel => statusLabelOf(status);
}

class SubscriptionService {
  SubscriptionService._();

  /// 折算月均成本（分）：月 / 年 / 周 / 自定义天数，按 30.4375 天/月折算。
  static int monthlyAverageCents(
    int amountCents,
    String cycle, {
    int interval = 1,
    int cycleDays = 0,
  }) {
    final n = interval < 1 ? 1 : interval;
    if (amountCents <= 0) return 0;
    switch (cycle) {
      case 'year':
        return (amountCents / (12 * n)).round();
      case 'week':
        return (amountCents * 52 / (12 * n)).round();
      case 'custom':
        final days = cycleDays > 0 ? cycleDays : 30;
        return (amountCents * 30.4375 / (days * n)).round();
      case 'month':
      default:
        return (amountCents / n).round();
    }
  }

  static String cycleLabel(String cycle, int interval, int cycleDays) {
    final n = interval < 1 ? 1 : interval;
    switch (cycle) {
      case 'year':
        return n == 1 ? '每年' : '每 $n 年';
      case 'week':
        return n == 1 ? '每周' : '每 $n 周';
      case 'custom':
        final d = cycleDays > 0 ? cycleDays : 30;
        return n == 1 ? '每 $d 天' : '每 ${d * n} 天';
      case 'month':
      default:
        return n == 1 ? '每月' : '每 $n 个月';
    }
  }

  static List<SubscriptionView> list(
    Store store, {
    bool includeCancelled = true,
  }) {
    return [
      for (final s in store.subscriptions)
        if (includeCancelled || '${s['status'] ?? 'active'}' != 'cancelled')
          SubscriptionView(s)
    ];
  }

  /// 汇总：生效中订阅的月均成本 / 年度成本 / 数量。
  static ({int monthlyCents, int yearlyCents, int activeCount}) summary(
      List<SubscriptionView> list) {
    var m = 0;
    var c = 0;
    for (final s in list) {
      if (!s.active) continue;
      c++;
      m += s.monthlyAverageCents;
    }
    return (monthlyCents: m, yearlyCents: m * 12, activeCount: c);
  }

  /// 未来 [days] 天内将续费的生效中订阅（含已逾期未扣的，天数≤0）。
  static List<SubscriptionView> upcoming(
    Store store, {
    int days = 7,
    DateTime? now,
  }) {
    final result = <SubscriptionView>[];
    for (final s in list(store)) {
      if (!s.active) continue;
      final d = s.daysUntil(now);
      if (d == null) continue;
      if (d <= days) result.add(s);
    }
    result.sort((a, b) => (a.daysUntil(now) ?? 0).compareTo(b.daysUntil(now) ?? 0));
    return result;
  }

  /// 即将续费提醒文案。
  static String dueText(SubscriptionView s, {DateTime? now}) {
    final d = s.daysUntil(now);
    if (d == null) return '未设置续费日';
    if (d < 0) return '已逾期 ${-d} 天未扣款';
    if (d == 0) return '今天续费';
    return '$d 天后续费（${dateKey(s.nextDate!)}）';
  }
}