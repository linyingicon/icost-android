/// 智能财务报告：日报 / 月报 / 年报（全部来自真实账单与快照），支持 Markdown 导出。
library;

import 'package:youshu_app/core/utils/date_keys.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/domain/finance_stats.dart';

class FinancialReport {
  final String kind; // daily / monthly / yearly
  final String period; // yyyy-MM-dd / yyyy-MM / yyyy
  final String title;
  final double income;
  final double expense;
  final double balance;
  final double savingRate;
  final int recordCount;
  final List<CatAmount> topCategories;
  final double prevIncome;
  final double prevExpense;
  final double? netWorthEnd;
  final double? netWorthChange;
  final double? debtEnd;
  final double? debtChange;
  final List<String> highlights;
  final String summary;

  const FinancialReport({
    required this.kind,
    required this.period,
    required this.title,
    required this.income,
    required this.expense,
    required this.balance,
    required this.savingRate,
    required this.recordCount,
    required this.topCategories,
    required this.prevIncome,
    required this.prevExpense,
    required this.netWorthEnd,
    required this.netWorthChange,
    required this.debtEnd,
    required this.debtChange,
    required this.highlights,
    required this.summary,
  });

  static String kindLabel(String kind) {
    switch (kind) {
      case 'daily':
        return '日报';
      case 'yearly':
        return '年报';
      case 'monthly':
      default:
        return '月报';
    }
  }

  /// 环比变化（收入 / 支出）；上期无数据返回 null。
  double? get incomeChangePct =>
      prevIncome <= 0.004 ? null : (income - prevIncome) / prevIncome;
  double? get expenseChangePct =>
      prevExpense <= 0.004 ? null : (expense - prevExpense) / prevExpense;

  Map<String, dynamic> toData() => <String, dynamic>{
        'kind': kind,
        'period': period,
        'title': title,
        'income': income,
        'expense': expense,
        'balance': balance,
        'savingRate': savingRate,
        'recordCount': recordCount,
        'topCategories': [
          for (final c in topCategories)
            {'catId': c.catId, 'name': c.name, 'amount': c.amount, 'pct': c.pct}
        ],
        'prevIncome': prevIncome,
        'prevExpense': prevExpense,
        'netWorthEnd': netWorthEnd,
        'netWorthChange': netWorthChange,
        'debtEnd': debtEnd,
        'debtChange': debtChange,
        'highlights': highlights,
        'summary': summary,
      };
}

class FinancialReportService {
  FinancialReportService._();

  static double _snapshotAt(Map<String, dynamic> daily, String lastKey,
      {bool onOrBefore = true}) {
    if (daily.isEmpty) return double.nan;
    final keys = daily.keys.toList()..sort();
    String? hit;
    for (final k in keys) {
      if (onOrBefore ? k.compareTo(lastKey) <= 0 : k.compareTo(lastKey) < 0) {
        hit = k;
      }
    }
    if (hit == null) return double.nan;
    final v = daily[hit];
    return v is num ? v.toDouble() : double.nan;
  }

