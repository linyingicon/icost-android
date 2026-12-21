part of 'store.dart';

extension StoreAnalyticsMore on Store {
  /// 多币种净资产总览：按币种聚合所有计入净资产的账户余额，
  /// 并折合到本位币。口径与 accountTotals 一致：跳过隐藏 / 不计净资产 / 积分账户。
  /// 返回按折合本位币金额从大到小排序，最后追加合计。
  List<CurrencyNetPosition> currencyNetWorth() {
    final byCode = <String, CurrencyNetPosition>{};
    for (final a in state.accounts) {
      if (a.hidden || a.includeInNet == false) continue;
      if (a.type == 'rc') continue;
      for (final sub in accSubs(a)) {
        final code = sub.code.isEmpty ? baseCurrency() : sub.code;
        final bal = sub.balance.toDouble();
        if (bal == 0) continue;
        final baseVal = code == baseCurrency()
            ? bal
            : bal * accRate(a, code) / accRate(a, baseCurrency());
        final prev = byCode[code];
        if (prev == null) {
          byCode[code] = CurrencyNetPosition(
            code: code,
            balance: bal,
            baseValue: baseVal,
            accountCount: 1,
          );
        } else {
          byCode[code] = CurrencyNetPosition(
            code: code,
            balance: prev.balance + bal,
            baseValue: prev.baseValue + baseVal,
            accountCount: prev.accountCount + 1,
          );
        }
      }
    }
    final list = byCode.values.toList()
      ..sort((a, b) => b.baseValue.abs().compareTo(a.baseValue.abs()));
    return list;
  }

  /// 标签统计（对齐 Web tagStats）
  List<TagStat> tagStats() {
    final list = state.tags.map((t) => TagStat(tag: t)).toList();
    final byId = {for (final x in list) x.tag.id: x};
    final pendingIds = pendingParentIds();
    for (final r in currentLedgerRecords()) {
      if (isStatsNeutral(r) ||
          r.excludeFromStats ||
          isUnarrived(r, pendingIds: pendingIds)) continue;
      final ids = r.raw['tagIds'];
      if (ids is! List) continue;
      for (final id in ids) {
        final row = byId['$id'];
        if (row == null) continue;
        row.count++;
        final v = statBaseOf(r);
        if (r.type == 'expense') {
          row.expense += v;
        } else if (r.type == 'income') {
          row.income += v;
        }
      }
    }
    list.sort((a, b) => b.count.compareTo(a.count));
    return list;
  }

