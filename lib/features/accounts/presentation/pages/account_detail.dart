part of 'accounts_page.dart';

/// 账户详情页（对齐 Web openAccount）：白卡余额 + 快捷操作 + 按月流水
class AccountDetailPage extends StatefulWidget {
  final AppController controller;
  final Account account;
  const AccountDetailPage(
      {super.key, required this.controller, required this.account});

  @override
  State<AccountDetailPage> createState() => AccountDetailPageState();
}

class AccountDetailPageState extends State<AccountDetailPage> {
  final Set<String> _collapsedMonths = {};

  Store get store => widget.controller.store!;
  Account get acc => store.account(widget.account.id) ?? widget.account;

  List<Record> _records() {
    final all = store.currentLedgerRecords();
    return all.where((r) {
      if (r.accountId != acc.id && r.toAccountId != acc.id) return false;
      // RC 积分账户：待到账展示账单不在流水列表显示（改从总览「预计到账」
      // 格子点进去查看），这里只保留已到账的「RC 积分入账」。
      if (acc.type == 'rc' && r.raw['rcPendingRecord'] == true) return false;
      return true;
    }).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
  }

  Map<String, List<Record>> _byMonth(List<Record> recs) {
    final map = <String, List<Record>>{};
    // 信用卡「出账日账单计入当期」：以账单日为界重排账期。
    // 账单日 d 出账时覆盖上月 d+1 ~ 本月 d；开启后账单日当天的消费计入本期，
    // 否则计入下期。用归属的出账月份作为分组 key，账户详情按账期展示流水。
    final usePeriod = acc.type == 'credit' && acc.billDay >= 1;
    final d = acc.billDay.toInt();
    for (final r in recs) {
      String k;
      if (usePeriod && r.date.length >= 10) {
        final dt = DateTime.tryParse(r.date);
        if (dt != null) {
          final day = dt.day;
          // 账单日当天是否计入本期由账户开关决定；其余按「之后 → 次月出账」
          final inThisBill = acc.billInPeriod ? day <= d : day < d;
          final billMonth = inThisBill
              ? DateTime(dt.year, dt.month)
              : DateTime(dt.year, dt.month + 1);
          k = '${billMonth.year}-${billMonth.month.toString().padLeft(2, '0')}';
        } else {
          k = r.date.substring(0, 7);
        }
      } else {
        k = r.date.length >= 7 ? r.date.substring(0, 7) : r.date;
      }
      (map[k] ??= []).add(r);
    }
    return map;
  }

  /// 每笔记录发生后的余额：从当前余额按时间倒推（对齐 Web balanceAfter）
  Map<String, double> _balanceAfter(List<Record> recs, double current) {
    final map = <String, double>{};
    var running = current;
    for (final r in recs) {
      map[r.id] = running;
      running -= _delta(r);
    }
    return map;
  }