  static FinancialReport daily(Store store, DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    final key = dateKey(d);
    final recs = store.records
        .where((r) => r.date.length >= 10 && r.date.substring(0, 10) == key)
        .toList();
    final s = store.summaryOf(recs);
    final prevDay = DateTime(d.year, d.month, d.day - 1);
    final prevKey = dateKey(prevDay);
    final prevRecs = store.records
        .where((r) =>
            r.date.length >= 10 && r.date.substring(0, 10) == prevKey)
        .toList();
    final ps = store.summaryOf(prevRecs);
    final cats = FinanceStats.categoryExpense(store, recs);
    final netDaily = store.state.settings.netDaily;
    final debtDaily = store.debtDaily;
    final netEnd = _snapshotAt(netDaily, key);
    final netPrev = _snapshotAt(netDaily, key, onOrBefore: false);
    final debtEnd = _snapshotAt(debtDaily, key);
    final debtPrev = _snapshotAt(debtDaily, key, onOrBefore: false);

    final highlights = <String>[];
    if (recs.isNotEmpty) {
      highlights.add('当天共记 ${recs.length} 笔（统计口径内 ${store.statRecords(recs).length} 笔）');
    }
    if (cats.isNotEmpty) {
      highlights.add(
          '最大支出分类：${cats.first.name} ${FinanceStats.money(cats.first.amount)}（占 ${(cats.first.pct * 100).toStringAsFixed(1)}%）');
    }
    final rate = s.income > 0.004 ? (s.income - s.expense) / s.income : 0.0;
    final summary = recs.isEmpty
        ? '$key 没有记账记录。'
        : '$key 收入 ${FinanceStats.money(s.income)}，支出 ${FinanceStats.money(s.expense)}，'
            '结余 ${FinanceStats.money(s.balance)}'
            '${s.income > 0.004 ? '，储蓄率 ${(rate * 100).toStringAsFixed(1)}%' : ''}。';
    return FinancialReport(
      kind: 'daily',
      period: key,
      title: '$key 日报',
      income: s.income,
      expense: s.expense,
      balance: s.balance,
      savingRate: rate,
      recordCount: recs.length,
      topCategories: cats,
      prevIncome: ps.income,
      prevExpense: ps.expense,
      netWorthEnd: netEnd.isNaN ? null : round2(netEnd),
      netWorthChange: (netEnd.isNaN || netPrev.isNaN)
          ? null
          : round2(netEnd - netPrev),
      debtEnd: debtEnd.isNaN ? null : round2(debtEnd),
      debtChange: (debtEnd.isNaN || debtPrev.isNaN)
          ? null
          : round2(debtEnd - debtPrev),
      highlights: highlights,
      summary: summary,
    );
  }

  static FinancialReport monthly(Store store, String ym) {
    final recs = store.records.where((r) => r.monthKey == ym).toList();
    final s = store.summaryOf(recs);
    final prevYm = shiftYm(ym, -1);
    final prevRecs = store.records.where((r) => r.monthKey == prevYm).toList();
    final ps = store.summaryOf(prevRecs);
    final cats = FinanceStats.categoryExpense(store, recs);
    final netDaily = store.state.settings.netDaily;
    final debtDaily = store.debtDaily;
    final netEnd = _snapshotAt(netDaily, '$ym-31');
    final netPrev = _snapshotAt(netDaily, '$ym-01', onOrBefore: false);
    final debtEnd = _snapshotAt(debtDaily, '$ym-31');
    final debtPrev = _snapshotAt(debtDaily, '$ym-01', onOrBefore: false);

    final highlights = <String>[];
    if (cats.isNotEmpty) {
      highlights.add(
          '支出最多：${cats.first.name} ${FinanceStats.money(cats.first.amount)}（占 ${(cats.first.pct * 100).toStringAsFixed(1)}%）');
      if (cats.length >= 2) {
        highlights.add(
            '第二：${cats[1].name} ${FinanceStats.money(cats[1].amount)}（${(cats[1].pct * 100).toStringAsFixed(1)}%）');
      }
    }
    var maxExp = 0.0;
    String maxNote = '';
    for (final r in store.statRecords(recs)) {
      if (r.type != 'expense') continue;
      final a = store.statBaseOf(r);
      if (a > maxExp) {
        maxExp = a;
        maxNote = r.note;
      }
    }
    if (maxExp > 0) {
      highlights.add(
          '单笔最大支出 ${FinanceStats.money(maxExp)}${maxNote.isEmpty ? '' : '（$maxNote）'}');
    }
    if (ps.expense > 0.004) {
      final pct = (s.expense - ps.expense) / ps.expense * 100;
      highlights.add(
          '支出较上月${pct >= 0 ? '增加' : '减少'} ${pct.abs().toStringAsFixed(1)}%（上月 ${FinanceStats.money(ps.expense)}）');
    }
    final rate = s.income > 0.004 ? (s.income - s.expense) / s.income : 0.0;
    final summary = '$ym 收入 ${FinanceStats.money(s.income)}，支出 ${FinanceStats.money(s.expense)}，'
        '结余 ${FinanceStats.money(s.balance)}'
        '${s.income > 0.004 ? '，储蓄率 ${(rate * 100).toStringAsFixed(1)}%' : ''}。';
    return FinancialReport(
      kind: 'monthly',
      period: ym,
      title: '$ym 月报',
      income: s.income,
      expense: s.expense,
      balance: s.balance,
      savingRate: rate,
      recordCount: recs.length,
      topCategories: cats,
      prevIncome: ps.income,
      prevExpense: ps.expense,
      netWorthEnd: netEnd.isNaN ? null : round2(netEnd),
      netWorthChange: (netEnd.isNaN || netPrev.isNaN)
          ? null
          : round2(netEnd - netPrev),
      debtEnd: debtEnd.isNaN ? null : round2(debtEnd),
      debtChange: (debtEnd.isNaN || debtPrev.isNaN)
          ? null
          : round2(debtEnd - debtPrev),
      highlights: highlights,
      summary: summary,
    );
  }

