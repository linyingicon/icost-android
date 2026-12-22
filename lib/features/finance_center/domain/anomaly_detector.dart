/// 消费异常检测：大额消费 / 短时间重复扣款 / 周期性支出突增 / 分类支出异常。
///
/// 全部基于真实账单与用户可配置的阈值计算，并给出触发原因与关联账单；
/// 用户可把某条标记为「正常」或「确认异常」（存 settings.anomalyMarks）。
library;

import 'package:youshu_app/core/utils/date_keys.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/domain/finance_stats.dart';

enum AnomalyType { large, duplicate, periodicIncrease, categorySpike }

class AnomalyFinding {
  final String key;
  final AnomalyType type;
  final String title;
  final String reason;
  final double amount;
  final String date;
  final List<String> recordIds;
  final String level; // high / medium
  final String? mark; // normal / abnormal / null

  const AnomalyFinding({
    required this.key,
    required this.type,
    required this.title,
    required this.reason,
    required this.amount,
    required this.date,
    required this.recordIds,
    required this.level,
    this.mark,
  });

  bool get markedNormal => mark == 'normal';
  bool get markedAbnormal => mark == 'abnormal';
}

class AnomalyDetector {
  AnomalyDetector._();

  static String typeLabel(AnomalyType t) {
    switch (t) {
      case AnomalyType.large:
        return '大额消费';
      case AnomalyType.duplicate:
        return '疑似重复消费';
      case AnomalyType.periodicIncrease:
        return '周期支出上涨';
      case AnomalyType.categorySpike:
        return '分类支出异常';
    }
  }

  static double _cfg(Store store, String key, double fallback) {
    final v = store.anomalyConfig[key];
    if (v is num) return v.toDouble();
    final p = num.tryParse('$v');
    return p?.toDouble() ?? fallback;
  }

  static DateTime? _recordDay(Record r) {
    final s = r.date.length >= 10 ? r.date.substring(0, 10) : r.date;
    return DateTime.tryParse(s);
  }

