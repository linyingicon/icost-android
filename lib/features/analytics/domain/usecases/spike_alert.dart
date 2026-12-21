import 'package:youshu_app/data/datasources/store.dart';

/// 消费异常预警：某分类本月支出显著高于其历史月均水平时，给出一条提醒。
///
/// 设计要点（尽量不误报）：
/// - 只比较「有支出的分类」，且该分类过去 3 个月里至少 2 个月有支出（样本足够）；
/// - 历史月均低于 [minAverage] 的分类跳过（小额波动没有意义）；
/// - 金额统一折算到基础币种后比较，避免汇率干扰；
/// - 沿用 store.statRecords 口径，排除「不计收支」与已抵消的退款。
class SpikeAlert {
  final String catId;
  final String catName;
  final double current; // 本月该分类支出（基础币种）
  final double average; // 历史月均支出
  final double ratio; // current / average

  const SpikeAlert({
    required this.catId,
    required this.catName,
    required this.current,
    required this.average,
    required this.ratio,
  });

  /// 超出百分比，如 0.62 表示超出 62%
  double get excess => ratio - 1;
}

/// 消费异常检测（纯函数，方便单元测试）。
///
/// [month] 为 'yyyy-MM'。[threshold] 默认 0.5，即超出历史月均 50% 才算异常。
/// [lookback] 回溯月数，默认 3。[minAverage] 历史月均下限，默认 100。
class SpikeDetector {
  static List<SpikeAlert> detect(
    Store store, {
    required String month,
    double threshold = 0.5,
    int lookback = 3,
    double minAverage = 100,
  }) {
    final current = _categoryExpense(store, month);
    if (current.isEmpty) return const [];

    // 回溯历史各月的分类支出
    final history = <Map<String, double>>[];
    for (var i = 1; i <= lookback; i++) {
      history.add(_categoryExpense(store, shiftMonth(month, -i)));
    }

    final result = <SpikeAlert>[];
    for (final entry in current.entries) {
      final catId = entry.key;
      final cur = entry.value;
      // 历史里该分类有支出的月份数（0 值月份不视为有效样本）
      final values = <double>[];
      for (final h in history) {
        final v = h[catId] ?? 0.0;
        if (v > 0) values.add(v);
      }
      if (values.length < 2) continue; // 样本不足，不判断
      final avg = values.reduce((a, b) => a + b) / values.length;
      if (avg < minAverage) continue;
      if (cur <= avg * (1 + threshold)) continue;
      final name = store.category(catId)?.name ?? '未分类';
      result.add(SpikeAlert(
        catId: catId,
        catName: name,
        current: cur,
        average: avg,
        ratio: cur / avg,
      ));
    }
    // 超出比例高的排前面
    result.sort((a, b) => b.ratio.compareTo(a.ratio));
    return result;
  }

  /// 某月各分类的支出合计（基础币种），只统计支出类型。
  static Map<String, double> _categoryExpense(Store store, String month) {
    final recs = store.statRecords(store.recordsForMonth(month));
    final out = <String, double>{};
    for (final r in recs) {
      if (r.type != 'expense' || r.catId.isEmpty) continue;
      final v = store.toBase(r.amount, r.currency);
      out[r.catId] = (out[r.catId] ?? 0) + v;
    }
    return out;
  }

  /// 把 'yyyy-MM' 往前/往后推 n 个月。
  static String shiftMonth(String month, int n) {
    final p = month.split('-');
    if (p.length != 2) return month;
    final y = int.tryParse(p[0]) ?? 2000;
    final m = int.tryParse(p[1]) ?? 1;
    final d = DateTime(y, m + n, 1);
    return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';
  }
}