  static FinancialReport yearly(Store store, int year) {
    final prefix = '$year-';
    final recs = store.records
        .where((r) => r.monthKey.startsWith(prefix))
        .toList();
    final s = store.summaryOf(recs);
    final prevRecs = store.records
        .where((r) => r.monthKey.startsWith('${year - 1}-'))
        .toList();
    final ps = store.summaryOf(prevRecs);
    final cats = FinanceStats.categoryExpense(store, recs);
    final netDaily = store.state.settings.netDaily;
    final debtDaily = store.debtDaily;
    final netEnd = _snapshotAt(netDaily, '$year-12-31');
    final netPrev = _snapshotAt(netDaily, '$year-01-01', onOrBefore: false);
    final debtEnd = _snapshotAt(debtDaily, '$year-12-31');
    final debtPrev = _snapshotAt(debtDaily, '$year-01-01', onOrBefore: false);

    final highlights = <String>[];
    final monthlyStats = <String, MonthStat>{
      for (var m = 1; m <= 12; m++)
        '$year-${pad2(m)}': FinanceStats.monthStat(store, '$year-${pad2(m)}')
    };
    var deficitMonths = 0;
    var maxExpMonth = '';
    var maxExpVal = 0.0;
    var maxIncMonth = '';
    var maxIncVal = 0.0;
    monthlyStats.forEach((ym, st) {
      if (!st.hasData) return;
      if (st.expense > st.income + 0.004) deficitMonths++;
      if (st.expense > maxExpVal) {
        maxExpVal = st.expense;
        maxExpMonth = ym;
      }
      if (st.income > maxIncVal) {
        maxIncVal = st.income;
        maxIncMonth = ym;
      }
    });
    if (maxExpMonth.isNotEmpty) {
      highlights.add('支出最高月份：$maxExpMonth（${FinanceStats.money(maxExpVal)}）');
    }
    if (maxIncMonth.isNotEmpty) {
      highlights.add('收入最高月份：$maxIncMonth（${FinanceStats.money(maxIncVal)}）');
    }
    highlights.add('全年有 $deficitMonths 个月支出大于收入');
    if (cats.isNotEmpty) {
      highlights.add(
          '全年最大支出分类：${cats.first.name} ${FinanceStats.money(cats.first.amount)}（占 ${(cats.first.pct * 100).toStringAsFixed(1)}%）');
    }
    final rate = s.income > 0.004 ? (s.income - s.expense) / s.income : 0.0;
    final summary = '$year 年收入 ${FinanceStats.money(s.income)}，支出 ${FinanceStats.money(s.expense)}，'
        '结余 ${FinanceStats.money(s.balance)}'
        '${s.income > 0.004 ? '，年储蓄率 ${(rate * 100).toStringAsFixed(1)}%' : ''}。';
    return FinancialReport(
      kind: 'yearly',
      period: '$year',
      title: '$year 年报',
      income: s.income,
      expense: s.expense,
      balance: s.balance,
      savingRate: rate,
      recordCount: recs.length,
      topCategories: cats,
      prevIncome: ps.income,
      prevExpense: ps.expense,
      netWorthEnd: netEnd.isNaN ? null : round2(netEnd),
      netWorthChange: (netEnd.isNaN || netPrev.isNaN)
          ? null
          : round2(netEnd - netPrev),
      debtEnd: debtEnd.isNaN ? null : round2(debtEnd),
      debtChange: (debtEnd.isNaN || debtPrev.isNaN)
          ? null
          : round2(debtEnd - debtPrev),
      highlights: highlights,
      summary: summary,
    );
  }

