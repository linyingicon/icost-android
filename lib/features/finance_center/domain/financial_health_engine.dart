/// 财务健康评分体系（公开规则、确定性计算、可解释）。
///
/// 五个维度各 100 分，按权重加权得到总分（0–100）：
/// 1) 收支平衡 20%：近 3 个月有收支数据的月份中「不超支（收入 ≥ 支出）」的月份占比；
/// 2) 储蓄能力 20%：近 3 个月累计储蓄率 ÷ 20%（目标储蓄率）线性计分，上限 100；
/// 3) 负债水平 20%：总负债 ÷ 年收入：≤10% 得 100，10%–50% 线性降到 40，
///    50%–100% 线性降到 0，>100% 得 0；无负债得 100；
/// 4) 现金流稳定性 20%：收入稳定度（近 6 个月月收入变异系数，60%）
///    + 应急金覆盖（流动资产 ÷ 近 3 月平均支出，40%，≥6 个月满分）；
/// 5) 资产结构 20%：单一账户集中度（最大单一账户占总资产比例，≤40% 满分，
///    ≥90% 得 0，60%）+ 资产负债率（≤30% 满分，≥80% 得 0，40%）。
///
/// 说明：本评分是个人财务管理参考，不是征信评分，也不构成投资建议。
library;

import 'package:youshu_app/core/utils/date_keys.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/domain/finance_stats.dart';

class HealthDimension {
  final String key;
  final String name;
  final double weight;
  final int score;
  final String detail;
  final String rule;

  const HealthDimension({
    required this.key,
    required this.name,
    required this.weight,
    required this.score,
    required this.detail,
    required this.rule,
  });
}

class HealthScoreResult {
  final int total;
  final String grade;
  final String month;
  final List<HealthDimension> dimensions;
  final List<String> suggestions;

  const HealthScoreResult({
    required this.total,
    required this.grade,
    required this.month,
    required this.dimensions,
    required this.suggestions,
  });

  static const String disclaimer = '本评分为个人财务管理参考，不是征信评分，也不构成投资建议。';

  Map<String, int> get dimMap =>
      {for (final d in dimensions) d.key: d.score};

  HealthDimension? dimOf(String key) {
    for (final d in dimensions) {
      if (d.key == key) return d;
    }
    return null;
  }
}

class FinancialHealthEngine {
  FinancialHealthEngine._();

  static const String version = '1.0';

  static int _clamp(num v) => v < 0 ? 0 : (v > 100 ? 100 : v.round());

  static String gradeOf(int total) {
    if (total >= 85) return '优秀';
    if (total >= 70) return '良好';
    if (total >= 55) return '一般';
    if (total >= 40) return '需关注';
    return '需改善';
  }

  static String suggestionFor(HealthDimension d) {
    switch (d.key) {
      case 'balance':
        return '收支平衡：${d.detail}。建议先给每月设总预算，把超支月份的大额可选支出往后放，优先保证每月有结余。';
      case 'saving':
        return '储蓄能力：先把储蓄目标拆成「月自动存入」，工资到账当天转出 10%–20% 到独立的存钱账户。';
      case 'debt':
        return '负债水平：优先偿还年化利率最高的债务；信用卡账单尽量全额还款，避免只还最低额。';
      case 'stability':
        return '现金流稳定性：建立至少 3–6 个月生活费的应急金（放在随取账户），并尽量增加稳定收入来源。';
      case 'structure':
        return '资产结构：适当分散到不同账户 / 资产类型，避免单一账户占比过高；控制负债占总资产比例。';
      default:
        return '继续保持良好的记账习惯，每月复盘一次收支结构。';
    }
  }