  /// 订阅扫描：同备注、间隔 25–35 天的支出（对齐 Web subScan）
  List<SubItem> subScan({DateTime? now}) {
    final groups = <String, List<Record>>{};
    final pendingIds = pendingParentIds();
    for (final r in currentLedgerRecords()) {
      if (r.type != 'expense' ||
          r.extra['adjustment'] == true ||
          r.excludeFromStats ||
          isUnarrived(r, pendingIds: pendingIds)) continue;
      if (r.amount <= 0) continue;
      final noteName = r.note
          .replaceAll(RegExp(r'\s+'), '')
          .replaceAll(RegExp(r'[0-9０-９]'), '');
      final catName = category(r.catId)?.name ?? '';
      final name = noteName.isNotEmpty
          ? (noteName.length > 10 ? noteName.substring(0, 10) : noteName)
          : (catName.isEmpty ? '' : '$catName（无备注）');
      if (name.isEmpty) continue;
      final key = '$name|${r.currency.isEmpty ? baseCurrency() : r.currency}';
      groups.putIfAbsent(key, () => []).add(r);
    }
    final today = now ?? DateTime.now();
    String keyOf(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    int dayDiff(String a, String b) {
      final da = DateTime.tryParse(a);
      final db = DateTime.tryParse(b);
      if (da == null || db == null) return 0;
      return db.difference(da).inDays;
    }

    final out = <SubItem>[];
    for (final e in groups.entries) {
      final pay = e.value.toList()..sort((a, b) => a.date.compareTo(b.date));
      if (pay.length < 2) continue;
      final gaps = <int>[];
      for (var i = 1; i < pay.length; i++) {
        gaps.add(dayDiff(pay[i - 1].date, pay[i].date));
      }
      gaps.sort();
      final mid = gaps[gaps.length ~/ 2];
      if (mid < 25 || mid > 35) continue;
      final latest = pay.last;
      double prevAvg = 0;
      if (pay.length > 1) {
        var sum = 0.0;
        for (var i = 0; i < pay.length - 1; i++) {
          sum += pay[i].amount;
        }
        prevAvg = sum / (pay.length - 1);
      }
      double? pct;
      if (prevAvg > 0) {
        final p = (latest.amount - prevAvg) / prevAvg;
        if (p > 0.01 || p < -0.01) pct = p;
      }
      final parts = e.key.split('|');
      final name = parts[0];
      out.add(SubItem(
        key: e.key,
        name: name,
        currency: latest.currency.isEmpty ? baseCurrency() : latest.currency,
        catId: latest.catId,
        accountId: latest.accountId,
        amount: latest.amount.toDouble(),
        count: pay.length,
        next: keyOf(
            (DateTime.tryParse(latest.date) ?? today).add(Duration(days: mid))),
        pct: pct,
        prevAmount: prevAvg,
        lastDate: latest.date,
      ));
    }
    out.sort((a, b) => b.amount.compareTo(a.amount));
    return out;
  }

  /// 五项指标 100 分制
  HealthScore healthScore([DateTime? now]) {
    final avg = monthTotalsAvg(3, now);
    final inc = avg.income, exp = avg.expense;
    if (avg.months == 0 || inc <= 0) {
      return HealthScore(
          score: null,
          grade: '',
          items: const [],
          validMonths: avg.months,
          advice: '还没有完整的月度收入数据，记满一个完整月后会给出评分。');
    }
    final items = <HealthItem>[];
    final saveRate = (inc - exp) / inc;
    final saveScore = _clamp((saveRate / 0.2 * 100).round());
    items.add(HealthItem('储蓄率', '${(saveRate * 100).round()}%', saveScore,
        saveRate >= 0.2 ? '达标' : '建议 ≥ 20%'));

    final expRate = exp / inc;
    final expScore = _clamp(((1 - (expRate - 0.7) / 0.3) * 100).round());
    items.add(HealthItem('支出率', '${(expRate * 100).round()}%', expScore,
        expRate <= 0.7 ? '健康' : '高于收入 70%'));

    final debt = creditDebt();
    final debtRate = debt / (inc * 12);
    final debtScore = _clamp(((1 - debtRate / 0.5) * 100).round());
    items.add(HealthItem(
        '负债/年收入',
        '${(debtRate * 100).round()}%',
        debtScore,
        debt > 0
            ? '信用卡待还 ${currencySymbol(baseCurrency())}${debt.round()}'
            : '无信用欠款'));

    final budget = state.budget.monthly.toDouble();
    final budgetScore =
        budget > 0 ? _clamp((budget / (exp < 1 ? 1 : exp) * 100).round()) : 60;
    items.add(HealthItem(
      '预算遵守',
      budget > 0
          ? (budget >= exp
              ? '在预算内'
              : '超 ${currencySymbol(baseCurrency())}${(exp - budget).round()}')
          : '未设总预算',
      budgetScore,
      budget > 0
          ? '月预算 ${currencySymbol(baseCurrency())}${budget.round()}'
          : '设一个月预算会更准',
    ));

    final liquid = liquidTotal();
    final runway = exp > 0 ? liquid / exp : 0.0;
    final runScore = _clamp((runway / 6 * 100).round());
    items.add(HealthItem('应急金', '${runway.toStringAsFixed(1)} 个月', runScore,
        runway >= 6 ? '很稳' : (runway >= 3 ? '够 3 个月' : '建议先攒到 3 个月')));

    final score =
        (items.fold<int>(0, (a, it) => a + it.score) / items.length).round();
    final grade = score >= 80
        ? '良好，节奏稳'
        : score >= 65
            ? '基本健康'
            : score >= 50
                ? '一般，有短板'
                : '需要调整';
    final worst = items.reduce((a, b) => a.score <= b.score ? a : b);
    const tip = {
      '储蓄率': '每月先存一笔再花，20% 是起步线',
      '支出率': '固定支出占收入偏高，先看看订阅和外卖',
      '负债/年收入': '信用卡待还偏高，优先清掉高息部分',
      '预算遵守': '给总预算设个数字，超支会更早发现',
      '应急金': '应急金目标 3–6 个月支出，慢慢补',
    };
    return HealthScore(
        score: score,
        grade: grade,
        items: items,
        validMonths: avg.months,
        advice: tip[worst.k] ?? '');
  }
}
