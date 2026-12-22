/// AI 财务顾问（本地规则引擎）：
/// - [analyze]：基于真实收支 / 负债 / 预算 / 订阅 / 应急金 / 异常消费，输出
///   有数据依据的洞察与可执行建议，不编造数据；
/// - [ask]：自然语言问答（关键词意图匹配 → 实时计算数据回答；无法匹配时
///   明确说明能回答的范围，不胡编）。
library;

import 'package:youshu_app/core/utils/date_keys.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/domain/anomaly_detector.dart';
import 'package:youshu_app/features/finance_center/domain/cashflow_forecast.dart';
import 'package:youshu_app/features/finance_center/domain/debt_service.dart';
import 'package:youshu_app/features/finance_center/domain/finance_stats.dart';
import 'package:youshu_app/features/finance_center/domain/financial_health_engine.dart';
import 'package:youshu_app/features/finance_center/domain/net_worth_service.dart';
import 'package:youshu_app/features/finance_center/domain/subscription_service.dart';

class AdvisorInsight {
  final String id;
  final String category; // 收入结构 / 支出结构 / 储蓄 / 负债 / 应急金 / 订阅 / 消费习惯 / 预算
  final String severity; // high / medium / info
  final String title;
  final String detail;
  final String suggestion;
  final List<String> evidence;

  const AdvisorInsight({
    required this.id,
    required this.category,
    required this.severity,
    required this.title,
    required this.detail,
    required this.suggestion,
    this.evidence = const [],
  });
}

class AdvisorReport {
  final String overview;
  final List<AdvisorInsight> insights;
  final List<String> quickStats;
  const AdvisorReport({
    required this.overview,
    required this.insights,
    required this.quickStats,
  });
}

class AdvisorAnswer {
  final String question;
  final String answer;
  final List<String> dataPoints;
  final bool matched;
  const AdvisorAnswer({
    required this.question,
    required this.answer,
    required this.dataPoints,
    required this.matched,
  });
}

class FinancialAdvisor {
  FinancialAdvisor._();

  static const List<String> sampleQuestions = [
    '我最近三个月存下多少钱？',
    '我的钱主要花在哪了？',
    '我现在负债多少？还款压力大吗？',
    '我的应急金够用几个月？',
    '我的财务健康评分怎么样？',
    '订阅每月花多少钱？',
    '下个月现金流够用吗？',
    '给我一些改善建议',
  ];

  static const Map<String, String> categoryLabels = {
    'income': '收入结构',
    'expense': '支出结构',
    'saving': '储蓄',
    'debt': '负债',
    'emergency': '应急金',
    'subscription': '订阅',
    'habit': '消费习惯',
    'budget': '预算',
  };