  @override
  Widget build(BuildContext context) {
    final code = store.accMain(acc);
    final total = store.accTotalIn(acc, code);
    final subs = store.accSubs(acc);
    final hide = store.state.hideAmounts;
    final recs = _records();
    final byMonth = _byMonth(recs);
    final balances = _balanceAfter(recs, total);
    final allMonths = byMonth.keys.toList()..sort((a, b) => b.compareTo(a));

    return IcosPage(
      title: '账户详情',
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 28),
      actions: [
        pageAction(
            icon: Icons.add,
            onTap: acc.type == 'benefit' ? _addBenefitPkg : _addRecord)
      ],
      children: [
        if (acc.type == 'benefit')
          _benefitOverview(hide)
        else
          _hero(code, total, subs, hide),
        if (acc.type == 'rc') ...[
          const SizedBox(height: 12),
          _rcRewardsCombined(hide),
        ],
        if (_isStockAccount) ...[
          const SizedBox(height: 12),
          _stockSection(hide),
        ],
        if (acc.type == 'benefit') ...[
          const SizedBox(height: 12),
          _benefitPkgSection(hide),
        ],
        if (_quickLabel != null) ...[
          const SizedBox(height: 12),
          _quickButton(_quickLabel!, _quickIcon!),
        ],
        if (acc.type != 'benefit') ...[
          const SizedBox(height: 16),
          if (allMonths.isEmpty)
            emptyState(
                icon: Icons.receipt_long_outlined,
                title: '暂无流水',
                text: '这个账户还没有收支记录')
          else
            for (final month in allMonths)
              _monthBlock(month, byMonth[month] ?? const [], balances),
        ],
      ],
    );
  }

  /// 汇丰 Reward+ 积分总览：预计到账 / 已到账积分。
  /// 口径与 rcExpectedBalance 一致：只看挂到本积分账户的源消费单，
  /// RC 积分展示账单（noBalance）不重复计入；posted 且无分批明细时按全额到账。
  List<Widget> _rcPointsOverviewContent(bool hide) {
    num arrived = 0, pending = 0;
    for (final r in store.records) {
      if ('${r.raw['rcAccountId'] ?? ''}' != acc.id) continue;
      if (r.raw['rcCreditRecord'] == true) continue;
      // 总览一律用「可入账整数分」，小数零头只在单笔明细里显示。
      final pts = r.rcPostPoints;
      if (pts <= 0) continue;
      // 已到账口径与外部流水展示账单共用 rcSettledPoints，保证两个界面数字一致。
      final arrivedPts = rcSettledPoints(r.raw);
      arrived += arrivedPts;
      pending += (pts - arrivedPts).clamp(0, double.infinity);
    }
    String pts(num v) => hide ? '****' : '${fmtMoney(v, decimals: 0)} 分';

    return [
      Row(
        children: [
          const Icon(Icons.stars_outlined, size: 17, color: Color(0xFFAF52DE)),
          const SizedBox(width: 8),
          Text(tr('积分总览'),
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w700, color: pal.label)),
        ],
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: _rcPointsCell('预计到账', pts(pending), pal.orange,
                onTap: pending > 0
                    ? () async {
                        await Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => TrackingPage(
                            controller: widget.controller,
                            kind: 'rc',
                          ),
                        ));
                        if (mounted) setState(() {});
                      }
                    : null),
          ),
          Container(width: 0.5, height: 34, color: pal.separator),
          Expanded(
            child: _rcPointsCell('已到账', pts(arrived), pal.green),
          ),
        ],
      ),
      const SizedBox(height: 9),
      Text(tr('预计到账积分确认后计入已到账'),
          style: TextStyle(fontSize: 10.5, color: pal.tertiary)),
    ];
  }

  Widget _rcPointsCell(String label, String value, Color color,
          {VoidCallback? onTap}) =>
      GestureDetector(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label,
                    style: TextStyle(fontSize: 11, color: pal.secondary)),
                if (onTap != null) ...[
                  const SizedBox(width: 2),
                  Icon(Icons.chevron_right, size: 11, color: pal.tertiary),
                ],
              ],
            ),
            const SizedBox(height: 3),
            Text(value,
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: color,
                    fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ),
      );

  /// 今年三档奖赏钱额度使用情况：基础 0.4% / 最红 2.4% /
  /// 内地澳门 2026 年 2%（半年封顶）、2027 起特别奖赏 2.6%（月满 ¥3,000 后超出部分，月上限 100 分）
  List<Widget> _rcYearStatsContent(bool hide) {
    final yearNum = DateTime.now().year;
    final year = yearNum.toString();
    final is2027 = yearNum >= 2027;
    final mainlandTitle = rcMainlandTierTitle(yearNum);
    final month = DateTime.now().toString().substring(0, 7);
    num pv(Record r, String k) => num.tryParse('${r.raw[k] ?? 0}') ?? 0;
    num basePts = 0, choicePts = 0, mainlandPts = 0, diningPts = 0;
    num baseSpend = 0, choiceSpend = 0, mainlandSpend = 0;
    num diningSpend = 0, remainder = 0, choiceEligibleYear = 0;
    var lastRemainderDate = '';
    num mainlandEligibleHalf = 0;
    final half = DateTime.now().month <= 6 ? 'H1' : 'H2';
    num monthSum(String field) {
      num sum = 0;
      for (final r in store.records) {
        if ('${r.raw['rcAccountId'] ?? ''}' != acc.id) continue;
        if (!r.date.startsWith(month)) continue;
        sum += pv(r, field);
      }
      return sum;
    }

    for (final r in store.records) {
      if ('${r.raw['rcAccountId'] ?? ''}' != acc.id) continue;
      if (!r.date.startsWith(year)) continue;
      final hkd = (r.currency == 'HKD' || r.currency == 'CNY')
          ? r.amount
          : store.convert(r.amount, r.currency, 'HKD');
      basePts += pv(r, 'rcBasePoints');
      baseSpend += hkd;
      // rcRemainder 是「截至本笔的月内累计余数」，跨月会归零，
      // 因此只取本年最后一笔的余数展示，不能把各月余数求和。
      if (r.date.compareTo(lastRemainderDate) >= 0) {
        lastRemainderDate = r.date;
        remainder = r.rcRemainder;
      }
      choiceEligibleYear += pv(r, 'rcChoiceEligible');
      if (!is2027) {
        final mm =
            int.tryParse(r.date.length >= 7 ? r.date.substring(5, 7) : '') ?? 0;
        if ((mm <= 6 ? 'H1' : 'H2') == half) {
          mainlandEligibleHalf += pv(r, 'rcMainlandEligible');
        }
      }
      if (pv(r, 'rcChoicePoints') > 0) {
        choicePts += pv(r, 'rcChoicePoints');
        choiceSpend += hkd;
      }
      if (pv(r, 'rcMainlandPoints') > 0) {
        mainlandPts += pv(r, 'rcMainlandPoints');
      }
      if (is2027
          ? pv(r, 'rcMainlandEligible') > 0
          : pv(r, 'rcMainlandPoints') > 0) {
        mainlandSpend += hkd;
      }
      if (pv(r, 'rcDiningPoints') > 0) {
        diningPts += pv(r, 'rcDiningPoints');
        diningSpend += hkd;
      }
    }
    String money(num v) => hide ? '****' : 'HK\$${fmtMoney(v)}';
    String pts(num v) => hide ? '****' : '${fmtMoney(v)} 分';
    num capOf(String key, num fallback) =>
        num.tryParse('${acc.raw[key] ?? fallback}') ?? fallback;

    // 2027 特别奖赏：已登记 / 未登记 + 本月门槛进度与月积分上限
    final regDate = '${acc.raw['rcMainland2027RegDate'] ?? ''}'.trim();
    String mainlandSub(num spend) {
      if (!is2027) {
        return '签账 ${money(spend)} · 本半年 ${money(mainlandEligibleHalf)}/${money(capOf('rcMainlandCapSpend', 80000))}';
      }
      final threshold =
          hide ? '****' : '¥${fmtMoney(kRcMainland2027MonthlyThreshold)}';
      final monthPts = hide
          ? '****'
          : '${fmtMoney(monthSum('rcMainlandPoints'))}/${fmtMoney(kRcMainland2027MonthlyCapPoints)} 分';
      return '签账 ${money(spend)} · ${regDate.isEmpty ? '未登记 Reward+' : '已登记'}'
          ' · 本月 ${money(monthSum('rcMainlandEligible'))}/$threshold'
          ' · 本月 $monthPts';
    }

    // 第 7 位是明细页 key：点整行进入该档对应的消费与 RC 明细。
    final rows = [
      ('基础回赠 0.4%', baseSpend, basePts, pal.tint, '', 0, 'base'),
      (
        '最红自主奖赏 2.4%',
        choiceSpend,
        choicePts,
        pal.orange,
        'rcChoicePoints',
        0,
        'choice'
      ),
      (
        mainlandTitle,
        mainlandSpend,
        mainlandPts,
        pal.green,
        'rcMainlandHalf',
        is2027 ? kRcMainland2027MonthlyCapPoints.toInt() : 0,
        'mainland'
      ),
      (
        '内地餐饮加码 3%',
        diningSpend,
        diningPts,
        pal.red,
        'rcDiningPoints',
        capOf('rcDiningCap', 80),
        'dining'
      ),
    ];
    // 各档额度进度：最红按年签账、内地按半年签账、餐饮按当月积分
    double capRatio(String key, num capPoints) {
      if (key == 'rcChoicePoints') {
        final cap = capOf('rcChoiceCapSpend', 100000);
        return cap <= 0 ? 0 : (choiceEligibleYear / cap).toDouble();
      }
      if (key == 'rcMainlandHalf') {
        if (is2027) {
          // 2027 特别奖赏：月上限 100 分，进度按本月内地积分占月上限
          return kRcMainland2027MonthlyCapPoints <= 0
              ? 0
              : (monthSum('rcMainlandPoints') / kRcMainland2027MonthlyCapPoints)
                  .toDouble();
        }
        final cap = capOf('rcMainlandCapSpend', 80000);
        return cap <= 0 ? 0 : (mainlandEligibleHalf / cap).toDouble();
      }
      if (key == 'rcDiningPoints' && capPoints > 0) {
        return (monthSum(key) / capPoints).toDouble();
      }
      return 0;
    }

    String pctText(double r) {
      final p = r * 100;
      if (p <= 0) return '0%';
      if (p < 10) return '${p.toStringAsFixed(1)}%';
      return '${p.toStringAsFixed(0)}%';
    }

    return [
      for (final row in rows) ...[
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () async {
            await Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => RcRewardBreakdownPage(
                controller: widget.controller,
                accountId: acc.id,
                tierKey: row.$7,
                title: row.$1,
                color: row.$4,
              ),
            ));
            if (mounted) setState(() {});
          },
          child: Container(
            margin: const EdgeInsets.only(top: 9),
            padding: const EdgeInsets.only(bottom: 9),
            decoration: BoxDecoration(
              border:
                  Border(bottom: BorderSide(color: pal.separator, width: 0.5)),
            ),
            child: Row(
              children: [
                Container(
                    width: 6,
                    height: 6,
                    decoration:
                        BoxDecoration(color: row.$4, shape: BoxShape.circle)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: () {
                      final ratio = capRatio(row.$5, row.$6);
                      final hasCap = row.$5 == 'rcChoicePoints' ||
                          row.$5 == 'rcMainlandHalf' ||
                          row.$6 > 0;
                      final sub = row.$5 == 'rcChoicePoints'
                          ? '签账 ${money(row.$2)} · 今年 ${money(choiceEligibleYear)}/${money(capOf('rcChoiceCapSpend', 100000))}'
                          : row.$5 == 'rcMainlandHalf'
                              ? mainlandSub(row.$2)
                              : '签账 ${money(row.$2)}'
                                  '${row.$6 > 0 ? ' · 本月 ${fmtMoney(monthSum(row.$5))}/${fmtMoney(row.$6)} 分' : ''}';
                      return <Widget>[
                        Text(row.$1,
                            style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: pal.label)),
                        const SizedBox(height: 2),
                        Text(
                            '$sub${!hide && hasCap ? ' · 已用 ${pctText(ratio)}' : ''}',
                            style:
                                TextStyle(fontSize: 11, color: pal.secondary)),
                        if (!hide && hasCap) ...[
                          const SizedBox(height: 5),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              value: ratio.clamp(0.0, 1.0).toDouble(),
                              minHeight: 4,
                              backgroundColor: pal.surfaceAlt,
                              color: row.$4,
                            ),
                          ),
                        ],
                      ];
                    }(),
                  ),
                ),
                Text(pts(row.$3),
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: row.$4)),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right, size: 14, color: pal.tertiary),
              ],
            ),
          ),
        ),
      ],
      Padding(
        padding: const EdgeInsets.only(top: 7, bottom: 5),
        child: Text('末笔月内累计余数（跨月归零）：${money(remainder)}',
            style: TextStyle(fontSize: 10.5, color: pal.tertiary)),
      ),
    ];
  }

  /// 积分预览（已到账/未到账/预计）与年度奖赏钱额度合并为一张卡，
  /// 两块内容之间用分隔线隔开，减少 Reward+ 详情页的视觉层级。
  Widget _rcRewardsCombined(bool hide) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 6),
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ..._rcPointsOverviewContent(hide),
          const SizedBox(height: 4),
          ..._rcYearStatsContent(hide),
        ],
      ),
    );
  }

  // ---------- 股票持仓 ----------

  bool get _isStockAccount =>
      acc.type == 'invest' &&
      (acc.icon == 'svg:stock' ||
          acc.icon == 'svg:fund' ||
          acc.raw['holdings'] is List);

  Future<void> _openStock() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => StockPage(controller: widget.controller, account: acc),
    ));
    if (mounted) setState(() {});
  }

  Widget _stockSection(bool hide) {
    final hs = stockHoldings(acc);
    final cash = stockCash(acc).toDouble();
    final totals = stockTotals(store, acc);
    final fund = acc.icon == 'svg:fund';
    final cur = store.accMain(acc);
    final sym = symbolOf(cur);
    final profit = totals.marketValue - totals.cost;
    final up = profit >= 0;
    String money(num v) => hide ? '****' : '$sym${fmtMoney(v)}';
    final profitText =
        hide ? '****' : '${up && profit > 0 ? '+' : ''}$sym${fmtMoney(profit)}';
    return InkWell(
      onTap: _openStock,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        decoration: BoxDecoration(
          color: pal.surface,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          children: [
            Row(
              children: [
                iconTile(
                    icon: fund ? 'svg:fund' : 'svg:stock',
                    fallback: fund ? '基' : '股',
                    color: '#1E9E63',
                    size: 32,
                    radius: 10),
                const SizedBox(width: 10),
                Text(fund ? '基金持仓' : '股票持仓',
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: pal.label)),
                const SizedBox(width: 6),
                Text('${hs.length} 只',
                    style: TextStyle(fontSize: 11, color: pal.secondary)),
                const Spacer(),
                Text(tr('管理'), style: TextStyle(fontSize: 12, color: pal.tint)),
                Icon(Icons.chevron_right, size: 15, color: pal.chevron),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _stockMetric('总市值', money(totals.marketValue), pal.label),
                _stockMetric(
                    '总盈亏',
                    profitText,
                    profit == 0
                        ? pal.secondary
                        : (up ? pal.red : pal.posGreen)),
                _stockMetric('现金', money(cash), pal.label),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _stockMetric(String label, String value, Color color) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 10.5, color: pal.tertiary)),
            const SizedBox(height: 2),
            Text(value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 13.5, fontWeight: FontWeight.w700, color: color)),
          ],
        ),
      );

  // ---------- 权益账户：券包入口 ----------

  /// 权益账户（type='benefit'）详情：直接列出该账户拥有的券包，
  /// 每一行点进去就是对应券包的详情（看消费 / 回本情况），不用再先进权益列表页。
  /// 通过页面右上角添加券包。
  bool _pkgLinkedToCurrentAccount(BenefitPkg p) => p.linkedAccountId == acc.id;

  List<BenefitPkg> get _visibleBenefitPackages {
    final all = store.benefitPackages;
    final linked = all.where(_pkgLinkedToCurrentAccount).toList();
    return linked.isNotEmpty ? linked : all;
  }

  Widget _benefitOverview(bool hide) {
    final packages = _visibleBenefitPackages;
    final fallback =
        packages.isNotEmpty && !packages.any(_pkgLinkedToCurrentAccount);
    num cost = 0, net = 0;
    var done = 0;
    for (final p in packages) {
      cost += store.benefitRemainingCost(p);
      final value = store.benefitNet(p.id);
      net += value;
      if (p.cost > 0 && value >= p.cost) done++;
    }
    Widget metric(String label, String value, Color color) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
            decoration: BoxDecoration(
                color: pal.surface,
                borderRadius: BorderRadius.circular(kRadiusCard)),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: TextStyle(fontSize: 11, color: pal.secondary)),
              const SizedBox(height: 6),
              Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700, color: color)),
            ]),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: BorderRadius.circular(kRadiusCard)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text(acc.displayName,
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: pal.label))),
            TextButton(onPressed: _more, child: Text(tr('更多'))),
          ]),
          Row(children: [
            Expanded(
                child: Text(tr('回本总览'),
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: pal.label))),
            Text('${packages.length} 个券包',
                style: TextStyle(fontSize: 12, color: pal.secondary)),
          ]),
          const SizedBox(height: 8),
          Text(fallback ? '统计以下未按此账户关联的券包' : '累计回报 = 卖券收款 − 充电自付 + 自用节省',
              style: TextStyle(fontSize: 12, color: pal.secondary)),
        ]),
      ),
      const SizedBox(height: 10),
      Row(children: [
        metric('剩余权益成本', hide ? '****' : '¥${fmtMoney(cost)}', pal.label),
        const SizedBox(width: 8),
        metric('累计净赚', hide ? '****' : '¥${fmtMoney(net)}',
            net >= 0 ? pal.green : pal.red),
        const SizedBox(width: 8),
        metric('已回本', '$done 个', pal.tint),
      ]),
    ]);
  }

  Widget _benefitPkgSection(bool hide) {
    final pkgs = store.benefitPackages;
    final linked = pkgs.where(_pkgLinkedToCurrentAccount).toList();
    final shown = _visibleBenefitPackages;
    final saleOrders = store.benefitSaleOrders;
    final pendingOrders =
        saleOrders.where((o) => !store.isBenefitSaleOrderDone(o.id)).length;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: pal.surface, borderRadius: BorderRadius.circular(kRadiusCard)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.card_giftcard_outlined, size: 17, color: pal.tint),
              const SizedBox(width: 8),
              Text(tr('我的券包'),
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: pal.label)),
            ],
          ),
          if (linked.isEmpty && shown.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(tr('以下为未按此账户关联的全部券包'),
                  style: TextStyle(fontSize: 12, color: pal.secondary)),
            ),
          if (shown.isEmpty) ...[
            const SizedBox(height: 10),
            Text(tr('暂无券包，可点击右上角添加'),
                style: TextStyle(fontSize: 12, color: pal.secondary)),
          ] else ...[
            const SizedBox(height: 8),
            for (var i = 0; i < shown.length; i++) ...[
              if (i > 0) Divider(height: 1, color: pal.separator),
              // 每一行券包单独可点，直接进该券包详情看消费 / 回本情况
              InkWell(
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => BenefitDetailPage(
                      controller: widget.controller, pkgId: shown[i].id),
                )),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      icoGlyph(shown[i].icon, size: 30),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(shown[i].name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: pal.label)),
                            if (store.benefitExpiryDate(shown[i]) != null) ...[
                              const SizedBox(height: 4),
                              Builder(builder: (context) {
                                final expiryState =
                                    store.benefitExpiryState(shown[i]);
                                final status =
                                    benefitExpiryStatusText(store, shown[i]);
                                final color = (expiryState == 'expired' ||
                                        expiryState == 'expiring')
                                    ? benefitExpiryColor(store, shown[i])
                                    : pal.secondary;
                                return Text(
                                  '到期 ${store.benefitExpiryYmd(shown[i])}${status != null && expiryState != 'active' ? ' · $status' : ''}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: color,
                                    fontWeight: (expiryState == 'expired' ||
                                            expiryState == 'expiring')
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                  ),
                                );
                              }),
                            ],
                            const SizedBox(height: 4),
                            Text(
                              hide
                                  ? '数量及券面金额已隐藏'
                                  : '总计 ${shown[i].total} 张 · 已用 ${store.benefitUsedCount(shown[i].id)} 张${shown[i].charge > 0 || shown[i].cut > 0 ? ' · 满 ${fmtMoney(shown[i].charge)} 减 ${fmtMoney(shown[i].cut)}' : ''}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  TextStyle(fontSize: 12, color: pal.secondary),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right, size: 15, color: pal.chevron),
                    ],
                  ),
                ),
              ),
              if (shown[i].raw['choiceOptions'] is List)
                for (final option in (shown[i].raw['choiceOptions'] as List))
                  if (option is Map)
                    Builder(builder: (context) {
                      final options = shown[i].raw['choiceOptions'] as List;
                      final selected = option['selected'] == true;
                      final count = options
                          .where((e) => e is Map && e['selected'] == true)
                          .length;
                      final limit =
                          int.tryParse('${shown[i].raw['choiceLimit']}') ?? 1;
                      final threshold =
                          num.tryParse('${option['threshold'] ?? ''}');
                      final discount =
                          num.tryParse('${option['discount'] ?? ''}');
                      final name = '${option['name'] ?? ''}'.trim();
                      final face = threshold != null && discount != null
                          ? (hide
                              ? '券面金额已隐藏'
                              : '满 ${fmtMoney(threshold)} 减 ${fmtMoney(discount)}')
                          : '';
                      final title = [name, face]
                          .where((part) => part.isNotEmpty)
                          .join(' · ');
                      // 包一层 Material：卡片有背景色时 ListTile 的水波纹与背景需要独立绘制层级。
                      return Material(
                        color: Colors.transparent,
                        child: ListTile(
                          dense: true,
                          title: Text(title.isEmpty ? '未命名选项' : title),
                          subtitle: Text('已选 $count / $limit 次'),
                          trailing: Text(selected ? '撤销记录' : '标记已兑换',
                              style: TextStyle(color: pal.tint)),
                          onTap: () {
                            if (!selected && count >= limit) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content: Text(tr('已达到可选次数，请先撤销已有记录'))));
                              return;
                            }
                            setState(() => option['selected'] = !selected);
                            widget.controller.commit();
                          },
                        ),
                      );
                    }),
            ],
          ],
          const SizedBox(height: 8),
          Divider(height: 1, color: pal.separator),
          InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) =>
                  BenefitSaleOrdersPage(controller: widget.controller),
            )),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Icon(Icons.pending_actions_outlined,
                      size: 20, color: pal.tint),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tr('代充进度'),
                            style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: pal.label)),
                        const SizedBox(height: 2),
                        Text(tr('含不关联券包的独立转卖，可续确认回款或撤销'),
                            style: TextStyle(
                                fontSize: 11.5, color: pal.secondary)),
                      ],
                    ),
                  ),
                  Text(
                      pendingOrders > 0
                          ? '$pendingOrders 单进行中'
                          : '${saleOrders.length} 单',
                      style: TextStyle(
                          fontSize: 12,
                          color:
                              pendingOrders > 0 ? pal.orange : pal.tertiary)),
                  Icon(Icons.chevron_right, size: 16, color: pal.chevron),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------- 头部白卡 ----------

  Widget _hero(String code, double total, List<CurrencySub> subs, bool hide) {
    final isCredit = acc.type == 'credit';
    final color = _detailColor(acc.type);
    final badges = <String>[];
    if (isCredit && acc.limitGroup.trim().isNotEmpty) {
      final n = store.state.accounts
          .where((x) =>
              x.type == 'credit' &&
              !x.hidden &&
              x.limitGroup.trim() == acc.limitGroup.trim())
          .length;
      badges.add('共享额度 · ${acc.limitGroup}（$n 张）');
    }

    final subParts = <String>[];
    if (acc.type == 'rc') subParts.add('积分账户 · 不计入净资产');
    // 充值卡押金：仍计入总资产，但不能当现金花。详情页单独说明可消费金额。
    if (acc.type == 'recharge' && acc.deposit > 0 && !hide) {
      final spendable = total - acc.deposit.toDouble();
      subParts.add('押金 ${symbolOf(code)}${fmtMoney(acc.deposit)} · '
          '可消费 ${symbolOf(code)}${fmtMoney(spendable > 0 ? spendable : 0)}');
    }
    final cp = '${acc.raw['counterparty'] ?? ''}';
    if (cp.isNotEmpty) subParts.add(cp);
    // 卡号 / FPS 只属于银行卡：储蓄卡与信用卡；理财、充值、积分等不展示
    final isBankCard = acc.type == 'fund' || acc.type == 'credit';
    final cardNo = '${acc.raw['cardNo'] ?? ''}'.replaceAll(RegExp(r'\s+'), '');
    if (isBankCard && cardNo.isNotEmpty) subParts.add('卡号 $cardNo');
    if (isCredit) {
      final exp = acc.cardExpiry;
      if (exp.isNotEmpty) subParts.add('有效期 $exp');
      final cvvVal = acc.cvv;
      // 隐藏金额模式下同样遮住 CVV，避免旁人看到
      if (cvvVal.isNotEmpty) subParts.add('CVV ${hide ? '****' : cvvVal}');
    }
    final fpsId = '${acc.raw['fpsId'] ?? ''}'.trim();
    if (acc.type == 'fund' && fpsId.isNotEmpty) subParts.add('FPS ID $fpsId');
    final due = '${acc.raw['dueDate'] ?? ''}';
    if (due.isNotEmpty) subParts.add('到期 $due');
    if (isCredit && !hide) {
      final usages = store
          .creditUtilizations()
          .where((u) => u.members.any((m) => m.id == acc.id))
          .toList();
      if (usages.isNotEmpty) {
        final u = usages.first;
        final s = symbolOf(u.cur);
        subParts.add(
            '额度 $s${fmtMoney(u.limitNative)} · 可用 $s${fmtMoney(u.available)}'
            '${u.members.length > 1 ? '（${u.members.length} 张共享）' : ''}');
      }
    }

    // 信用卡余额底层为负，界面按「当前欠款」正数展示；其他账户保留正负号。
    // 积分账户没有货币概念，只显示积分数。
    final amountText = hide
        ? '****'
        : acc.type == 'rc'
            ? '${total < 0 ? '-' : ''}${fmtMoney(total.abs(), decimals: 0)} 分'
            : isCredit
                ? '${symbolOf(code)}${fmtMoney(total.abs())}'
                : '${total < 0 ? '-' : ''}${symbolOf(code)}${fmtMoney(total.abs())}';
    final overpaid = isCredit && total > 0;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              iconTile(
                icon: acc.icon,
                fallback: acc.name.isEmpty ? '户' : acc.name,
                color: _hexOf(color),
                size: 44,
                radius: 13,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(acc.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: pal.label)),
              ),
              GestureDetector(
                onTap: _more,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                  child: Text(tr('更多'),
                      style: TextStyle(fontSize: 12, color: pal.secondary)),
                ),
              ),
            ],
          ),
          if (badges.isNotEmpty) ...[
            const SizedBox(height: 9),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final b in badges)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: pal.surfaceAlt,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(b,
                        style: TextStyle(fontSize: 10.5, color: pal.secondary)),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Text(
              acc.type == 'rc'
                  ? '积分余额'
                  : isCredit
                      ? (overpaid ? '溢缴款（$code）' : '当前欠款（$code）')
                      : '账户余额（$code）',
              style: TextStyle(fontSize: 11.5, color: pal.tertiary)),
          const SizedBox(height: 3),
          GestureDetector(
            onTap: () => _quickAdjust(code),
            behavior: HitTestBehavior.opaque,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Flexible(
                  child: Text(amountText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.8,
                          color: pal.label)),
                ),
                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child:
                      Icon(Icons.edit_outlined, size: 15, color: pal.tertiary),
                ),
              ],
            ),
          ),
          // 信用卡账期信息：本期应还 / 还款倒计时 / 未出账（下一期），
          // 让「当前欠款」之外的待还与未出账消费在详情页一眼可见。
          if (isCredit)
            Builder(builder: (_) {
              final st = store.creditStatement(acc, currency: code);
              if (st == null || (st.amount <= 0 && st.unbilled <= 0)) {
                return const SizedBox.shrink();
              }
              final stSym = symbolOf(st.currency);
              final hint = creditDueHint(acc.dueDay.toInt());
              return Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: pal.surfaceAlt,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (st.amount > 0)
                        Text(
                          '本期应还 ${hide ? '****' : '$stSym${fmtMoney(st.amount)}'}'
                          '${hint.isNotEmpty ? ' · $hint' : ''}',
                          style: TextStyle(
                              fontSize: 11.5, color: pal.secondary, height: 1.5),
                        ),
                      if (st.unbilled > 0)
                        Text(
                          '未出账 ${hide ? '****' : '$stSym${fmtMoney(st.unbilled)}'}（下一期）',
                          style: TextStyle(
                              fontSize: 11.5, color: pal.secondary, height: 1.5),
                        ),
                    ],
                  ),
                ),
              );
            }),
          if (subParts.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(subParts.join(' · '),
                style:
                    TextStyle(fontSize: 11, color: pal.tertiary, height: 1.5)),
          ],
          if (subs.length > 1) ...[
            const SizedBox(height: 10),
            Container(height: 0.5, color: pal.separator),
            for (final sub in subs)
              InkWell(
                onTap: () => _edit(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Row(
                    children: [
                      Container(
                        width: 30,
                        height: 22,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: pal.surfaceAlt,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                            acc.type == 'rc' ? '积分' : symbolOf(sub.code),
                            style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: pal.secondary)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(acc.type == 'rc' ? '积分' : sub.code,
                            style:
                                TextStyle(fontSize: 12, color: pal.tertiary)),
                      ),
                      Text(
                          hide
                              ? '****'
                              : acc.type == 'rc'
                                  ? '${fmtMoney(sub.balance.toDouble().abs(), decimals: 0)} 分'
                                  : '${symbolOf(sub.code)}${fmtMoney(sub.balance.toDouble().abs())}',
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color:
                                  sub.balance.toDouble() < 0 && acc.type != 'rc'
                                      ? pal.red
                                      : pal.label,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ])),
                    ],
                  ),
                ),
              ),
          ] else if ('${acc.raw['note'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('${acc.raw['note']}',
                style: TextStyle(fontSize: 11, color: pal.tertiary)),
          ],
        ],
      ),
    );
  }

  String? get _quickLabel {
    if (acc.type == 'credit') return '还款';
    if (acc.type == 'receivable') return '收款';
    if (acc.type == 'payable') return '付款';
    return null;
  }

  IconData? get _quickIcon {
    if (acc.type == 'credit') return Icons.credit_card;
    if (acc.type == 'receivable') return Icons.call_received;
    if (acc.type == 'payable') return Icons.call_made;
    return null;
  }

  /// 还款 / 收款 / 付款：选金额和对手账户，直接生成一笔账户转账。
  /// 之前只弹一句"去资产页左滑"，按钮形同虚设。
  Future<void> _quickSettle() async {
    // 信用卡还款单独走统一入口：按发卡地区 / 币种限制还款账户
    if (acc.type == 'credit') {
      final ok = await showQuickRepay(context, widget.controller, acc);
      if (ok && mounted) setState(() {});
      return;
    }
    final base = store.baseCurrency();
    final cur = acc.currency.isEmpty ? base : acc.currency;
    final sym = symbolOf(cur);
    final label = _quickLabel!;
    final due = store.accTotalIn(acc).abs();
    final amount = await appAskNumber(
      context,
      title: label,
      initial: due,
      prefix: sym,
    );
    if (amount == null || amount <= 0 || !mounted) return;

    final candidates = store.state.accounts
        .where((a) =>
            !a.hidden &&
            a.id != acc.id &&
            a.type != 'credit' &&
            a.type != 'payable' &&
            a.type != 'receivable')
        .toList();
    if (candidates.isEmpty) {
      showAppToast(context, '请先添加一个储蓄卡或现金账户');
      return;
    }
    final cashId = await showAppSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                    child: Row(
                      children: [
                        Text(
                            acc.type == 'receivable'
                                ? '收到哪个账户'
                                : '从哪个账户${acc.type == 'credit' ? '还款' : '付款'}',
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final a in candidates)
                          optionRow(
                            title: a.displayName,
                            sub:
                                '${symbolOf(a.currency.isEmpty ? base : a.currency)}'
                                '${fmtMoney(store.accTotalIn(a))}',
                            onTap: () => Navigator.pop(ctx, a.id),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ));
    if (cashId == null || !mounted) return;

    final receivable = acc.type == 'receivable';
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    store.addRecord(<String, dynamic>{
      'type': 'transfer',
      'amount': amount,
      'currency': cur,
      'accountId': receivable ? acc.id : cashId,
      'toAccountId': receivable ? cashId : acc.id,
      'note': acc.type == 'credit' ? '信用卡还款' : label,
      'date':
          '${n.year}-${two(n.month)}-${two(n.day)}T${two(n.hour)}:${two(n.minute)}',
      'excludeFromStats': true,
      'excludeFromBudget': true,
    });
    widget.controller.commit();
    if (!mounted) return;
    showAppToast(context, '已记录$label $sym${fmtMoney(amount.toDouble())}');
  }

  Widget _quickButton(String label, IconData icon) {
    return InkWell(
      onTap: _quickSettle,
      borderRadius: BorderRadius.circular(13),
      child: Container(
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: pal.surface,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: pal.tint),
            const SizedBox(width: 6),
            Text(label,
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: pal.tint)),
          ],
        ),
      ),
    );
  }

  // ---------- 按月流水 ----------

  /// 该笔记录对本账户余额的影响（正=流入，负=流出）。
  /// 按账户币种换算（对齐 Web flowDelta），与余额推算同口径。
  double _delta(Record r) {
    final accCur = store.accMain(acc);
    // RC 积分展示账单 / 其他 noBalance 记录只是凭证，不参与账户余额推算
    if (r.raw['noBalance'] == true || r.raw['rcCreditRecord'] == true) return 0;
    if (r.type == 'transfer' &&
        r.toAccountId == acc.id &&
        r.accountId != acc.id) {
      // 转入按实际到账金额计（toAmount 优先，否则扣手续费后的净额）
      final toCur = r.toCurrency ?? accCur;
      final received =
          r.toAmount ?? (r.amount - r.fee <= 0 ? 0 : r.amount - r.fee);
      return store.convert(received, toCur, accCur);
    }
    final amt = store.convert(r.amount, r.currency, accCur);
    if (r.type == 'income') return amt;
    // 优惠账单是抵减支出，对账户余额是流入
    if (r.isDiscount) return amt;
    return -amt;
  }

  Widget _monthBlock(
    String month,
    List<Record> recs,
    Map<String, double> balances,
  ) {
    final collapsed = _collapsedMonths.contains(month);
    final hide = store.state.hideAmounts;
    final symbol = symbolOf(store.accMain(acc));
    final isRc = acc.type == 'rc';
    // 积分账户用「分」作单位，不带货币符号；位数与顶部积分余额一致（整数）
    String moneyText(num v) =>
        isRc ? '${fmtMoney(v, decimals: 0)} 分' : '$symbol${fmtMoney(v)}';
    var inflow = 0.0, outflow = 0.0;
    final days = <String, List<Record>>{};
    final list = [...recs]..sort((a, b) => b.date.compareTo(a.date));
    for (final r in list) {
      // 统计口径与流水行 shownDelta 一致：RC 积分展示账单按自身金额计入流入，
      // 不再用 _delta 的 0（那只是为了避免重复计入账户余额）。
      final d =
          r.raw['rcCreditRecord'] == true ? r.amount.toDouble() : _delta(r);
      if (d >= 0) {
        inflow += d;
      } else {
        outflow -= d;
      }
      final key = r.date.length >= 10 ? r.date.substring(0, 10) : r.date;
      (days[key] ??= []).add(r);
    }
    for (final key in days.keys) {
      days[key]!.sort((a, b) => b.date.compareTo(a.date));
    }
    final y = int.tryParse(month.substring(0, 4)) ?? DateTime.now().year;
    final m = int.tryParse(month.substring(5, 7)) ?? 1;
    final lastDay = DateTime(y, m + 1, 0).day;
    // 信用卡按账单日切分后，分组 key 是出账月份，这里显示真实账期而不是自然月
    final periodMode = acc.type == 'credit' && acc.billDay >= 1;
    var rangeText =
        '${m.toString().padLeft(2, '0')}月01日 - ${m.toString().padLeft(2, '0')}月${lastDay.toString().padLeft(2, '0')}日';
    if (periodMode) {
      final rawDay = acc.billDay.toInt();
      final bd = rawDay.clamp(1, lastDay).toInt();
      final stDate = DateTime(y, m, bd);
      final prevLast = DateTime(y, m, 0).day;
      final prevBd = DateTime(y, m - 1, rawDay.clamp(1, prevLast).toInt());
      final start =
          acc.billInPeriod ? prevBd.add(const Duration(days: 1)) : prevBd;
      final end =
          acc.billInPeriod ? stDate : stDate.subtract(const Duration(days: 1));
      final dueDay = acc.dueDay.toInt();
      DateTime? due;
      if (dueDay >= 1) {
        due = DateTime(stDate.year, stDate.month, dueDay);
        if (!due.isAfter(stDate)) {
          due = DateTime(stDate.year, stDate.month + 1, dueDay);
        }
      }
      rangeText = '账期 ${start.month}月${start.day}日 - ${end.month}月${end.day}日'
          '${due == null ? '' : ' · ${due.month}月${due.day}日还款'}';
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        decoration: BoxDecoration(
            color: pal.surface, borderRadius: BorderRadius.circular(18)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            InkWell(
              onTap: () => setState(() {
                if (collapsed) {
                  _collapsedMonths.remove(month);
                } else {
                  _collapsedMonths.add(month);
                }
              }),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                child: Row(
                  children: [
                    Text(periodMode ? '$y年$m月账单' : '$y年$m月',
                        style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: pal.label)),
                    const Spacer(),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('流出：${hide ? '****' : moneyText(outflow)}',
                            style:
                                TextStyle(fontSize: 11, color: pal.secondary)),
                        const SizedBox(height: 2),
                        Text('流入：${hide ? '****' : moneyText(inflow)}',
                            style:
                                TextStyle(fontSize: 11, color: pal.secondary)),
                      ],
                    ),
                    const SizedBox(width: 6),
                    Icon(collapsed ? Icons.expand_more : Icons.expand_less,
                        size: 17, color: pal.tertiary),
                  ],
                ),
              ),
            ),
            if (!collapsed) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(rangeText,
                      style: TextStyle(fontSize: 10.5, color: pal.tertiary)),
                ),
              ),
              for (final day in days.keys) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
                  child: Text(dayLabel(day),
                      style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: pal.secondary,
                          fontFeatures: const [FontFeature.tabularFigures()])),
                ),
                for (var i = 0; i < days[day]!.length; i++) ...[
                  if (i > 0)
                    Divider(
                        height: 1,
                        thickness: 0.5,
                        color: pal.separator,
                        indent: 14,
                        endIndent: 14),
                  _recordRow(days[day]![i], balances[days[day]![i].id]),
                ],
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _recordRow(Record r, double? balanceAfter) {
    final hide = store.state.hideAmounts;
    final isTransfer = r.type == 'transfer';
    final isTarget =
        isTransfer && r.toAccountId == acc.id && r.accountId != acc.id;
    // 余额调整 / 账户创建：名称、图标、颜色统一走 recordFace，和账单页、详情页一致
    final face = recordFace(store, r);
    final delta = _delta(r);
    // RC 积分展示账单只用于展示，_delta 保持 0 以免重复计入余额 / 流入流出；
    // 但这一行的金额要按积分账单自身金额显示，否则「RC 预计积分 / RC 积分入账」永远显示 0 分。
    final isRcCredit = r.raw['rcCreditRecord'] == true;
    final shownDelta = isRcCredit ? r.amount.toDouble() : delta;
    // 金额与符号同用账户币种（对齐 Web flowRow）；积分账户用「分」不带货币符号
    final accSymbol = symbolOf(store.accMain(acc));
    final isRc = acc.type == 'rc';
    String amountText(num v) =>
        isRc ? '${fmtMoney(v, decimals: 0)} 分' : '$accSymbol${fmtMoney(v)}';
    // 储蓄卡 → 信用卡的转账本质是还款，标题统一走 recordFace 的「还款」；
    // 其余转账保留「转账转入 / 转账转出」的方位说明。
    final title = isTransfer
        ? (isRepaymentTransfer(store, r)
            ? face.name
            : (isTarget ? '转账转入' : '转账转出'))
        : face.name;
    final color = shownDelta >= 0 ? pal.posGreen : pal.red;
    final catColor = hexColor(face.color);

    final sub = <String>[];
    final time = r.date.length > 10 ? r.date.substring(11, 16) : '';
    if (time.isNotEmpty) sub.add(time);
    if (isTransfer) {
      final other = store.account(isTarget ? r.accountId : r.toAccountId);
      sub.add(isTarget
          ? '${other?.name ?? '外部账户'} → 本账户'
          : '本账户 → ${other?.name ?? '外部账户'}');
    } else if (r.note.isNotEmpty && !face.isSystem) {
      sub.add(r.note);
    }

    final balanceText = hide
        ? '****'
        : '余额 ${(balanceAfter ?? 0) < 0 ? '-' : ''}${amountText((balanceAfter ?? 0).abs())}';

    Future<void> openDetail() async {
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => RecordDetailPage(
          controller: widget.controller,
          recordId: r.id,
        ),
      ));
      if (mounted) setState(() {});
    }

    Future<void> editRecord() async {
      if (isRcCredit) {
        await editRcCreditPoints(context,
            controller: widget.controller, credit: r, onDone: () {
          if (mounted) setState(() {});
        });
        return;
      }
      await Navigator.of(context).push(MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => EditorPage(
          controller: widget.controller,
          defaultMonth: r.monthKey,
          record: r,
        ),
      ));
      if (mounted) setState(() {});
    }

    Future<void> deleteRecord() async {
      if (isRcCredit) {
        await deleteRcCreditBill(context,
            controller: widget.controller, credit: r, onDone: () {
          if (mounted) setState(() {});
        });
        return;
      }
      final purchaseHint = benefitPurchaseDeleteHint(store, r);
      final ok = await askConfirm(
          context, '删除这笔账单？', purchaseHint ?? '删除后不可恢复；账户余额同步还原。',
          okText: '删除');
      if (ok != true || !mounted) return;
      store.deleteRecord(r.id);
      widget.controller.commit();
      setState(() {});
    }

    return SwipeActions(
      backgroundColor: pal.surface,
      onTap: openDetail,
      actions: [
        // 股票当日盈亏由系统自动生成，不提供编辑 / 删除入口；
        // RC 积分入账账单可改积分 / 删除，改少或删除的积分退回未到账 RC。
        if (r.raw['stockPnl'] != true) ...[
          SwipeAct(
            label: isRcCredit ? '改积分' : '编辑',
            icon: isRcCredit ? Icons.tune : Icons.edit_outlined,
            color: pal.tint,
            onTap: editRecord,
          ),
          SwipeAct(
            label: '删除',
            icon: Icons.delete_outline,
            color: pal.red,
            onTap: deleteRecord,
          ),
        ],
      ],
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: r.raw['stockPnl'] == true ? null : deleteRecord,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  iconTile(
                    icon: face.icon,
                    fallback: title.isEmpty ? '记' : title.substring(0, 1),
                    color: _hexOf(catColor),
                    size: 32,
                    radius: 10,
                    glyphScale: 0.56,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: pal.label)),
                        if (sub.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(sub.join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 10.5, color: pal.tertiary)),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                          hide
                              ? '****'
                              : '${shownDelta >= 0 ? '+' : '-'}${amountText(shownDelta.abs())}',
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: color,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ])),
                      // 积分账户流水的余额与下方积分详情重复，不显示
                      if (!isRc) ...[
                        const SizedBox(height: 2),
                        Text(balanceText,
                            style: TextStyle(
                                fontSize: 10,
                                color: pal.tertiary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ])),
                      ],
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Color _detailColor(String type) {
    switch (type) {
      case 'credit':
        return pal.red;
      case 'receivable':
        return pal.green;
      case 'payable':
        return pal.orange;
      case 'rc':
        return const Color(0xFFAF52DE);
      default:
        return pal.tint;
    }
  }

  String _nowMonth() {
    final n = DateTime.now();
    return '${n.year}-${n.month.toString().padLeft(2, '0')}';
  }

  Future<void> _addRecord() async {
    await Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => EditorPage(
        controller: widget.controller,
        defaultMonth: _nowMonth(),
        preset: {'accountId': acc.id},
      ),
    ));
    if (mounted) setState(() {});
  }

  /// 权益账户右上角的「+」：添加卡券包（不是记一笔消费）。
  /// 新增时把当前账户设为默认所属权益账户；付款账户单独选择。
  Future<void> _addBenefitPkg() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => BenefitFormPage(
        controller: widget.controller,
        presetCardId: acc.id,
      ),
    ));
    if (mounted) setState(() {});
  }

  void _more() {
    showOptionDialog<void>(
      context: context,
      bare: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                children: [
                  SheetOptionCard(
                    title: '编辑账户信息',
                    fullWidth: true,
                    solid: true,
                    onTap: () {
                      Navigator.pop(ctx);
                      _edit();
                    },
                  ),
                  const SizedBox(height: 6),
                  SheetOptionCard(
                    title: acc.hidden ? '取消隐藏' : '隐藏账户',
                    fullWidth: true,
                    solid: true,
                    onTap: () {
                      store.setAccountHidden(acc.id, !acc.hidden);
                      widget.controller.commit();
                      Navigator.pop(ctx);
                      Navigator.pop(context);
                    },
                  ),
                  const SizedBox(height: 6),
                  SheetOptionCard(
                    title: acc.archived ? '恢复归档账户' : '归档账户',
                    fullWidth: true,
                    solid: true,
                    onTap: () async {
                      Navigator.pop(ctx);
                      if (!acc.archived) {
                        final ok = await appConfirm(context, '归档「${acc.name}」？',
                            '归档后不计入总资产和净资产，也不能用于新记账；账户余额和历史账单保留，可随时恢复。',
                            okText: '归档', cancelText: '取消');
                        if (ok != true || !mounted) return;
                      }
                      store.updateAccount(acc.id, {'archived': !acc.archived});
                      widget.controller.commit();
                      if (mounted) Navigator.pop(context);
                    },
                  ),
                  const SizedBox(height: 6),
                  SheetOptionCard(
                    title: '删除账户',
                    danger: true,
                    fullWidth: true,
                    solid: true,
                    onTap: () async {
                      Navigator.pop(ctx);
                      if (!mounted) return;
                      final deleted = await deleteAccountFlow(
                          context, widget.controller, acc);
                      if (deleted && mounted) Navigator.pop(context);
                    },
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
              child: SheetCancelButton(
                  solid: true, onTap: () => Navigator.pop(ctx)),
            ),
          ],
        ),
      ),
    );
  }

  /// 点击金额：只弹「输入框 + 计算器」快速调整余额，不再跳完整编辑表单。
  /// 信用卡按欠款/溢缴款口径处理，其他账户直接按账户余额处理。
  Future<void> _quickAdjust(String code) async {
    final isCredit = acc.type == 'credit';
    final current = store.accTotalIn(acc, code);
    // 输入口径（用户约定）：负数=溢缴款、正数=欠款。底层存储恰好相反
    // （欠款存负、溢缴存正），故信用卡回显/换算都取反，保持口径一致：
    //   欠款 -3000 → 回显 +3000；输入 +3000 → 存 -3000
    //   溢缴 +500  → 回显 -500；  输入 -500  → 存 +500
    final overpaid = isCredit && current > 0;
    final entered = await appAskNumber(
      context,
      title: acc.type == 'rc'
          ? '调整积分余额'
          : isCredit
              ? (overpaid ? '调整溢缴款金额' : '调整当前欠款')
              : '调整账户余额',
      initial: isCredit ? -current : current,
      prefix: acc.type == 'rc' ? '' : symbolOf(code),
      // 仅信用卡允许输入负数（负=溢缴款、正=欠款），其余金额弹层不允许
      allowNegative: isCredit,
    );
    if (entered == null || !mounted) return;
    // 底层信用卡欠款存负数；其他账户保留正负号
    final wantTotal = isCredit ? -entered : entered;
    final others = store.accSubs(acc).where((s) => s.code != code).fold<double>(
        0.0, (t, s) => t + store.accConvert(acc, s.balance, s.code, code));
    store.applyBalanceTargets(acc, {code: wantTotal - others});
    widget.controller.commit();
    if (mounted) setState(() {});
  }

  /// 编辑表单：保存后原地刷新详情（对齐 Web 编辑完回到账户详情）
  Future<void> _edit() async {
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => AccountFormSheet(
            controller: widget.controller, account: acc, fullPage: true),
      ),
    );
    if (result == null || !mounted) return;
    if (result['delete'] == true) {
      final deleted = await deleteAccountFlow(context, widget.controller, acc);
      if (deleted && mounted) Navigator.pop(context);
      return;
    }
    // 余额不再直接覆盖：统一走带留痕的保存（差额记「余额调整」流水）。
    // 原先只有本页有这段逻辑，隐藏账户页 / 账户管理页是直改余额的。
    store.updateAccountWithBalanceTrace(acc.id, result);
    widget.controller.commit();
    setState(() {});
  }
}