  static FinancialReport build(
    Store store, {
    required String kind,
    required String period,
  }) {
    if (kind == 'daily') {
      final d = DateTime.tryParse(period) ?? DateTime.now();
      return daily(store, d);
    }
    if (kind == 'yearly') {
      final y = int.tryParse(period) ?? DateTime.now().year;
      return yearly(store, y);
    }
    return monthly(store, period);
  }

  /// 生成 Markdown 文本（用于导出 .md / 分享）。
  static String toMarkdown(FinancialReport r) {
    final b = StringBuffer();
    b.writeln('# ${r.title}');
    b.writeln();
    b.writeln(r.summary);
    b.writeln();
    b.writeln('| 指标 | 数值 |');
    b.writeln('| --- | --- |');
    b.writeln('| 收入 | ${FinanceStats.money(r.income)} |');
    b.writeln('| 支出 | ${FinanceStats.money(r.expense)} |');
    b.writeln('| 结余 | ${FinanceStats.money(r.balance)} |');
    if (r.income > 0.004) {
      b.writeln('| 储蓄率 | ${(r.savingRate * 100).toStringAsFixed(1)}% |');
    }
    b.writeln('| 记账笔数 | ${r.recordCount} |');
    if (r.prevIncome > 0.004 || r.prevExpense > 0.004) {
      final ip = r.incomeChangePct;
      final ep = r.expenseChangePct;
      b.writeln(
          '| 收入环比 | ${ip == null ? '—' : '${(ip * 100).toStringAsFixed(1)}%'} |');
      b.writeln(
          '| 支出环比 | ${ep == null ? '—' : '${(ep * 100).toStringAsFixed(1)}%'} |');
    }
    if (r.netWorthEnd != null) b.writeln('| 期末净资产 | ${FinanceStats.money(r.netWorthEnd!)} |');
    if (r.netWorthChange != null) {
      b.writeln('| 净资产变化 | ${r.netWorthChange! >= 0 ? '+' : ''}${FinanceStats.money(r.netWorthChange!)} |');
    }
    if (r.debtChange != null) {
      b.writeln('| 总负债变化 | ${r.debtChange! >= 0 ? '+' : ''}${FinanceStats.money(r.debtChange!)} |');
    }
    b.writeln();
    if (r.topCategories.isNotEmpty) {
      b.writeln('## 支出分类排行');
      b.writeln();
      b.writeln('| 分类 | 金额 | 占比 |');
      b.writeln('| --- | --- | --- |');
      for (final c in r.topCategories.take(10)) {
        b.writeln(
            '| ${c.name} | ${c.amount.toStringAsFixed(2)} | ${(c.pct * 100).toStringAsFixed(1)}% |');
      }
      b.writeln();
    }
    if (r.highlights.isNotEmpty) {
      b.writeln('## 要点');
      b.writeln();
      for (final h in r.highlights) {
        b.writeln('- $h');
      }
      b.writeln();
    }
    b.writeln('> 数据来自「有数」本地账本真实记录；报告为统计口径，不构成投资建议。');
    return b.toString();
  }

  /// 生成安全文件名：youshu_report_daily_2026-12-21.md
  static String fileNameOf(FinancialReport r) =>
      'youshu_report_${r.kind}_${r.period}.md';

  /// 保存当前报告到 store.financialReports（同 kind+period 覆盖）。
  static Map<String, dynamic> save(Store store, FinancialReport r) {
    return store.saveFinancialReport(<String, dynamic>{
      'kind': r.kind,
      'period': r.period,
      'title': r.title,
      'summary': r.summary,
      'data': r.toData(),
      'markdown': toMarkdown(r),
    });
  }
}