  static AdvisorReport analyze(Store store, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final curYm = monthKeyOf(today);
    final months3 = FinanceStats.recentMonths(today, 3);
    var inc3 = 0.0;
    var exp3 = 0.0;
    for (final ym in months3) {
      final s = FinanceStats.monthStat(store, ym);
      inc3 += s.income;
      exp3 += s.expense;
    }
    final savingRate = inc3 > 0.004 ? (inc3 - exp3) / inc3 : 0.0;
    final insights = <AdvisorInsight>[];
    final quickStats = <String>[];

    // ---- 概览数字 ----
    final net = NetWorthService.build(store, now: today);
    final debt = DebtService.summary(store, now: today);
    quickStats.add('近 3 个月收入 ${FinanceStats.money(inc3)}');
    quickStats.add('近 3 个月支出 ${FinanceStats.money(exp3)}');
    quickStats.add(inc3 > 0.004
        ? '储蓄率 ${(savingRate * 100).toStringAsFixed(1)}%'
        : '近 3 个月暂无收入记录');
    quickStats.add('净资产 ${FinanceStats.money(net.netWorth)}');
    quickStats.add('总负债 ${FinanceStats.money(debt.totalDebt)}');

    // ---- 1) 储蓄率 ----
    if (inc3 > 0.004) {
      if (savingRate < 0) {
        insights.add(AdvisorInsight(
          id: 'saving_negative',
          category: 'saving',
          severity: 'high',
          title: '近 3 个月支出大于收入',
          detail:
              '近 3 个月收入 ${FinanceStats.money(inc3)}、支出 ${FinanceStats.money(exp3)}，'
              '累计缺口 ${FinanceStats.money(exp3 - inc3)}（储蓄率 ${(savingRate * 100).toStringAsFixed(1)}%）。',
          suggestion: '先削减可选消费（娱乐、外卖、非必要购物），必要时暂停非必要订阅；收入到账先转出固定比例储蓄。',
        ));
      } else if (savingRate < 0.1) {
        insights.add(AdvisorInsight(
          id: 'saving_low',
          category: 'saving',
          severity: 'medium',
          title: '储蓄率偏低',
          detail:
              '近 3 个月平均储蓄率 ${(savingRate * 100).toStringAsFixed(1)}%，低于 10% 的健康线（建议 20%）。',
          suggestion: '把储蓄目标设成每月自动存入（工资到账当天转出），先用「收入 − 储蓄 = 可花」的方式做预算。',
        ));
      }
    }

    // ---- 2) 支出结构（最大分类集中度） ----
    final curRecs =
        store.records.where((r) => r.monthKey == curYm).toList();
    final curCats = FinanceStats.categoryExpense(store, curRecs);
    if (curCats.isNotEmpty) {
      final top = curCats.first;
      if (top.pct >= 0.35) {
        insights.add(AdvisorInsight(
          id: 'expense_concentrated',
          category: 'expense',
          severity: top.pct >= 0.5 ? 'medium' : 'info',
          title: '$curYm 支出集中在「${top.name}」',
          detail:
              '本月「${top.name}」支出 ${FinanceStats.money(top.amount)}，占本月总支出 ${(top.pct * 100).toStringAsFixed(1)}%。',
          suggestion: '看看该分类下的小额高频支出或大额单笔能否优化；给它设一个分类预算，超出时本月余下时间收紧。',
          evidence: ['$curYm 支出合计 ${FinanceStats.money(curCats.fold(0.0, (s, c) => s + c.amount))}'],
        ));
      }
    }

    // ---- 3) 消费习惯：小额高频（拿铁因子） ----
    var smallCount = 0;
    var smallSum = 0.0;
    var monthExp = 0.0;
    for (final r in store.statRecords(curRecs)) {
      if (r.type != 'expense' || r.isDiscount) continue;
      final a = store.statBaseOf(r);
      monthExp += a;
      if (a > 0 && a <= 30) {
        smallCount++;
        smallSum += a;
      }
    }
    if (smallCount >= 15 && monthExp > 0.004 && smallSum / monthExp >= 0.1) {
      insights.add(AdvisorInsight(
        id: 'habit_small_frequent',
        category: 'habit',
        severity: 'info',
        title: '本月小额高频支出偏多',
        detail:
            '本月 30 元以下的支出有 $smallCount 笔，合计 ${FinanceStats.money(smallSum)}，'
            '占本月支出的 ${(smallSum / monthExp * 100).toStringAsFixed(1)}%。',
        suggestion: '给咖啡 / 奶茶 / 零食 / 打车这类小额支出设每周上限，月底复盘一次可以省下多少。',
      ));
    }

    // ---- 4) 预算执行 ----
    final budgetMonthly = store.state.budget.monthly.toDouble();
    if (store.state.budget.enabled && budgetMonthly > 0) {
      final spent = store.monthBudgetSpend(curYm);
      final ratio = spent / budgetMonthly;
      if (ratio > 1) {
        insights.add(AdvisorInsight(
          id: 'budget_over',
          category: 'budget',
          severity: 'high',
          title: '本月已超出预算',
          detail:
              '本月预算 ${FinanceStats.money(budgetMonthly)}，已支出 ${FinanceStats.money(spent)}，'
              '超出 ${FinanceStats.money(spent - budgetMonthly)}（${(ratio * 100).toStringAsFixed(0)}%）。',
          suggestion: '检查本月剩余天数的必要支出，暂停可选消费；下月把预算调到更贴近实际的水平。',
        ));
      } else if (ratio >= 0.8) {
        insights.add(AdvisorInsight(
          id: 'budget_warning',
          category: 'budget',
          severity: 'medium',
          title: '本月预算已用 ${(ratio * 100).toStringAsFixed(0)}%',
          detail:
              '本月预算 ${FinanceStats.money(budgetMonthly)}，已支出 ${FinanceStats.money(spent)}，剩余 ${FinanceStats.money(budgetMonthly - spent)}。',
          suggestion: '接下来按剩余天数平均分配可用额度（约 ${FinanceStats.money((budgetMonthly - spent) / _daysLeftInMonth(today))}/天）。',
        ));
      }
    }

    // ---- 5) 负债与还款压力 ----
    if (debt.totalDebt > 0.004) {
      final avgIncome = FinanceStats.avgMonthlyIncome(store, now: today);
      final annualIncome = avgIncome * 12;
      if (annualIncome > 0.004 && debt.totalDebt / annualIncome >= 0.5) {
        insights.add(AdvisorInsight(
          id: 'debt_high',
          category: 'debt',
          severity: 'high',
          title: '负债相对收入偏高',
          detail:
              '总负债 ${FinanceStats.money(debt.totalDebt)}（信用卡 ${FinanceStats.money(debt.creditCardDebt)}、'
              '应付 ${FinanceStats.money(debt.payableDebt)}、贷款/借款 ${FinanceStats.money(debt.standaloneDebt)}），'
              '约为年收入的 ${(debt.totalDebt / annualIncome * 100).toStringAsFixed(0)}%。',
          suggestion: '优先偿还利率最高的负债（雪球/雪崩法），减少新增分期；信用卡尽量全额还款避免循环利息。',
        ));
      }
      final ratio = debt.pressureRatio;
      if (ratio != null && ratio >= 0.3) {
        insights.add(AdvisorInsight(
          id: 'debt_pressure',
          category: 'debt',
          severity: ratio >= 0.5 ? 'high' : 'medium',
          title: '本月债务还款压力偏大',
          detail:
              '本月计划还款 ${FinanceStats.money(debt.thisMonthDue)}，约为近 3 个月平均月收入的 '
              '${(ratio * 100).toStringAsFixed(0)}%（建议不超过 30%）。',
          suggestion: '评估能否用低息债务置换高息债务，或对剩余本金做提前还款模拟（见债务管理中心）。',
        ));
      }
      // 信用卡额度使用率
      final utils = store.creditUtilizations();
      for (final u in utils) {
        if (u.limit > 0 && u.ratio >= 0.5) {
          insights.add(AdvisorInsight(
            id: 'credit_util_${u.account.id}',
            category: 'debt',
            severity: u.ratio >= 0.8 ? 'high' : 'medium',
            title: '信用卡「${u.account.name}」额度使用率 ${(u.ratio * 100).toStringAsFixed(0)}%',
            detail:
                '已用 ${FinanceStats.money(u.used.toDouble())} / 额度 ${FinanceStats.money(u.limit.toDouble())}。',
            suggestion: '使用率长期超过 50% 会影响现金流弹性，建议尽快把账单降到额度一半以下。',
          ));
        }
      }
    }

    // ---- 6) 应急金 ----
    final runway = FinanceStats.emergencyRunwayMonths(store, now: today);
    if (runway != null && runway < 3) {
      insights.add(AdvisorInsight(
        id: 'emergency_low',
        category: 'emergency',
        severity: runway < 1 ? 'high' : 'medium',
        title: '应急金不足 3 个月',
        detail:
            '流动资产 ${FinanceStats.money(store.liquidTotal())}，按近 3 个月平均支出 '
            '${FinanceStats.money(FinanceStats.avgMonthlyExpense(store, now: today))} 计算，仅够约 '
            '${runway.toStringAsFixed(1)} 个月。',
        suggestion: '应急金目标 = 3–6 个月必要支出；把钱放在随取账户，与日常消费账户分开。',
      ));
    }

    // ---- 7) 订阅 ----
    final subs = SubscriptionService.list(store, includeCancelled: false);
    final subSum = SubscriptionService.summary(subs);
    if (subSum.activeCount > 0) {
      quickStats.add('订阅 ${subSum.activeCount} 项，月均 ${FinanceStats.money(subSum.monthlyCents / 100.0)}');
      if (inc3 > 0.004 && subSum.monthlyCents / 100.0 / (inc3 / 3) >= 0.05) {
        insights.add(AdvisorInsight(
          id: 'subscription_high',
          category: 'subscription',
          severity: 'medium',
          title: '订阅支出占比较高',
          detail:
              '生效中的订阅 ${subSum.activeCount} 项，月均 ${FinanceStats.money(subSum.monthlyCents / 100.0)}，'
              '年化 ${FinanceStats.money(subSum.yearlyCents / 100.0)}，约占近 3 个月平均月收入的 '
              '${(subSum.monthlyCents / 100.0 / (inc3 / 3) * 100).toStringAsFixed(1)}%。',
          suggestion: '逐项检查订阅是否还在用，取消不常用的；把即将续费的日期打开提醒，避免忘记取消被扣款。',
        ));
      }
      if (subSum.activeCount >= 8) {
        insights.add(AdvisorInsight(
          id: 'subscription_many',
          category: 'subscription',
          severity: 'info',
          title: '订阅数量较多（${subSum.activeCount} 项）',
          detail: '月均成本 ${FinanceStats.money(subSum.monthlyCents / 100.0)}，年化 ${FinanceStats.money(subSum.yearlyCents / 100.0)}。',
          suggestion: '在订阅管理里按「月均成本」排序，合并或取消重复功能的订阅。',
        ));
      }
    }

    // ---- 8) 异常消费 ----
    final anomalies = AnomalyDetector.detect(store, now: today)
        .where((a) => !a.markedNormal)
        .toList();
    if (anomalies.isNotEmpty) {
      insights.add(AdvisorInsight(
        id: 'anomaly_count',
        category: 'habit',
        severity: anomalies.any((a) => a.level == 'high') ? 'high' : 'medium',
        title: '检测到 ${anomalies.length} 条可疑消费',
        detail: anomalies.take(3).map((a) => '• ${a.title}：${a.reason}').join('\n'),
        suggestion: '逐条确认是否重复扣款或误记账；确认异常的可在「消费异常」里标记处理。',
        evidence: [for (final a in anomalies.take(5)) a.date],
      ));
    }

    // ---- 9) 收入结构 ----
    if (curRecs.isNotEmpty) {
      final incCats = <String, double>{};
      var incTotal = 0.0;
      for (final r in store.statRecords(curRecs)) {
        if (r.type != 'income') continue;
        final a = store.statBaseOf(r);
        if (a <= 0) continue;
        incCats[r.catId] = (incCats[r.catId] ?? 0) + a;
        incTotal += a;
      }
      if (incTotal > 0.004 && incCats.isNotEmpty) {
        final top = incCats.entries.reduce((a, b) => a.value >= b.value ? a : b);
        final share = top.value / incTotal;
        if (incCats.length == 1 && share >= 0.99) {
          insights.add(AdvisorInsight(
            id: 'income_single',
            category: 'income',
            severity: 'info',
            title: '收入来源单一',
            detail:
                '本月收入全部来自「${FinanceStats.categoryName(store, top.key)}」'
                '（${FinanceStats.money(top.value)}），抗风险能力较弱。',
            suggestion: '在稳定主业之外，逐步建立第二收入来源（副业 / 理财收益 / 技能变现），哪怕一开始金额不大。',
          ));
        }
      }
    }

    // 严重程度排序
    int rank(String s) => s == 'high' ? 0 : (s == 'medium' ? 1 : 2);
    insights.sort((a, b) => rank(a.severity).compareTo(rank(b.severity)));

    final overview = insights.isEmpty
        ? '近 3 个月收支结构比较健康，暂未发现需要特别关注的风险点。'
        : '共发现 ${insights.where((e) => e.severity == 'high').length} 项需要优先关注、'
            '${insights.where((e) => e.severity == 'medium').length} 项建议改善的问题。';

    return AdvisorReport(overview: overview, insights: insights, quickStats: quickStats);
  }