  static List<AnomalyFinding> detect(Store store, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final windowStart = DateTime(today.year, today.month, today.day - 90);
    final statRecs = store.statRecords(store.records);
    final findings = <AnomalyFinding>[];

    // ---------- 1) 大额消费 ----------
    final largeThreshold = _cfg(store, 'largeAmountYuan', 1000);
    if (largeThreshold > 0) {
      for (final r in statRecs) {
        if (r.type != 'expense' || r.isDiscount) continue;
        final day = _recordDay(r);
        if (day == null || day.isBefore(windowStart) || day.isAfter(today)) continue;
        final amt = store.statBaseOf(r);
        if (amt + 0.004 < largeThreshold) continue;
        final catName = FinanceStats.categoryName(store, r.catId);
        findings.add(AnomalyFinding(
          key: 'large:${r.id}',
          type: AnomalyType.large,
          title: '大额支出 · ${r.note.isEmpty ? catName : r.note}',
          reason:
              '金额 ${FinanceStats.money(amt)} 超过大额阈值 ${FinanceStats.money(largeThreshold)}'
              '（${dateKey(day)}，分类：$catName）',
          amount: amt,
          date: dateKey(day),
          recordIds: [r.id],
          level: amt >= largeThreshold * 2 ? 'high' : 'medium',
          mark: store.anomalyMarkOf('large:${r.id}'),
        ));
      }
    }

    // ---------- 2) 短时间重复扣款（同账户 + 同金额 + 时间窗内） ----------
    final windowHours = _cfg(store, 'duplicateWindowHours', 48).round();
    final dupMin = _cfg(store, 'duplicateMinYuan', 20);
    if (windowHours > 0) {
      final byKey = <String, List<Record>>{};
      for (final r in statRecs) {
        if (r.type != 'expense' || r.isDiscount) continue;
        final day = _recordDay(r);
        if (day == null || day.isBefore(windowStart) || day.isAfter(today)) continue;
        final amt = store.statBaseOf(r);
        if (amt + 0.004 < dupMin) continue;
        final cents = Money.fromYuan(amt).cents;
        final accKey = r.accountId.isEmpty ? '-' : r.accountId;
        byKey.putIfAbsent('$accKey|$cents', () => <Record>[]).add(r);
      }
      byKey.forEach((k, list) {
        if (list.length < 2) return;
        list.sort((a, b) => a.date.compareTo(b.date));
        // 以时间窗分簇：相邻两笔间隔 ≤ windowHours 的归为一簇
        var cluster = <Record>[list.first];
        void flush() {
          if (cluster.length < 2) return;
          final first = cluster.first;
          final last = cluster.last;
          final amt = store.statBaseOf(first);
          final d0 = _recordDay(first)!;
          final d1 = _recordDay(last)!;
          final hours = d1.difference(d0).inHours;
          final acc = store.account(first.accountId);
          final accName = acc?.name ?? '未知账户';
          final key = 'dup:${first.id}:${last.id}';
          findings.add(AnomalyFinding(
            key: key,
            type: AnomalyType.duplicate,
            title: '疑似重复扣款 · ${first.note.isEmpty ? FinanceStats.categoryName(store, first.catId) : first.note}',
            reason:
                '账户「$accName」在 ${hours < 1 ? '1 小时内' : '$hours 小时内'}出现 ${cluster.length} 笔'
                '同为 ${FinanceStats.money(amt)} 的支出（${dateKey(d0)} 至 ${dateKey(d1)}），'
                '请核对是否重复记账或商户重复扣款',
            amount: amt * cluster.length,
            date: dateKey(d1),
            recordIds: [for (final r in cluster) r.id],
            level: 'high',
            mark: store.anomalyMarkOf(key),
          ));
        }

        for (final r in list.skip(1)) {
          final prev = cluster.last;
          final gap = r.date.compareTo(prev.date);
          // 日期字符串格式一致（yyyy-MM-ddTHH:mm），可按分钟差比较
          final gapMinutes = _minutesBetween(prev, r);
          if (gap >= 0 && gapMinutes <= windowHours * 60) {
            cluster.add(r);
          } else {
            flush();
            cluster = <Record>[r];
          }
        }
        flush();
      });
    }

    // ---------- 3) 周期性支出突增（同备注/同商户的最近一笔 vs 之前均值） ----------
    final incPct = _cfg(store, 'periodicIncreasePct', 20);
    final histStart = DateTime(today.year, today.month, today.day - 180);
    final byNote = <String, List<Record>>{};
    for (final r in statRecs) {
      if (r.type != 'expense' || r.isDiscount) continue;
      final note = r.note.trim().toLowerCase();
      if (note.length < 2) continue;
      final day = _recordDay(r);
      if (day == null || day.isBefore(histStart) || day.isAfter(today)) continue;
      byNote.putIfAbsent(note, () => <Record>[]).add(r);
    }
    byNote.forEach((note, list) {
      if (list.length < 3) return;
      list.sort((a, b) => a.date.compareTo(b.date));
      final latest = list.last;
      final prev = list.sublist(0, list.length - 1);
      // 至少 2 笔历史且跨月出现才视为「周期性」
      final months = <String>{for (final r in prev) r.monthKey};
      if (months.length < 2) return;
      final prevAvg = prev.fold(0.0, (s, r) => s + store.statBaseOf(r)) / prev.length;
      final cur = store.statBaseOf(latest);
      if (prevAvg <= 0.004) return;
      final pct = (cur - prevAvg) / prevAvg * 100;
      if (pct + 0.001 < incPct || cur - prevAvg < 1) return;
      final key = 'inc:${latest.id}';
      final latestDay = _recordDay(latest);
      findings.add(AnomalyFinding(
        key: key,
        type: AnomalyType.periodicIncrease,
        title: '周期支出上涨 · ${latest.note.isEmpty ? '未命名账单' : latest.note}',
        reason:
            '最近一笔 ${FinanceStats.money(cur)} 比之前 ${prev.length} 笔均价 '
            '${FinanceStats.money(prevAvg)} 上涨 ${pct.toStringAsFixed(1)}%'
            '（超过 ${incPct.toStringAsFixed(0)}% 阈值）',
        amount: cur - prevAvg,
        date: latestDay == null ? latest.date : dateKey(latestDay),
        recordIds: [for (final r in prev) r.id, latest.id],
        level: pct >= incPct * 2 ? 'high' : 'medium',
        mark: store.anomalyMarkOf(key),
      ));
    });

    // ---------- 4) 分类支出异常（本月 vs 前 3 个完整月均值） ----------
    final catPct = _cfg(store, 'categoryIncreasePct', 50);
    final currentYm = monthKeyOf(today);
    final curRecs = store.records.where((r) => r.monthKey == currentYm).toList();
    final curCats = FinanceStats.categoryExpense(store, curRecs);
    final prevYm = FinanceStats.lastCompleteMonths(today, 3);
    // 前 3 个月各分类支出
    final prevSums = <String, double>{};
    for (final ym in prevYm) {
      final recs = store.records.where((r) => r.monthKey == ym).toList();
      for (final c in FinanceStats.categoryExpense(store, recs)) {
        prevSums[c.catId] = (prevSums[c.catId] ?? 0) + c.amount;
      }
    }
    for (final c in curCats) {
      final prevAvg = (prevSums[c.catId] ?? 0) / 3;
      if (prevAvg <= 0.004) continue;
      final pct = (c.amount - prevAvg) / prevAvg * 100;
      if (pct + 0.001 < catPct || c.amount - prevAvg < 50) continue;
      final key = 'cat:$currentYm:${c.catId}';
      final catRecs = curRecs.where((r) {
        if (r.type != 'expense') return false;
        final cat = store.state.categoryById[r.catId];
        final top = (cat?.parentId ?? '').isNotEmpty ? cat!.parentId! : r.catId;
        return top == c.catId;
      }).toList();
      findings.add(AnomalyFinding(
        key: key,
        type: AnomalyType.categorySpike,
        title: '分类支出异常 · ${c.name}',
        reason:
            '$currentYm 的「${c.name}」支出 ${FinanceStats.money(c.amount)}，比前 3 个月均值 '
            '${FinanceStats.money(prevAvg)} 上涨 ${pct.toStringAsFixed(1)}%'
            '（超过 ${catPct.toStringAsFixed(0)}% 阈值，多出 ${FinanceStats.money(c.amount - prevAvg)}）',
        amount: c.amount - prevAvg,
        date: dateKey(today),
        recordIds: [for (final r in catRecs) r.id],
        level: 'medium',
        mark: store.anomalyMarkOf(key),
      ));
    }

    findings.sort((a, b) {
      final c = b.date.compareTo(a.date);
      if (c != 0) return c;
      return b.amount.compareTo(a.amount);
    });
    return findings;
  }

  static int _minutesBetween(Record a, Record b) {
    DateTime? parse(String s) {
      if (s.length >= 16) {
        return DateTime.tryParse('${s.substring(0, 10)}T${s.substring(11, 16)}');
      }
      return DateTime.tryParse(s.length >= 10 ? s.substring(0, 10) : s);
    }

    final da = parse(a.date);
    final db = parse(b.date);
    if (da == null || db == null) return 0;
    return db.difference(da).inMinutes.abs();
  }
}