  static HealthScoreResult evaluate(Store store, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final months3 = FinanceStats.recentMonths(today, 3);

    // ---- 1) 收支平衡 ----
    var monthsWithData = 0;
    var surplusMonths = 0;
    for (final ym in months3) {
      final s = FinanceStats.monthStat(store, ym);
      if (!s.hasData) continue;
      monthsWithData++;
      if (s.income + 0.004 >= s.expense) surplusMonths++;
    }
    final balanceScore = monthsWithData == 0
        ? 0
        : _clamp(surplusMonths / monthsWithData * 100);
    final balanceDim = HealthDimension(
      key: 'balance',
      name: '收支平衡',
      weight: 0.20,
      score: balanceScore,
      detail: monthsWithData == 0
          ? '近 3 个月暂无收支数据'
          : '近 3 个月有 $monthsWithData 个月有记录，其中 $surplusMonths 个月不超支'
              '（占比 ${(surplusMonths / monthsWithData * 100).round()}%）',
      rule: '有数据月份中不超支月份占比 × 100（最高 100）',
    );

    // ---- 2) 储蓄能力 ----
    var inc = 0.0;
    var exp = 0.0;
    for (final ym in months3) {
      final s = FinanceStats.monthStat(store, ym);
      inc += s.income;
      exp += s.expense;
    }
    final savingRate = inc > 0.004 ? (inc - exp) / inc : 0.0;
    final savingScore = inc > 0.004 ? _clamp(savingRate / 0.20 * 100) : 0;
    final savingDim = HealthDimension(
      key: 'saving',
      name: '储蓄能力',
      weight: 0.20,
      score: savingScore,
      detail: inc > 0.004
          ? '近 3 个月累计收入 ${FinanceStats.money(inc)}、支出 ${FinanceStats.money(exp)}，'
              '储蓄率 ${(savingRate * 100).toStringAsFixed(1)}%（目标 20%）'
          : '近 3 个月暂无收入数据',
      rule: '近 3 个月累计储蓄率 ÷ 20% × 100（最高 100）',
    );

    // ---- 3) 负债水平 ----
    final totalDebt =
        store.accountTotals().debts + store.standaloneDebtCents() / 100.0;
    final avgIncome = FinanceStats.avgMonthlyIncome(store, now: today);
    final annualIncome = avgIncome * 12;
    int debtScore;
    String debtDetail;
    if (totalDebt <= 0.004) {
      debtScore = 100;
      debtDetail = '当前没有负债';
    } else if (annualIncome <= 0.004) {
      debtScore = 0;
      debtDetail =
          '总负债 ${FinanceStats.money(totalDebt)}，但近 3 个月没有收入数据，无法评估偿债能力';
    } else {
      final ratio = totalDebt / annualIncome;
      if (ratio <= 0.1) {
        debtScore = 100;
      } else if (ratio <= 0.5) {
        debtScore = _clamp(100 - (ratio - 0.1) / 0.4 * 60);
      } else if (ratio <= 1.0) {
        debtScore = _clamp(40 - (ratio - 0.5) / 0.5 * 40);
      } else {
        debtScore = 0;
      }
      debtDetail =
          '总负债 ${FinanceStats.money(totalDebt)}，约为年收入（${FinanceStats.money(annualIncome)}）的 '
          '${(ratio * 100).toStringAsFixed(0)}%';
    }
    final debtDim = HealthDimension(
      key: 'debt',
      name: '负债水平',
      weight: 0.20,
      score: debtScore,
      detail: debtDetail,
      rule: '总负债 ÷ 年收入：≤10% 得 100，10%–50% 线性降到 40，50%–100% 线性降到 0',
    );

    // ---- 4) 现金流稳定性 ----
    final cv = FinanceStats.incomeCv(store, now: today, months: 6);
    int stabilityPart;
    String stabilityText;
    if (cv == null) {
      stabilityPart = 0;
      stabilityText = '近 6 个月缺少收入数据';
    } else if (cv <= 0.1) {
      stabilityPart = 100;
      stabilityText = '近 6 个月月收入波动系数 ${cv.toStringAsFixed(2)}（稳定）';
    } else if (cv >= 0.6) {
      stabilityPart = 0;
      stabilityText = '近 6 个月月收入波动系数 ${cv.toStringAsFixed(2)}（波动很大）';
    } else {
      stabilityPart = _clamp(100 - (cv - 0.1) / 0.5 * 100);
      stabilityText = '近 6 个月月收入波动系数 ${cv.toStringAsFixed(2)}';
    }
    final runway = FinanceStats.emergencyRunwayMonths(store, now: today);
    int runwayPart;
    String runwayText;
    if (runway == null) {
      runwayPart = 0;
      runwayText = '近 3 个月缺少支出数据，无法估算应急金覆盖月数';
    } else {
      if (runway >= 6) {
        runwayPart = 100;
      } else if (runway >= 3) {
        runwayPart = _clamp(60 + (runway - 3) / 3 * 40);
      } else if (runway >= 1) {
        runwayPart = _clamp(20 + (runway - 1) / 2 * 40);
      } else {
        runwayPart = _clamp(runway * 20);
      }
      runwayText =
          '流动资产 ${FinanceStats.money(store.liquidTotal())} 可覆盖约 ${runway.toStringAsFixed(1)} 个月支出';
    }
    final stabilityScore = _clamp(stabilityPart * 0.6 + runwayPart * 0.4);
    final stabilityDim = HealthDimension(
      key: 'stability',
      name: '现金流稳定性',
      weight: 0.20,
      score: stabilityScore,
      detail: '$stabilityText；$runwayText',
      rule: '收入稳定度 60%（变异系数 ≤0.1 满分，≥0.6 得 0）+ 应急金覆盖 40%（≥6 个月满分，3 个月 60 分，1 个月 20 分）',
    );

    // ---- 5) 资产结构 ----
    final totals = store.accountTotals();
    var maxAccount = 0.0;
    for (final a in store.state.accounts) {
      if (a.hidden || a.includeInNet == false) continue;
      if (a.isDebt || a.type == 'rc' || a.type == 'benefit') continue;
      final bal = store.accTotalBase(a);
      if (bal > maxAccount) maxAccount = bal;
    }
    final totalAssets = totals.assets; // 与 accountTotals 同口径（含权益券包剩余成本）
    int concentrationPart;
    int leveragePart;
    String structureText;
    if (totalAssets <= 0.004) {
      concentrationPart = 0;
      leveragePart = 0;
      structureText = '暂无资产数据';
    } else {
      final share = (maxAccount / totalAssets).clamp(0.0, 1.0);
      if (share <= 0.4) {
        concentrationPart = 100;
      } else if (share >= 0.9) {
        concentrationPart = 0;
      } else {
        concentrationPart = _clamp((0.9 - share) / 0.5 * 100);
      }
      final leverage = (totalDebt / totalAssets).clamp(0.0, 2.0);
      if (leverage <= 0.3) {
        leveragePart = 100;
      } else if (leverage >= 0.8) {
        leveragePart = 0;
      } else {
        leveragePart = _clamp((0.8 - leverage) / 0.5 * 100);
      }
      structureText =
          '最大单一账户占总资产 ${(share * 100).toStringAsFixed(0)}%；'
          '资产负债率 ${(leverage * 100).toStringAsFixed(0)}%';
    }
    final structureScore = _clamp(concentrationPart * 0.6 + leveragePart * 0.4);
    final structureDim = HealthDimension(
      key: 'structure',
      name: '资产结构',
      weight: 0.20,
      score: structureScore,
      detail: structureText,
      rule: '单一账户集中度 60%（最大账户占比 ≤40% 满分，≥90% 得 0）+ 资产负债率 40%（≤30% 满分，≥80% 得 0）',
    );

    final dims = [balanceDim, savingDim, debtDim, stabilityDim, structureDim];
    final total = _clamp(
        dims.fold(0.0, (s, d) => s + d.score * d.weight));
    dims.sort((a, b) => a.score.compareTo(b.score));
    final suggestions = <String>[
      for (final d in dims)
        if (d.score < 70) suggestionFor(d),
    ];
    if (suggestions.isEmpty) {
      suggestions.add('五个维度均在 70 分以上，继续保持：每月复盘一次收支结构，储蓄目标按计划推进。');
    }

    return HealthScoreResult(
      total: total,
      grade: gradeOf(total),
      month: monthKeyOf(today),
      dimensions: dims,
      suggestions: suggestions,
    );
  }
}