  static int _daysLeftInMonth(DateTime today) {
    final last = DateTime(today.year, today.month + 1, 0).day;
    final left = last - today.day + 1;
    return left < 1 ? 1 : left;
  }

  /// 自然语言问答。
  static AdvisorAnswer ask(Store store, String question, {DateTime? now}) {
    final q = question.trim();
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final curYm = monthKeyOf(today);

    bool has(List<String> words) => words.any(q.contains);

    // 储蓄 / 存下多少钱
    if (has(['储蓄', '存下', '存了', '结余', '剩多少', '省下'])) {
      final months = FinanceStats.recentMonths(today, 3);
      var inc = 0.0;
      var exp = 0.0;
      final pts = <String>[];
      for (final ym in months) {
        final s = FinanceStats.monthStat(store, ym);
        inc += s.income;
        exp += s.expense;
        if (s.hasData) {
          pts.add('$ym：收入 ${FinanceStats.money(s.income)}，支出 ${FinanceStats.money(s.expense)}，结余 ${FinanceStats.money(s.balance)}');
        }
      }
      final bal = inc - exp;
      final rate = inc > 0.004 ? bal / inc : 0.0;
      final answer = inc <= 0.004 && exp <= 0.004
          ? '最近 3 个月（${months.first} 至 ${months.last}）还没有记账数据，暂时无法计算储蓄情况。'
          : '最近 3 个月（${months.first} 至 ${months.last}）累计收入 ${FinanceStats.money(inc)}，'
              '支出 ${FinanceStats.money(exp)}，结余 ${FinanceStats.money(bal)}'
              '${inc > 0.004 ? '，储蓄率 ${(rate * 100).toStringAsFixed(1)}%' : ''}。'
              '${inc > 0.004 && rate < 0.2 ? '距离 20% 的储蓄目标还有差距，可以先从每月固定存下收入的 10% 开始。' : ''}';
      return AdvisorAnswer(question: q, answer: answer, dataPoints: pts, matched: true);
    }

    // 钱花在哪 / 最大支出 / 支出
    if (has(['花在哪', '花哪儿', '最大支出', '支出最多', '花了多少', '消费结构', '支出结构', '分类排行'])) {
      final recs = store.records.where((r) => r.monthKey == curYm).toList();
      final cats = FinanceStats.categoryExpense(store, recs);
      final s = store.summaryOf(recs);
      if (cats.isEmpty) {
        return AdvisorAnswer(
          question: q,
          answer: '$curYm 还没有支出记录，暂时无法分析支出结构。',
          dataPoints: const [],
          matched: true,
        );
      }
      final pts = [
        for (final c in cats.take(5))
          '${c.name} ${FinanceStats.money(c.amount)}（${(c.pct * 100).toStringAsFixed(1)}%）'
      ];
      final answer = '$curYm 总支出 ${FinanceStats.money(s.expense)}，支出最多的分类是「${cats.first.name}」'
          '（${FinanceStats.money(cats.first.amount)}，占 ${(cats.first.pct * 100).toStringAsFixed(1)}%）。'
          '${cats.length >= 2 ? '其次是「${cats[1].name}」${FinanceStats.money(cats[1].amount)}。' : ''}'
          '${cats.first.pct >= 0.35 ? '最大分类占比偏高，可以重点看看这一类的明细。' : ''}';
      return AdvisorAnswer(question: q, answer: answer, dataPoints: pts, matched: true);
    }

    // 收入
    if (has(['收入', '工资', '赚了多少', '进账'])) {
      final months = FinanceStats.recentMonths(today, 3);
      var inc = 0.0;
      final pts = <String>[];
      for (final ym in months) {
        final s = FinanceStats.monthStat(store, ym);
        inc += s.income;
        pts.add('$ym 收入 ${FinanceStats.money(s.income)}');
      }
      final avg = FinanceStats.avgMonthlyIncome(store, now: today);
      return AdvisorAnswer(
        question: q,
        answer: inc <= 0.004
            ? '最近 3 个月没有收入记录，暂时无法分析收入情况。'
            : '最近 3 个月累计收入 ${FinanceStats.money(inc)}（月均 ${FinanceStats.money(avg)}）。'
                '${inc > 0 ? '收入结构可在「收支结构」里查看各分类占比。' : ''}',
        dataPoints: pts,
        matched: true,
      );
    }

    // 负债 / 还款 / 信用卡 / 贷款
    if (has(['负债', '欠', '还款', '信用卡', '贷款', '债务', '月供'])) {
      final d = DebtService.summary(store, now: today);
      final pts = [
        '信用卡欠款 ${FinanceStats.money(d.creditCardDebt)}',
        '应付 / 待付 ${FinanceStats.money(d.payableDebt)}',
        '贷款 / 借款剩余本金 ${FinanceStats.money(d.standaloneDebt)}',
        '总负债 ${FinanceStats.money(d.totalDebt)}',
        '本月计划还款 ${FinanceStats.money(d.thisMonthDue)}',
      ];
      final ratio = d.pressureRatio;
      return AdvisorAnswer(
        question: q,
        answer: d.totalDebt <= 0.004
            ? '当前没有检测到负债（信用卡欠款、应付、债务中心贷款均为 0）。'
            : '当前总负债 ${FinanceStats.money(d.totalDebt)}，其中信用卡 ${FinanceStats.money(d.creditCardDebt)}、'
                '应付/待付 ${FinanceStats.money(d.payableDebt)}、贷款/借款 ${FinanceStats.money(d.standaloneDebt)}。'
                '本月计划还款 ${FinanceStats.money(d.thisMonthDue)}'
                '${ratio != null ? '，约为近 3 个月平均月收入的 ${(ratio * 100).toStringAsFixed(0)}%'
                    '${ratio >= 0.3 ? '（偏高，建议控制新增负债）' : '（在合理范围）'}' : ''}。',
        dataPoints: pts,
        matched: true,
      );
    }

