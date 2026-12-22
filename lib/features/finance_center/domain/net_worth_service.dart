/// 净资产中心领域服务：真实账户汇总 + 构成分析 + 日 / 月 / 年趋势与变化。
///
/// 口径说明：
/// - 账户资产 / 账户负债 与 `store.accountTotals()` 完全同源（含权益券包成本）；
/// - 债务中心独立登记的贷款 / 借款（详见 DebtService）计入总负债与净资产，
///   已关联信用卡 / 应付账户的债务不重复计入；
/// - 历史曲线来自 `settings.netDaily`（每日净资产快照）与 `debtDaily` /
///   `standaloneDebtDaily`（债务快照），缺失快照时不做假点，只展示真实存在的日期。
library;
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/datasources/store.dart';

class NetWorthItem {
  final String key;
  final String label;
  final double amount;
  final double pct;
  const NetWorthItem({
    required this.key,
    required this.label,
    required this.amount,
    required this.pct,
  });
}

class NetWorthPoint {
  final String date; // yyyy-MM-dd
  final double value;
  const NetWorthPoint(this.date, this.value);
  DateTime get day => DateTime.parse(date);
}

class NetWorthReport {
  final double totalAssets;
  final double totalLiabilities;
  final double netWorth;
  final double accountAssets;
  final double accountLiabilities;
  final double standaloneDebt;
  final List<NetWorthItem> assetItems;
  final List<NetWorthItem> liabilityItems;
  final List<NetWorthPoint> series; // 升序
  final double? dayChange;
  final double? monthChange;
  final double? yearChange;

  const NetWorthReport({
    required this.totalAssets,
    required this.totalLiabilities,
    required this.netWorth,
    required this.accountAssets,
    required this.accountLiabilities,
    required this.standaloneDebt,
    required this.assetItems,
    required this.liabilityItems,
    required this.series,
    this.dayChange,
    this.monthChange,
    this.yearChange,
  });

  double? get monthChangePct {
    if (monthChange == null) return null;
    final base = netWorth - monthChange!;
    if (base.abs() < 0.005) return null;
    return monthChange! / base;
  }

  double? get yearChangePct {
    if (yearChange == null) return null;
    final base = netWorth - yearChange!;
    if (base.abs() < 0.005) return null;
    return yearChange! / base;
  }
}

class NetWorthService {
  NetWorthService._();

  static String _assetKey(dynamic a) {
    final kind = '${a.raw['assetKind'] ?? ''}';
    if (kind == 'fixed' || kind == 'auto') return 'fixed';
    switch ('${a.type}') {
      case 'fund':
        return 'cash';
      case 'invest':
        return 'invest';
      case 'receivable':
        return 'receivable';
      default:
        return 'other';
    }
  }

  static const Map<String, String> _assetLabels = {
    'cash': '现金与储蓄',
    'invest': '投资理财',
    'receivable': '应收款',
    'fixed': '固定资产',
    'other': '其他资产',
    'benefit': '权益 / 券包',
  };

  static const Map<String, String> _liabilityLabels = {
    'credit': '信用卡欠款',
    'payable': '应付 / 待付',
    'loan': '贷款（债务中心）',
    'borrow': '借款（债务中心）',
    'other': '其他负债',
  };

  static double _num(dynamic v) {
    if (v is num) return v.isFinite ? v.toDouble() : 0;
    return num.tryParse('$v')?.toDouble() ?? 0;
  }

