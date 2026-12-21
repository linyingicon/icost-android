import 'package:youshu_app/data/datasources/store.dart';

/// 资产配置分组：把账户按类型归为几大类，展示占比并给出再平衡建议。
///
/// 与资产页的账户分组保持一致：资金 / 充值 / 理财 / 信用卡负债 / 积分。
/// 金额统一折算基础币种；负债取绝对值单独成组；隐藏、不计净资产的账户跳过。
class AllocationSlice {
  final String key;
  final String label;
  final double value; // 基础币种绝对值
  final int count;

  const AllocationSlice({
    required this.key,
    required this.label,
    required this.value,
    required this.count,
  });
}

class AllocationResult {
  final List<AllocationSlice> slices;
  final double total; // 各类绝对值之和（用于占比）
  final double assets; // 正向资产合计
  final double debts; // 负债合计（正数）
  final double net; // 净资产

  AllocationResult({
    required this.slices,
    required this.total,
    required this.assets,
    required this.debts,
    required this.net,
  });
}

class AssetAllocation {
  /// 按类型聚合账户。可见账户（非隐藏、计入净资产）参与。
  /// [includePoints] 是否把积分账户单独列出（积分通常金额小，可忽略）。
  static AllocationResult compute(Store store, {bool includePoints = true}) {
    final buckets = <String, _Bucket>{
      'fund': _Bucket('fund', '资金账户'),
      'recharge': _Bucket('recharge', '充值账户'),
      'invest': _Bucket('invest', '理财账户'),
      'debt': _Bucket('debt', '信用卡负债'),
      'points': _Bucket('points', '积分'),
    };

    for (final a in store.state.accounts) {
      if (a.hidden || a.includeInNet == false) continue;
      var bal = store.accTotalBase(a);
      final isPoints = a.type == 'rc';
      if (isPoints && !includePoints) continue;
      String key;
      if (a.isDebt) {
        // 负债：未还金额为负，取绝对值；若为正（多还）则算资产
        if (bal >= 0) {
          key = 'fund';
        } else {
          bal = -bal;
          key = 'debt';
        }
      } else if (isPoints) {
        key = 'points';
      } else if (a.type == 'recharge') {
        key = 'recharge';
      } else if (a.type == 'invest' ||
          a.type == 'investChart' ||
          a.type == 'safe') {
        key = 'invest';
      } else {
        key = 'fund';
      }
      final b = buckets[key]!;
      b.value += bal;
      b.count += 1;
    }

    final slices = <AllocationSlice>[];
    var total = 0.0;
    for (final key in ['fund', 'invest', 'recharge', 'debt', 'points']) {
      final b = buckets[key]!;
      if (b.value <= 0) continue;
      total += b.value;
      slices.add(AllocationSlice(
        key: key,
        label: b.label,
        value: b.value,
        count: b.count,
      ));
    }
    final t = store.accountTotals();
    return AllocationResult(
      slices: slices,
      total: total,
      assets: t.assets,
      debts: t.debts,
      net: t.net,
    );
  }

  /// 再平衡建议：某类占比过高（默认 >60%）时提示降低集中度。
  /// 负债占比 >30% 时给出负债偏高提示。返回空表示结构均衡。
  static List<String> advice(AllocationResult r,
      {double concentration = 0.6, double debtWarn = 0.3}) {
    if (r.total <= 0) return const [];
    final out = <String>[];
    for (final s in r.slices) {
      final pct = s.value / r.total;
      if (s.key == 'debt') {
        if (pct >= debtWarn) {
          out.add('负债占总资产 ${(pct * 100).round()}%，偏高压，建议尽快还款');
        }
        continue;
      }
      if (s.key == 'points') continue;
      if (pct >= concentration) {
        out.add('${s.label}占比 ${(pct * 100).round()}%，过于集中，可考虑分散配置');
      }
    }
    // 投资占比过低提示（有净资产但投资不足 10%）
    final invest = r.slices
        .where((s) => s.key == 'invest')
        .fold<double>(0, (a, s) => a + s.value);
    if (r.assets > 0 && invest / r.total < 0.1 && r.slices.length > 1) {
      out.add('理财资产占比不足 10%，长期看资产增值可能偏慢');
    }
    return out;
  }
}

class _Bucket {
  final String key;
  final String label;
  double value = 0;
  int count = 0;
  _Bucket(this.key, this.label);
}