    // 应急金
    if (has(['应急', '备用金', '应急金', '失业', '撑多久'])) {
      final runway = FinanceStats.emergencyRunwayMonths(store, now: today);
      final liquid = store.liquidTotal();
      final avgExp = FinanceStats.avgMonthlyExpense(store, now: today);
      if (runway == null) {
        return AdvisorAnswer(
          question: q,
          answer: '近 3 个月缺少支出数据，暂时无法估算应急金可覆盖的月数。当前流动资产为 ${FinanceStats.money(liquid)}。',
          dataPoints: ['流动资产 ${FinanceStats.money(liquid)}'],
          matched: true,
        );
      }
      final need3 = avgExp * 3;
      final need6 = avgExp * 6;
      return AdvisorAnswer(
        question: q,
        answer: '当前流动资产 ${FinanceStats.money(liquid)}，按近 3 个月平均月支出 ${FinanceStats.money(avgExp)} 计算，'
            '可以支撑约 ${runway.toStringAsFixed(1)} 个月。'
            '3 个月应急金目标约 ${FinanceStats.money(need3)}，6 个月约 ${FinanceStats.money(need6)}。'
            '${runway < 3 ? '目前不足 3 个月，建议优先补足。' : (runway < 6 ? '应急金水平基本达标，可继续补到 6 个月。' : '应急金充足（≥6 个月）。')}',
        dataPoints: [
          '流动资产 ${FinanceStats.money(liquid)}',
          '平均月支出 ${FinanceStats.money(avgExp)}',
          '可覆盖 ${runway.toStringAsFixed(1)} 个月',
        ],
        matched: true,
      );
    }