  static NetWorthReport build(Store store, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final totals = store.accountTotals();
    final standalone = store.standaloneDebtCents() / 100.0;
    final totalLiabilities = round2(totals.debts + standalone);
    final netWorth = round2(totals.assets - totalLiabilities);

    final assetSums = <String, double>{};
    final liabSums = <String, double>{};
    var accountAssetSum = 0.0;
    for (final a in store.state.accounts) {
      if (a.hidden || a.includeInNet == false) continue;
      if (a.type == 'rc' || a.type == 'benefit') continue;
      final bal = store.accTotalBase(a);
      if (a.isDebt) {
        if (bal < 0) {
          final k = a.type == 'credit' ? 'credit' : 'payable';
          liabSums[k] = (liabSums[k] ?? 0) + (-bal);
        } else if (bal > 0) {
          assetSums['other'] = (assetSums['other'] ?? 0) + bal;
          accountAssetSum += bal;
        }
      } else if (bal >= 0) {
        final k = _assetKey(a);
        assetSums[k] = (assetSums[k] ?? 0) + bal;
        accountAssetSum += bal;
      } else {
        // 非负债类账户出现负余额（透支）：按其他负债列示
        liabSums['other'] = (liabSums['other'] ?? 0) + (-bal);
      }
    }
    // 权益券包按剩余成本计入（与 accountTotals 口径对齐：用差额倒推，避免重复）
    final benefit = round2(totals.assets - accountAssetSum);
    if (benefit > 0.004) assetSums['benefit'] = benefit;

    // 债务中心独立登记的债务（已关联信用卡 / 应付账户的不重复计入）
    for (final d in store.debtAccounts) {
      if ('${d['status']}' == 'settled') continue;
      final linked = '${d['linkedAccountId'] ?? ''}';
      if (linked.isNotEmpty) {
        final acc = store.account(linked);
        if (acc != null && acc.isDebt) continue;
      }
      final k = const ['loan', 'borrow'].contains('${d['type']}')
          ? '${d['type']}'
          : 'other';
      final cur = '${d['currency'] ?? store.baseCurrency()}';
      final amt = store.toBase(_num(d['remainingCents']) / 100.0, cur);
      liabSums[k] = (liabSums[k] ?? 0) + amt;
    }

    List<NetWorthItem> items(Map<String, double> sums, double total,
        Map<String, String> labels) {
      final list = <NetWorthItem>[];
      sums.forEach((k, v) {
        if (v.abs() < 0.005) return;
        list.add(NetWorthItem(
          key: k,
          label: labels[k] ?? k,
          amount: round2(v),
          pct: total.abs() < 0.005 ? 0 : v / total,
        ));
      });
      list.sort((a, b) => b.amount.compareTo(a.amount));
      return list;
    }

    final assetItems = items(assetSums, totals.assets, _assetLabels);
    final liabilityItems = items(liabSums, totalLiabilities, _liabilityLabels);

    // 历史净资产曲线（含债务中心的独立债务调整）
    final netDaily = store.state.settings.netDaily;
    final sdDaily = store.standaloneDebtDaily;
    final keys = <String>[];
    for (final k in netDaily.keys) {
      if (DateTime.tryParse(k) != null) keys.add(k);
    }
    keys.sort();
    final series = <NetWorthPoint>[];
    for (final k in keys) {
      final rawNet = netDaily[k];
      if (rawNet is! num) continue;
      final sd = sdDaily[k] is num ? (sdDaily[k] as num).toDouble() : standalone;
      series.add(NetWorthPoint(k, round2(rawNet.toDouble() - sd)));
    }

    double? valueBefore(DateTime cutoff) {
      double? v;
      for (final p in series) {
        if (p.day.isBefore(cutoff)) v = p.value;
      }
      return v;
    }

    double? dayChange;
    if (series.length >= 2) {
      dayChange = round2(series.last.value - series[series.length - 2].value);
    }
    final prevMonth = valueBefore(DateTime(today.year, today.month, 1));
    final monthChange = prevMonth == null ? null : round2(netWorth - prevMonth);
    final prevYear = valueBefore(DateTime(today.year - 1, today.month, today.day));
    final yearChange = prevYear == null ? null : round2(netWorth - prevYear);

    return NetWorthReport(
      totalAssets: round2(totals.assets),
      totalLiabilities: totalLiabilities,
      netWorth: netWorth,
      accountAssets: round2(totals.assets),
      accountLiabilities: round2(totals.debts),
      standaloneDebt: round2(standalone),
      assetItems: assetItems,
      liabilityItems: liabilityItems,
      series: series,
      dayChange: dayChange,
      monthChange: monthChange,
      yearChange: yearChange,
    );
  }
}