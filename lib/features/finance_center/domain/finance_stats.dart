/// 财务分析共用统计口径（AI 顾问 / 健康分 / 财务报告 / 异常检测共用）。
library;

import 'package:youshu_app/core/utils/date_keys.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

class MonthStat {
  final double income;
  final double expense;
  const MonthStat(this.income, this.expense);

  double get balance => round2(income - expense);
  double get savingsRate => income > 0 ? (income - expense) / income : 0;
  bool get hasData => income > 0 || expense > 0;
}

class CatAmount {
  final String catId;
  final String name;
  final double amount;
  final double pct;
  const CatAmount(this.catId, this.name, this.amount, this.pct);
}

class FinanceStats {
  FinanceStats._();

  static MonthStat monthStat(Store store, String ym) {
    final recs = store.records.where((r) => r.monthKey == ym).toList();
    final s = store.summaryOf(recs);
    return MonthStat(s.income, s.expense);
  }

  /// 最近 [n] 个完整月（不含当前月），从旧到新。
  static List<String> lastCompleteMonths(DateTime now, int n) {
    final out = <String>[];
    for (var i = n; i >= 1; i--) {
      out.add(monthKeyOf(DateTime(now.year, now.month - i, 1)));
    }
    return out;
  }

  /// 含当前月在内、往前共 [n] 个月，从旧到新。
  static List<String> recentMonths(DateTime now, int n) {
    final out = <String>[];
    for (var i = n - 1; i >= 0; i--) {
      out.add(monthKeyOf(DateTime(now.year, now.month - i, 1)));
    }
    return out;
  }

  /// 某个日期区间（含端点，'yyyy-MM-dd' 比较）的统计。
  static MonthStat rangeStat(Store store, String fromKey, String toKey) {
    final recs = store.records.where((r) {
      final d = r.date.length >= 10 ? r.date.substring(0, 10) : r.date;
      return d.compareTo(fromKey) >= 0 && d.compareTo(toKey) <= 0;
    }).toList();
    final s = store.summaryOf(recs);
    return MonthStat(s.income, s.expense);
  }

  /// 分类支出排行（一级分类合并；只统计统计口径内的支出，优惠不计入）。
  static List<CatAmount> categoryExpense(Store store, Iterable<Record> recs) {
    final sums = <String, double>{};
    var total = 0.0;
    for (final r in store.statRecords(recs.toList())) {
      if (r.type != 'expense' || r.isDiscount) continue;
      final amt = store.statBaseOf(r);
      if (amt <= 0) continue;
      final cat = store.state.categoryById[r.catId];
      var topId = r.catId;
      if (cat != null && cat.parentId != null && cat.parentId!.isNotEmpty) {
        topId = cat.parentId!;
      }
      sums[topId] = (sums[topId] ?? 0) + amt;
      total += amt;
    }
    final list = <CatAmount>[];
    sums.forEach((id, amt) {
      list.add(CatAmount(
        id,
        categoryName(store, id),
        round2(amt),
        total > 0 ? amt / total : 0,
      ));
    });
    list.sort((a, b) => b.amount.compareTo(a.amount));
    return list;
  }

  static String categoryName(Store store, String id) {
    final c = store.state.categoryById[id];
    if (c != null && c.name.trim().isNotEmpty) return c.name;
    return id.isEmpty ? '未分类' : id;
  }

  /// 最近 [months] 个完整月的平均月支出；如果这些月都没有数据，则回退到含
  /// 当前月在内的最近 3 个月（避免新用户全部为 0）。
  static double avgMonthlyExpense(Store store, {DateTime? now, int months = 3}) {
    final n = now ?? DateTime.now();
    final keys = lastCompleteMonths(n, months);
    var sum = 0.0;
    var hasAny = false;
    for (final k in keys) {
      final s = monthStat(store, k);
      if (s.hasData) hasAny = true;
      sum += s.expense;
    }
    if (!hasAny) {
      final recent = recentMonths(n, months);
      sum = 0;
      for (final k in recent) {
        sum += monthStat(store, k).expense;
      }
    }
    return round2(sum / months);
  }

  static double avgMonthlyIncome(Store store, {DateTime? now, int months = 3}) {
    final n = now ?? DateTime.now();
    final keys = lastCompleteMonths(n, months);
    var sum = 0.0;
    var hasAny = false;
    for (final k in keys) {
      final s = monthStat(store, k);
      if (s.hasData) hasAny = true;
      sum += s.income;
    }
    if (!hasAny) {
      final recent = recentMonths(n, months);
      sum = 0;
      for (final k in recent) {
        sum += monthStat(store, k).income;
      }
    }
    return round2(sum / months);
  }

  /// 应急金可覆盖月数 = 流动资产 / 近 3 个月平均月支出（无支出返回 null）。
  static double? emergencyRunwayMonths(Store store, {DateTime? now}) {
    final avg = avgMonthlyExpense(store, now: now);
    if (avg <= 0.004) return null;
    final liquid = store.liquidTotal();
    return round2((liquid / avg) * 10) / 10;
  }

  /// 近 [months] 个月月收入的变异系数（标准差 / 均值），收入为 0 的月也计入。
  static double? incomeCv(Store store, {DateTime? now, int months = 6}) {
    final n = now ?? DateTime.now();
    final keys = lastCompleteMonths(n, months);
    final vals = [for (final k in keys) monthStat(store, k).income];
    final mean = vals.reduce((a, b) => a + b) / vals.length;
    if (mean <= 0.004) return null;
    var sq = 0.0;
    for (final v in vals) {
      sq += (v - mean) * (v - mean);
    }
    final sd = _sqrt(sq / vals.length);
    return sd / mean;
  }

  static double _sqrt(double x) {
    if (x <= 0) return 0;
    var g = x;
    for (var i = 0; i < 24; i++) {
      g = 0.5 * (g + x / g);
    }
    return g;
  }

  static String money(double v) => '¥${v.toStringAsFixed(2)}';

  static String pct(double r) => '${(r * 100).toStringAsFixed(1)}%';

  static int toCents(num yuan) => Money.fromYuan(yuan).cents;
}

/// 月份加减：'yyyy-MM' + delta 个月。
String shiftYm(String ym, int delta) {
  final parts = ym.split('-');
  final y = int.tryParse(parts[0]) ?? 2000;
  final m = int.tryParse(parts.length > 1 ? parts[1] : '1') ?? 1;
  return monthKeyOf(DateTime(y, m + delta, 1));
}