    // 净资产 / 资产
    if (has(['净资产', '资产', '净值', '总资产'])) {
      final r = NetWorthService.build(store, now: today);
      final pts = [
        '总资产 ${FinanceStats.money(r.totalAssets)}',
        '总负债 ${FinanceStats.money(r.totalLiabilities)}',
        '净资产 ${FinanceStats.money(r.netWorth)}',
        for (final it in r.assetItems.take(4))
          '${it.label} ${FinanceStats.money(it.amount)}（${(it.pct * 100).toStringAsFixed(1)}%）',
      ];
      return AdvisorAnswer(
        question: q,
        answer: '当前总资产 ${FinanceStats.money(r.totalAssets)}，总负债 ${FinanceStats.money(r.totalLiabilities)}，'
            '净资产 ${FinanceStats.money(r.netWorth)}。'
            '${r.assetItems.isNotEmpty ? '资产中占比最高的是「${r.assetItems.first.label}」${FinanceStats.money(r.assetItems.first.amount)}（${(r.assetItems.first.pct * 100).toStringAsFixed(1)}%）。' : ''}'
            '${r.monthChange != null ? '本月净资产变化 ${r.monthChange! >= 0 ? '+' : ''}${FinanceStats.money(r.monthChange!)}。' : ''}',
        dataPoints: pts,
        matched: true,
      );
    }

    // 订阅
    if (has(['订阅', '会员', '续费'])) {
      final subs = SubscriptionService.list(store, includeCancelled: false);
      final sum = SubscriptionService.summary(subs);
      if (sum.activeCount == 0) {
        return AdvisorAnswer(
          question: q,
          answer: '还没有登记生效中的订阅。可在「订阅管理」里添加会员 / 软件订阅，系统会折算月均成本并在续费前提醒。',
          dataPoints: const [],
          matched: true,
        );
      }
      final top = [...subs.where((s) => s.active)]
        ..sort((a, b) => b.monthlyAverageCents.compareTo(a.monthlyAverageCents));
      final pts = [
        for (final s in top.take(5))
          '${s.name} ${(s.amountCents / 100).toStringAsFixed(2)} ${s.cycleLabel}（月均 ${(s.monthlyAverageCents / 100).toStringAsFixed(2)}）'
      ];
      return AdvisorAnswer(
        question: q,
        answer: '生效中的订阅有 ${sum.activeCount} 项，月均成本 ${FinanceStats.money(sum.monthlyCents / 100.0)}，'
            '年化 ${FinanceStats.money(sum.yearlyCents / 100.0)}。'
            '${top.isNotEmpty ? '月均最贵的是「${top.first.name}」（${FinanceStats.money(top.first.monthlyAverageCents / 100.0)}/月）。' : ''}',
        dataPoints: pts,
        matched: true,
      );
    }

    // 健康分
    if (has(['健康', '评分', '分数', '体检'])) {
      final h = FinancialHealthEngine.evaluate(store, now: today);
      final pts = [
        for (final d in h.dimensions)
          '${d.name} ${d.score} 分（权重 ${(d.weight * 100).toStringAsFixed(0)}%）'
      ];
      return AdvisorAnswer(
        question: q,
        answer: '当前财务健康评分 ${h.total} 分（${h.grade}）。'
            '${h.dimensions.isNotEmpty ? '最低的维度是「${h.dimensions.first.name}」${h.dimensions.first.score} 分：${h.dimensions.first.detail}。' : ''}'
            '${h.suggestions.isNotEmpty ? '建议：${h.suggestions.first}' : ''}',
        dataPoints: pts,
        matched: true,
      );
    }

    // 预算
    if (has(['预算'])) {
      final monthly = store.state.budget.monthly.toDouble();
      if (!store.state.budget.enabled || monthly <= 0) {
        return AdvisorAnswer(
          question: q,
          answer: '还没有启用月预算。可以在预算管理里设置每月总预算与分类预算。',
          dataPoints: const [],
          matched: true,
        );
      }
      final spent = store.monthBudgetSpend(curYm);
      final left = monthly - spent;
      return AdvisorAnswer(
        question: q,
        answer: '$curYm 月预算 ${FinanceStats.money(monthly)}，已用 ${FinanceStats.money(spent)}'
            '（${(spent / monthly * 100).toStringAsFixed(0)}%），'
            '${left >= 0 ? '剩余 ${FinanceStats.money(left)}' : '已超支 ${FinanceStats.money(-left)}'}。',
        dataPoints: [
          '月预算 ${FinanceStats.money(monthly)}',
          '已用 ${FinanceStats.money(spent)}',
        ],
        matched: true,
      );
    }

    // 现金流
    if (has(['现金流', '下个月', '够不够', '会不会不够', '资金缺口'])) {
      final f = CashflowForecastService.build(store, days: 30, now: today);
      return AdvisorAnswer(
        question: q,
        answer: '未来 30 天：期初可用流动资金 ${FinanceStats.money(f.startBalance)}，'
            '确定性流入 ${FinanceStats.money(f.confirmedIn)}、确定性流出 ${FinanceStats.money(f.confirmedOut)}'
            '${f.predictedOut > 0 ? '、预测性流出（订阅续费）${FinanceStats.money(f.predictedOut)}' : ''}，'
            '预计期末余额 ${FinanceStats.money(f.endBalance)}。'
            '${f.hasConfirmedGap ? '注意：仅按确定性账单，最早在 ${dateKey(f.firstConfirmedGapDate!)} 余额会变成负数，最大缺口 ${FinanceStats.money(f.gapAmount)}，请提前准备资金。' : (f.hasGapWarning ? '计入预测性订阅后，${dateKey(f.firstGapDate!)} 余额可能不足，建议提前准备。' : '按当前数据预计不会出现资金缺口。')}',
        dataPoints: [
          '期初 ${FinanceStats.money(f.startBalance)}',
          '期末 ${FinanceStats.money(f.endBalance)}',
          '期间最低 ${FinanceStats.money(f.minBalance)}',
        ],
        matched: true,
      );
    }

    // 建议 / 怎么办
    if (has(['建议', '怎么办', '如何改善', '怎么改善', '优化', '有什么问题', '分析一下', '检查'])) {
      final r = analyze(store, now: today);
      if (r.insights.isEmpty) {
        return AdvisorAnswer(
          question: q,
          answer: r.overview,
          dataPoints: r.quickStats,
          matched: true,
        );
      }
      final top = r.insights.take(3).toList();
      final buf = StringBuffer('${r.overview}\n');
      for (var i = 0; i < top.length; i++) {
        buf.writeln('${i + 1}. ${top[i].title}：${top[i].suggestion}');
      }
      return AdvisorAnswer(
        question: q,
        answer: buf.toString().trim(),
        dataPoints: [for (final t in top) t.detail],
        matched: true,
      );
    }

    return AdvisorAnswer(
      question: q,
      answer: '我目前只能基于你的本地账本数据回答收支、储蓄率、支出结构、负债、应急金、净资产、'
          '订阅、预算、现金流预测、健康评分这类问题；这个问题超出了我能计算的范围，'
          '我不会编造答案。可以换一种问法，或点击下方的示例问题。',
      dataPoints: const [],
      matched: false,
    );
  }
}