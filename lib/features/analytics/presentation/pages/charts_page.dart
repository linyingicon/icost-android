import 'package:flutter/material.dart';

import 'package:youshu_app/shared/theme/app_colors.dart';

import 'package:youshu_app/shared/widgets/common.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart' hide Category;
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/datasources/stats_background.dart';
import 'package:youshu_app/features/analytics/presentation/pages/cashflow_page.dart';
import 'package:youshu_app/shared/widgets/charts/charts.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/features/dashboard/presentation/pages/review_page.dart';
import 'package:youshu_app/features/automation/presentation/pages/subscription_page.dart';
import 'package:youshu_app/features/analytics/presentation/pages/tag_stats_page.dart';
import 'package:youshu_app/features/finance_center/presentation/finance_feature_registry.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/finance_center_page.dart';
import 'package:youshu_app/shared/widgets/visible_tab.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

class ChartsPage extends StatefulWidget {
  final AppController controller;
  ChartsPage({super.key, required this.controller});

  @override
  State<ChartsPage> createState() => ChartsPageState();
}

class ChartsPageState extends State<ChartsPage>
    with VisibleTabMixin<ChartsPage> {
  String _type = 'expense';
  String _range = '月'; // 日 / 周 / 月 / 年 / 全部 / 范围
  /// 当前查看的周期锚点：周 / 年 / 月都基于它前后切换
  DateTime _cursor = DateTime.now();
  late String _month = nowMonth();

  /// P2 C9：报表账户 / 分类范围筛选。空集合表示不限制。
  /// 与日/周/月/年/全部/范围维度独立叠加，维度切换时保留筛选。
  final Set<String> _accountFilter = <String>{};
  final Set<String> _categoryFilter = <String>{};

  /// P2 C11：大账本（>2 万条）收支汇总走后台 isolate，避免阻塞 UI。
  /// 后台结果成功时覆盖汇总卡数字；失败时保留首帧的同步结果（仅阈值内才会
  /// 走同步，大账本首帧用 0 占位，绝不在后台失败后回主线程重算大批数据）。
  Summary? _bgSummary;
  int _bgRecordsHash = -1;

  /// 超过该条数启用后台统计
  static const int _bgStatsThreshold = 20000;

  @override
  void initState() {
    super.initState();
    // 图表页此前依赖 AppShell 重建带动刷新；AppShell 改为按需重建后，
    // 这里自行监听 controller，可见时刷新、隐藏时打脏标记（见 VisibleTabMixin）。
    widget.controller.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() => refreshIfVisible();

  String get _monthKey =>
      '${_cursor.year}-${_cursor.month.toString().padLeft(2, '0')}';

  /// 本周起点：读取「时间设置」里的每周起始日（0=周日，1=周一）。
  /// 之前硬编码周一起，导致用户设置周日后统计区间仍然错位。
  DateTime get _weekStart {
    final ws = widget.controller.store?.state.settings.weekStart ?? 1;
    final startDay = ws == 0 ? 7 : 1;
    final offset = (_cursor.weekday - startDay) % 7;
    return DateTime(_cursor.year, _cursor.month, _cursor.day - offset);
  }

  /// 周 / 月 / 年按当前区间前后切换
  void _shiftPeriod(int dir) => setState(() {
        switch (_range) {
          case '日':
            _cursor = _cursor.add(Duration(days: dir));
            break;
          case '周':
            _cursor = _cursor.add(Duration(days: 7 * dir));
            break;
          case '年':
            _cursor = DateTime(_cursor.year + dir, _cursor.month, _cursor.day);
            break;
          default:
            _cursor = DateTime(_cursor.year, _cursor.month + dir, 1);
        }
        _month = _monthKey;
      });

  String _periodLabel() {
    if (_range == '日') {
      final now = DateTime.now();
      final same = _cursor.year == now.year &&
          _cursor.month == now.month &&
          _cursor.day == now.day;
      if (same) return '今天';
      return '${_cursor.month}/${_cursor.day}';
    }
    if (_range == '周') {
      final ws = _weekStart;
      final we = ws.add(const Duration(days: 6));
      final now = DateTime.now();
      final thisWs = DateTime(now.year, now.month, now.day - (now.weekday - 1));
      if (ws.isAtSameMomentAs(thisWs)) return '本周';
      return '${ws.month}/${ws.day} - ${we.month}/${we.day}';
    }
    if (_range == '年') return '${_cursor.year} 年';
    return monthLabel(_month);
  }

  // 「范围」tab 的起止日期（默认近 7 天，对齐 Web statRangeKeys）
  late String _rangeFrom =
      _dayKey(DateTime.now().subtract(const Duration(days: 6)));
  late String _rangeTo = _dayKey(DateTime.now());

  String _dayKey(DateTime d) => _dateKey(d);
  DateTime _dayOf(String key) => DateTime.parse('${key}T00:00:00');
  int get _rangeDays {
    final n = _dayOf(_rangeTo).difference(_dayOf(_rangeFrom)).inDays + 1;
    return n < 1 ? 1 : n;
  }

  /// 点起止日期按钮弹日期选择，改后保证 from <= to（对齐 Web pickRangeEnd）
  Future<void> _pickRangeDate(bool isFrom) async {
    final cur = isFrom ? _dayOf(_rangeFrom) : _dayOf(_rangeTo);
    final picked = await showAppDatePicker(
      context: context,
      initialDate: cur,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    final key = _dayKey(picked);
    setState(() {
      if (isFrom) {
        _rangeFrom = key;
        if (_rangeFrom.compareTo(_rangeTo) > 0) _rangeTo = _rangeFrom;
      } else {
        _rangeTo = key;
        if (_rangeTo.compareTo(_rangeFrom) < 0) _rangeFrom = _rangeTo;
      }
    });
  }

  Widget _rangeDateButton(String key, bool isFrom) {
    final parts = key.split('-');
    final label = '${parts[1]}/${parts[2]}';
    return GestureDetector(
      onTap: () => _pickRangeDate(isFrom),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: pal.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: pal.label)),
            const SizedBox(width: 2),
            Icon(Icons.keyboard_arrow_down, size: 14, color: pal.secondary),
          ],
        ),
      ),
    );
  }

  /// 左右平移整个范围 N 天（对齐 Web shiftStat custom）
  void _shiftRange(int dir) {
    setState(() {
      final n = _rangeDays;
      _rangeFrom = _dayKey(_dayOf(_rangeFrom).add(Duration(days: dir * n)));
      _rangeTo = _dayKey(_dayOf(_rangeTo).add(Duration(days: dir * n)));
    });
  }

  // ---- 供测试读取/驱动的范围接口（无副作用暴露）----
  String get rangeFrom => _rangeFrom;
  String get rangeTo => _rangeTo;
  int get rangeDays => _rangeDays;
  void setRangeForTest(String from, String to) => setState(() {
        _rangeFrom = from;
        _rangeTo = to;
      });
  void applyFromForTest(String from) => setState(() {
        _rangeFrom = from;
        if (_rangeFrom.compareTo(_rangeTo) > 0) _rangeTo = _rangeFrom;
      });
  void shiftForTest(int dir) => _shiftRange(dir);
  List<Record> recordsForTest() => _rangeRecords(widget.controller.store!);

  /// P2 C9：测试入口——设置账户 / 分类范围筛选
  void setScopeForTest({Set<String>? accounts, Set<String>? categories}) {
    setState(() {
      if (accounts != null) {
        _accountFilter.clear();
        _accountFilter.addAll(accounts);
      }
      if (categories != null) {
        _categoryFilter.clear();
        _categoryFilter.addAll(categories);
      }
    });
  }

  // 分类色板统一到 common.dart（图表页与回顾页共用，随深浅色切换）
  List<Color> get _palette => chartPalette();

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return SizedBox.shrink();
    final symbol = symbolOf(store.baseCurrency());
    final inRangeRecords = _rangeRecords(store);
    final stat = store.statRecords(inRangeRecords);
    var sum = store.summary(stat);
    // P2 C11：大账本统计走后台 isolate，不阻塞 UI。
    _maybeComputeBackgroundStats(store, inRangeRecords);
    if (inRangeRecords.length > _bgStatsThreshold && _bgSummary != null) {
      sum = _bgSummary!;
    }
    final cats = _categoryBreakdown(store, stat);
    final total = cats.fold<double>(0.0, (a, c) => a + c.value);
    final trend = store.netTrend(6, DateTime.now());
    final acctSlices = _accountBreakdown(store, stat);
    final acctTotal = acctSlices.fold<double>(0.0, (a, c) => a + c.value);
    final st = store.state.settings;

    return SafeArea(
      bottom: false,
      child: TabLargeTitlePage(
        title: '统计',
        collapseAt: 140,
        header: Padding(
          padding: const EdgeInsets.only(left: 16, right: 16),
          child: Padding(
            padding: EdgeInsets.fromLTRB(4, 10, 4, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Spacer(),
                    // 月度回顾：与右上角头像同一套圆形浅底样式，成对不突兀
                    tabRoundAction(
                      Icons.article_outlined,
                      () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) =>
                              ReviewPage(controller: widget.controller))),
                      tooltip: '月度回顾',
                    ),
                    // 右上角悬浮头像的避让位（否则头像会压住这个按钮）
                    const SizedBox(width: 44),
                  ],
                ),
                const SizedBox(height: 8),
                Text(tr('统计'),
                    style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                        color: pal.label)),
                const SizedBox(height: 12),
                // 周 / 月 / 年 / 全部 / 范围 分段控件
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                      color: pal.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: pal.separator.withValues(alpha: 0.7),
                          width: 0.6)),
                  child: Row(
                    children: [
                      for (final r in ['日', '周', '月', '年', '全部', '范围'])
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setState(() => _range = r),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: _range == r
                                    ? pal.surface
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(9),
                                boxShadow: _range == r
                                    ? [
                                        BoxShadow(
                                            color: Colors.black
                                                .withValues(alpha: 0.06),
                                            blurRadius: 4)
                                      ]
                                    : null,
                              ),
                              child: Center(
                                child: Text(r,
                                    style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: _range == r
                                            ? FontWeight.w600
                                            : FontWeight.normal,
                                        color: _range == r
                                            ? pal.label
                                            : pal.secondary)),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (_range != '全部' && _range != '范围')
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      navArrow(Icons.chevron_left, () => _shiftPeriod(-1)),
                      Text(_periodLabel(),
                          style: TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600)),
                      navArrow(Icons.chevron_right, () => _shiftPeriod(1)),
                    ],
                  )
                else if (_range == '范围')
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        navArrow(Icons.chevron_left, () => _shiftRange(-1)),
                        _rangeDateButton(_rangeFrom, true),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Text('~',
                              style: TextStyle(
                                  fontSize: 14, color: pal.secondary)),
                        ),
                        _rangeDateButton(_rangeTo, false),
                        navArrow(Icons.chevron_right, () => _shiftRange(1)),
                      ],
                    ),
                  ),
                // P2 C9：账户 / 分类范围筛选（与日/周/月/年维度叠加）
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _scopeChip(
                      icon: Icons.account_balance_wallet_outlined,
                      label: _accountFilter.isEmpty
                          ? '全部账户'
                          : '账户 ${_accountFilter.length}',
                      active: _accountFilter.isNotEmpty,
                      onTap: _pickAccountScope,
                    ),
                    const SizedBox(width: 8),
                    _scopeChip(
                      icon: Icons.category_outlined,
                      label: _categoryFilter.isEmpty
                          ? '全部分类'
                          : '分类 ${_categoryFilter.length}',
                      active: _categoryFilter.isNotEmpty,
                      onTap: _pickCategoryScope,
                    ),
                    if (_accountFilter.isNotEmpty || _categoryFilter.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: GestureDetector(
                          onTap: () => setState(() {
                            _accountFilter.clear();
                            _categoryFilter.clear();
                          }),
                          child: Text('清除',
                              style: TextStyle(fontSize: 12, color: pal.tint)),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        children: [
          // ① 本期结余汇总卡（对齐 Web 顶部汇总）
          if (st.chartCardOn('summary')) _summaryCard(symbol, sum, store),

          // ② 洞察入口卡（对齐 Web：订阅扣款 / 现金流预测 / 月度回顾 / 标签统计）
          _insightEntryCard(),

          // 高频财务工具直接展示在统计页；显隐由设置页统一控制。
          _financeQuickCard(),

          // ③ 本期洞察卡：最大分类 / 笔数 / 日均 / 单笔最大
          if (st.chartCardOn('insight'))
            _insightCard(store, stat, cats, symbol),

          // ④ 趋势分析柱状图（按天/期分组）
          if (st.chartCardOn('trend')) _trendBarCard(store, symbol, stat),

          // ⑤ 分类占比（环形图 + 图例）
          if (st.chartCardOn('cat'))
            _card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _cardTitle('分类占比'),
                      const Spacer(),
                      _seg('expense', '支出'),
                      const SizedBox(width: 6),
                      _seg('income', '收入'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DonutChart(
                        sections: [
                          for (var i = 0; i < cats.length; i++)
                            DonutSection(cats[i].name, cats[i].value,
                                _palette[i % _palette.length]),
                        ],
                        centerTop: _type == 'expense' ? '本期支出' : '本期收入',
                        centerBottom:
                            '${cats.isEmpty ? 0 : (cats.first.value / (total == 0 ? 1 : total) * 100).round()}%',
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          children: [
                            for (var i = 0; i < cats.length && i < 5; i++)
                              _legendRow(
                                cats[i].name,
                                _palette[i % _palette.length],
                                total == 0 ? 0 : cats[i].value / total,
                                symbol + fmtMoney(cats[i].value),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

          // ⑥ 分类排行
          if (st.chartCardOn('rank'))
            _card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _cardTitle('分类排行'),
                  const SizedBox(height: 6),
                  if (cats.isEmpty)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: emptyState(
                          icon: Icons.bar_chart_outlined,
                          title: '本期还没有数据',
                          pad: 30),
                    ),
                  for (var i = 0; i < cats.length; i++)
                    _rankRow(i + 1, cats[i].name, cats[i].value, total, i,
                        maxValue: cats.isEmpty ? 1 : cats.first.value),
                ],
              ),
            ),

          // ⑦ 账户支出占比
          if (st.chartCardOn('acc'))
            _card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _cardTitle(_type == 'expense' ? '账户支出占比' : '账户收入占比'),
                  const SizedBox(height: 6),
                  if (acctSlices.isEmpty)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: emptyState(
                          icon: Icons.bar_chart_outlined,
                          title: '本期还没有数据',
                          pad: 30),
                    ),
                  for (var i = 0; i < acctSlices.length; i++)
                    _rankRow(i + 1, acctSlices[i].name, acctSlices[i].value,
                        acctTotal, i,
                        maxValue:
                            acctSlices.isEmpty ? 1 : acctSlices.first.value,
                        accountTone: true),
                ],
              ),
            ),

          // ⑦ 净资产趋势（保留）
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('净资产趋势'),
                    style: TextStyle(fontSize: 13, color: pal.secondary)),
                const SizedBox(height: 4),
                Text('$symbol${fmtMoney(trend.isEmpty ? 0 : trend.last.value)}',
                    style:
                        TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                TrendChart(
                  values: [for (final t in trend) t.value],
                  labels: [for (final t in trend) t.label],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _card({required Widget child}) => Container(
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: BorderRadius.circular(kRadiusCard)),
        child: child,
      );

  /// 卡片标题：全图表页统一 15 / w600，和「我的」页卡片标题同档
  Widget _cardTitle(String text) => Text(text,
      style: TextStyle(
          fontSize: 15, fontWeight: FontWeight.w600, color: pal.label));

  /// 高频财务功能区：具体入口直接放在统计页，设置页只控制显隐。
  Widget _financeQuickCard() {
    final store = widget.controller.store;
    if (store == null) return const SizedBox.shrink();

    final byId = {for (final f in kFinanceFeatures) f.id: f};
    final features = <FinanceFeature>[
      for (final id in kFinanceQuickFeatureIds)
        if (byId[id] != null && store.financeFeatureEnabled(id)) byId[id]!,
    ];
    if (features.isEmpty) return const SizedBox.shrink();

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _cardTitle('财务工具'),
              const Spacer(),
              TextButton(
                onPressed: () {
                  Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) =>
                          FinanceCenterPage(controller: widget.controller)));
                },
                child: Text(tr('全部功能'),
                    style: const TextStyle(fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 12,
            children: [
              for (final feature in features)
                _financeQuickTile(feature),
            ],
          ),
        ],
      ),
    );
  }

  Widget _financeQuickTile(FinanceFeature feature) {
    final color = feature.color(pal);
    return SizedBox(
      width: 72,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => feature.open(context, widget.controller),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(feature.icon, size: 20, color: color),
              ),
              const SizedBox(height: 6),
              Text(
                feature.shortTitle,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 10.5,
                    height: 1.2,
                    color: pal.label,
                    fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 洞察入口卡：对齐 Web 首屏，订阅扣款 / 现金流预测 / 月度回顾 / 标签统计
  Widget _insightEntryCard() {
    final rows = [
      (
        Icons.autorenew,
        '订阅与固定扣款',
        '找出每月固定扣款，可一键转周期账单',
        () {
          Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => SubscriptionPage(controller: widget.controller)));
        }
      ),
      (
        Icons.show_chart,
        '现金流预测',
        '未来 30 / 60 天余额曲线与最紧张的一天',
        () {
          Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => CashflowPage(controller: widget.controller)));
        }
      ),
      (
        Icons.pie_chart_outline,
        '月度 / 年度回顾',
        '一屏看完收支、Top 5、账户净变化，可导出长图',
        () {
          Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => ReviewPage(controller: widget.controller)));
        }
      ),
      (
        Icons.sell_outlined,
        '标签统计',
        '按标签看支出，如「出差」「装修」',
        () {
          Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => TagStatsPage(controller: widget.controller)));
        }
      ),
    ];
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _cardTitle('洞察'),
              const Spacer(),
              Text(tr('记完之后的自动化'),
                  style: TextStyle(fontSize: 11, color: pal.tertiary)),
            ],
          ),
          const SizedBox(height: 6),
          for (final r in rows)
            GestureDetector(
              onTap: r.$4,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                          color: pal.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                              color: pal.separator.withValues(alpha: 0.7),
                              width: 0.6)),
                      child: Icon(r.$1, size: 17, color: pal.tint),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(r.$2,
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: pal.label)),
                          const SizedBox(height: 2),
                          Text(r.$3,
                              style: TextStyle(
                                  fontSize: 10.5, color: pal.secondary)),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, size: 16, color: pal.tertiary),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 本期结余 + 上期对比（环比）
  Widget _summaryCard(String symbol, Summary s, Store store) {
    final prev = _previousSummary(store);
    double pct(double cur, double base) {
      if (base == 0) return 0;
      return (cur - base) / base.abs() * 100;
    }

    final balDelta = pct(s.balance, prev.balance);
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('本期结余'),
              style: TextStyle(fontSize: 12, color: pal.secondary)),
          const SizedBox(height: 4),
          Text('${s.balance < 0 ? '-' : ''}$symbol${fmtMoney(s.balance.abs())}',
              style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.6)),
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(balDelta >= 0 ? Icons.arrow_upward : Icons.arrow_downward,
                  size: 12, color: balDelta >= 0 ? pal.green : pal.red),
              Text(' ${balDelta.abs().toStringAsFixed(0)}%',
                  style: TextStyle(
                      fontSize: 11,
                      color: balDelta >= 0 ? pal.green : pal.red)),
              Text(tr(' 较上期'),
                  style: TextStyle(fontSize: 11, color: pal.tertiary)),
              const SizedBox(width: 12),
              _yoyWidget(symbol, s, store, pct),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                  child:
                      _miniStat('总支出', symbol + fmtMoney(s.expense), pal.red)),
              const SizedBox(width: 12),
              Expanded(
                  child:
                      _miniStat('总收入', symbol + fmtMoney(s.income), pal.green)),
            ],
          ),
        ],
      ),
    );
  }

  /// 同比：与去年同期结余对比。
  Widget _yoyWidget(String symbol, Summary s, Store store,
      double Function(double, double) pct) {
    final ly = _yearAgoSummary(store);
    if (ly == null) return const SizedBox.shrink();
    final delta = pct(s.balance, ly.balance);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(delta >= 0 ? Icons.arrow_upward : Icons.arrow_downward,
            size: 12, color: delta >= 0 ? pal.green : pal.red),
        Text(' ${delta.abs().toStringAsFixed(0)}%',
            style: TextStyle(
                fontSize: 11, color: delta >= 0 ? pal.green : pal.red)),
        Text(tr(' 同比去年'), style: TextStyle(fontSize: 11, color: pal.tertiary)),
      ],
    );
  }

  Widget _miniStat(String label, String value, Color color) => Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: pal.separator.withValues(alpha: 0.7), width: 0.6)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 11, color: pal.secondary)),
            const SizedBox(height: 4),
            Text(value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: color,
                    fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ),
      );

  /// 本期洞察：最大分类 / 笔数 / 日均 / 单笔最大
  Widget _insightCard(Store store, List<Record> stat,
      List<({String name, double value})> cats, String symbol) {
    final biggest = cats.isEmpty ? null : cats.first;
    final count = stat.length;
    final days = _daysInRange();
    // 日均 / 单笔最大只看真实支出，不把收入和优惠折进来
    final expenseOnly =
        stat.where((r) => r.type == 'expense' && !r.isDiscount).toList();
    final dailyAvg = days > 0
        ? expenseOnly.fold<double>(0.0, (a, r) => a + store.statBaseOf(r)) /
            days
        : 0;
    double maxOne = 0;
    for (final r in expenseOnly) {
      final v = store.statBaseOf(r);
      if (v > maxOne) maxOne = v;
    }
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle('本期洞察'),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                  child: _insightCell('最大分类', biggest?.name ?? '—', pal.tint)),
              Expanded(child: _insightCell('记账笔数', '$count 笔', pal.orange)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                  child: _insightCell(
                      '日均支出', symbol + fmtMoney(dailyAvg), pal.secondary)),
              Expanded(
                  child:
                      _insightCell('单笔最大', symbol + fmtMoney(maxOne), pal.red)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _insightCell(String label, String value, Color color) => Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: pal.separator.withValues(alpha: 0.7), width: 0.6)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 10, color: pal.secondary)),
            const SizedBox(height: 4),
            Text(value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: color,
                    fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ),
      );

  /// 趋势分析柱状图（按范围内天数分组，近 N 期）
  Widget _trendBarCard(Store store, String symbol, List<Record> stat) {
    final groups = _barGroups(stat, store);
    final exp = [for (final g in groups) g.$2];
    final inc = [for (final g in groups) g.$3];
    final labels = [for (final g in groups) g.$1];
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle('趋势分析'),
          const SizedBox(height: 4),
          Row(
            children: [
              Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                      color: pal.red, borderRadius: BorderRadius.circular(2))),
              const SizedBox(width: 4),
              Text(tr('支出'),
                  style: TextStyle(fontSize: 10, color: pal.secondary)),
              const SizedBox(width: 10),
              Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                      color: pal.posGreen,
                      borderRadius: BorderRadius.circular(2))),
              const SizedBox(width: 4),
              Text(tr('收入'),
                  style: TextStyle(fontSize: 10, color: pal.secondary)),
            ],
          ),
          const SizedBox(height: 8),
          if (exp.isEmpty ||
              (exp.fold<double>(0, (a, b) => a + b) == 0 &&
                  inc.fold<double>(0, (a, b) => a + b) == 0))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: emptyState(
                  icon: Icons.bar_chart_outlined, title: '本期还没有数据', pad: 24),
            )
          else
            BarChart(expense: exp, income: inc, labels: labels, height: 150),
        ],
      ),
    );
  }

  Widget _seg(String type, String label) {
    final on = _type == type;
    return GestureDetector(
      onTap: () => setState(() => _type = type),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: on ? pal.blueSoft : pal.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(label,
            style:
                TextStyle(fontSize: 12, color: on ? pal.tint : pal.secondary)),
      ),
    );
  }

  Widget _legendRow(String name, Color color, double ratio, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Expanded(
              child: Text(name,
                  style: TextStyle(fontSize: 12),
                  overflow: TextOverflow.ellipsis)),
          Text('${(ratio * 100).toStringAsFixed(0)}%',
              style: TextStyle(fontSize: 11, color: pal.secondary)),
          const SizedBox(width: 8),
          Text(value,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  Widget _rankRow(int index, String name, double value, double total, int i,
      {required double maxValue, bool accountTone = false}) {
    final ratio = total == 0 ? 0.0 : value / total;
    final barRatio = maxValue == 0 ? 0.0 : value / maxValue;
    final color = accountTone ? pal.tint : _palette[i % _palette.length];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(7)),
            child: Text('$index',
                style: TextStyle(
                    fontSize: 10, color: color, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                        child: Text(name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w500))),
                    const SizedBox(width: 6),
                    Text(fmtMoney(value), style: TextStyle(fontSize: 12)),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 34,
                      child: Text('${(ratio * 100).toStringAsFixed(0)}%',
                          textAlign: TextAlign.right,
                          style: TextStyle(fontSize: 10, color: pal.secondary)),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: barRatio.clamp(0.0, 1.0),
                    minHeight: 3,
                    backgroundColor: pal.bg,
                    valueColor: AlwaysStoppedAnimation<Color>(color),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---- 数据计算 ----

  /// P2 C9：按账户 / 分类范围过滤（空集合表示不限制）。
  List<Record> _applyScopeFilter(List<Record> recs) {
    if (_accountFilter.isEmpty && _categoryFilter.isEmpty) return recs;
    return recs.where((r) {
      if (_accountFilter.isNotEmpty &&
          !_accountFilter.contains(r.accountId) &&
          !_accountFilter.contains(r.toAccountId)) {
        return false;
      }
      if (_categoryFilter.isNotEmpty && !_categoryFilter.contains(r.catId)) {
        // 二级分类：命中其父分类也算在范围内
        final parent = store_catParent(r.catId);
        if (parent == null || !_categoryFilter.contains(parent)) return false;
      }
      return true;
    }).toList();
  }

  /// 分类 → 父分类（用于 C9 分类范围筛选包含二级分类）
  String? store_catParent(String catId) {
    final store = widget.controller.store;
    if (store == null) return null;
    final cat = store.state.categoryById[catId];
    final p = cat?.parentId;
    return (p == null || p.isEmpty) ? null : p;
  }

  /// P2 C11：大账本（>2 万条）在后台 isolate 计算收支汇总。
  /// 只在记录集合变化时触发一次，后台失败时保留首帧同步结果，不回主线程重算。
  void _maybeComputeBackgroundStats(Store store, List<Record> recs) {
    if (recs.length <= _bgStatsThreshold) {
      // 切回小账本时清掉后台结果，避免沿用旧的大账本汇总
      if (_bgSummary != null) {
        _bgSummary = null;
        _bgRecordsHash = -1;
      }
      return;
    }
    final lastId = recs.isEmpty ? '' : recs.last.id;
    final hash = Object.hash(recs.length, lastId, _range, _monthKey);
    if (hash == _bgRecordsHash) return;
    _bgRecordsHash = hash;
    final args = StatsArgs(
      records: [for (final r in recs) Map<String, dynamic>.from(r.raw)],
      base: store.baseCurrency(),
      rates: {
        for (final e in store.state.settings.rates.entries)
          e.key: e.value.toDouble()
      },
      autoRates: {
        for (final e in (store.state.settings.autoRates?['rates']
                    as Map<String, dynamic>?)
                ?.entries ??
            const <MapEntry<String, dynamic>>[])
          e.key: (e.value as num).toDouble()
      },
      pendingIds: store.pendingParentIds(),
    );
    computeStatsAsync(args).then((bg) {
      if (!mounted) return;
      setState(() {
        _bgSummary = Summary(
          expense: bg.expense,
          income: bg.income,
          transfer: bg.transfer,
          balance: bg.balance,
        );
      });
    }).catchError((_) {
      // 后台失败：不回主线程重算大批数据；保留首帧 sync 结果即可。
    });
  }

  List<Record> _rangeRecords(Store store) {
    final scoped = _applyScopeFilter(_rangeRecordsRaw(store));
    return scoped;
  }

  List<Record> _rangeRecordsRaw(Store store) {
    final all = store.currentLedgerRecords();
    switch (_range) {
      case '日':
        final key = _dateKey(_cursor);
        return all.where((r) {
          final d = r.date.length >= 10 ? r.date.substring(0, 10) : r.date;
          return d == key;
        }).toList();
      case '周':
        final ws = _weekStart;
        final start = _dateKey(ws);
        final end = _dateKey(ws.add(const Duration(days: 6)));
        return all.where((r) {
          final d = r.date.length >= 10 ? r.date.substring(0, 10) : r.date;
          return d.compareTo(start) >= 0 && d.compareTo(end) <= 0;
        }).toList();
      case '年':
        return all.where((r) => r.date.startsWith('${_cursor.year}')).toList();
      case '全部':
        return all;
      case '范围':
        return all.where((r) {
          final d = r.date.length >= 10 ? r.date.substring(0, 10) : r.date;
          return d.compareTo(_rangeFrom) >= 0 && d.compareTo(_rangeTo) <= 0;
        }).toList();
      case '月':
      default:
        return store.recordsForMonth(_month);
    }
  }

  Summary _previousSummary(Store store) {
    List<Record> prev;
    switch (_range) {
      case '日':
        final key = _dateKey(_cursor.subtract(const Duration(days: 1)));
        prev = store.currentLedgerRecords().where((r) {
          final d = r.date.length >= 10 ? r.date.substring(0, 10) : r.date;
          return d == key;
        }).toList();
        break;
      case '周':
        final prevWs = _weekStart.subtract(const Duration(days: 7));
        final key = _dateKey(prevWs);
        final endKey = _dateKey(prevWs.add(const Duration(days: 6)));
        prev = store.currentLedgerRecords().where((r) {
          final d = r.date.length >= 10 ? r.date.substring(0, 10) : r.date;
          return d.compareTo(key) >= 0 && d.compareTo(endKey) <= 0;
        }).toList();
        break;
      case '年':
        final py = '${_cursor.year - 1}';
        prev = store
            .currentLedgerRecords()
            .where((r) => r.date.startsWith(py))
            .toList();
        break;
      case '全部':
        prev = <Record>[];
        break;
      case '范围':
        final n = _rangeDays;
        final pf = _dayKey(_dayOf(_rangeFrom).subtract(Duration(days: n)));
        final pt = _dayKey(_dayOf(_rangeTo).subtract(Duration(days: n)));
        prev = store.currentLedgerRecords().where((r) {
          final d = r.date.length >= 10 ? r.date.substring(0, 10) : r.date;
          return d.compareTo(pf) >= 0 && d.compareTo(pt) <= 0;
        }).toList();
        break;
      case '月':
      default:
        prev = store.recordsForMonth(shiftMonth(_month, -1));
    }
    return store.summaryOf(prev);
  }

  /// 去年同期汇总（同比）：月 / 年 / 周 / 自定义范围分别回退对应周期。
  Summary? _yearAgoSummary(Store store) {
    List<Record> prev;
    switch (_range) {
      case '日':
        final key = _dateKey(_cursor.subtract(const Duration(days: 365)));
        prev = store.currentLedgerRecords().where((r) {
          final d = r.date.length >= 10 ? r.date.substring(0, 10) : r.date;
          return d == key;
        }).toList();
        break;
      case '周':
        final prevWs = _weekStart.subtract(const Duration(days: 7 * 52));
        final key = _dateKey(prevWs);
        final endKey = _dateKey(prevWs.add(const Duration(days: 6)));
        prev = store.currentLedgerRecords().where((r) {
          final d = r.date.length >= 10 ? r.date.substring(0, 10) : r.date;
          return d.compareTo(key) >= 0 && d.compareTo(endKey) <= 0;
        }).toList();
        break;
      case '年':
        final py = '${_cursor.year - 1}';
        prev = store
            .currentLedgerRecords()
            .where((r) => r.date.startsWith(py))
            .toList();
        break;
      case '范围':
        final pf =
            _dayKey(_dayOf(_rangeFrom).subtract(const Duration(days: 365)));
        final pt =
            _dayKey(_dayOf(_rangeTo).subtract(const Duration(days: 365)));
        prev = store.currentLedgerRecords().where((r) {
          final d = r.date.length >= 10 ? r.date.substring(0, 10) : r.date;
          return d.compareTo(pf) >= 0 && d.compareTo(pt) <= 0;
        }).toList();
        break;
      case '全部':
        return null;
      case '月':
      default:
        prev = store.recordsForMonth(shiftMonth(_month, -12));
    }
    return store.summaryOf(prev);
  }

  int _daysInRange() {
    switch (_range) {
      case '日':
        return 1;
      case '周':
        return 7;
      case '年':
        final days = DateTime(_cursor.year + 1, 1, 1)
            .difference(DateTime(_cursor.year, 1, 1))
            .inDays;
        return days;
      case '全部':
        return 365;
      case '范围':
        return _rangeDays;
      default:
        final parts = _month.split('-');
        return DateTime(int.parse(parts[0]), int.parse(parts[1]) + 1, 0).day;
    }
  }

  /// 按范围内天数分组，最多取 12 根柱
  List<(String, double, double)> _barGroups(List<Record> stat, Store store) {
    final exp = <String, double>{};
    final inc = <String, double>{};
    for (final r in stat) {
      final d = r.date.length >= 10 ? r.date.substring(5, 10) : r.date;
      final v = store.statBaseOf(r);
      // 优惠一律算收入，不抵减支出
      if (r.isDiscount) {
        inc[d] = (inc[d] ?? 0) + v;
      } else if (r.type == 'expense') {
        exp[d] = (exp[d] ?? 0) + v;
      } else if (r.type == 'income') {
        inc[d] = (inc[d] ?? 0) + v;
      }
    }
    final keys = <String>{...exp.keys, ...inc.keys}.toList()..sort();
    final chosen = keys.length > 12 ? keys.sublist(keys.length - 12) : keys;
    return [
      for (final k in chosen)
        (k.substring(k.length - 2), exp[k] ?? 0, inc[k] ?? 0),
    ];
  }

  List<({String name, double value})> _categoryBreakdown(
      Store store, List<Record> stat) {
    final parentOf = <String, String>{};
    for (final c in store.state.categories) {
      parentOf[c.id] =
          (c.parentId == null || c.parentId!.isEmpty) ? c.id : c.parentId!;
    }
    final map = <String, double>{};
    for (final r in stat) {
      // 优惠属于收入，不计入支出构成
      if (r.isDiscount ? _type != 'income' : r.type != _type) continue;
      if (r.excludeFromStats || store.isStatsNeutral(r)) continue;
      final key = parentOf[r.catId] ?? r.catId;
      final v = store.statBaseOf(r);
      map[key] = (map[key] ?? 0) + v;
    }
    final list = [
      for (final e in map.entries)
        (name: store.category(e.key)?.name ?? '其他', value: e.value)
    ]..sort((a, b) => b.value.compareTo(a.value));
    // Top6 截断后把剩余合并成「其他」：否则总分母只含 Top6，
    // Top6 之外的支出凭空消失、占比被整体放大（合计 >100%）。
    return _mergeRest(list);
  }

  List<({String name, double value})> _accountBreakdown(
      Store store, List<Record> stat) {
    final map = <String, double>{};
    for (final r in stat) {
      // 优惠属于收入，不计入支出构成
      if (r.isDiscount ? _type != 'income' : r.type != _type) continue;
      final key = r.accountId;
      final v = store.statBaseOf(r);
      map[key] = (map[key] ?? 0) + v;
    }
    final list = [
      for (final e in map.entries)
        (name: store.account(e.key)?.displayName ?? '其他', value: e.value)
    ]..sort((a, b) => b.value.compareTo(a.value));
    // 同 _categoryBreakdown：剩余部分合并进「其他」，保证占比合计 100%
    return _mergeRest(list);
  }

  /// 取前 6 项，其余金额合并为「其他」（已存在「其他」时并入该项）。
  List<({String name, double value})> _mergeRest(
      List<({String name, double value})> list) {
    if (list.length <= 6) return list;
    final top = list.take(6).toList();
    final rest = list.skip(6).fold<double>(0.0, (a, c) => a + c.value);
    if (rest <= 0) return top;
    final idx = top.indexWhere((e) => e.name == '其他');
    if (idx >= 0) {
      top[idx] = (name: '其他', value: top[idx].value + rest);
    } else {
      top.add((name: '其他', value: rest));
    }
    return top;
  }

  String _dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// P2 C9：筛选范围 chip
  Widget _scopeChip({
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: active ? pal.tint.withValues(alpha: 0.12) : pal.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: active ? pal.tint : pal.separator.withValues(alpha: 0.7),
                width: 0.6),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: active ? pal.tint : pal.secondary),
              const SizedBox(width: 4),
              Text(label,
                  style: TextStyle(
                      fontSize: 11.5,
                      color: active ? pal.tint : pal.secondary)),
            ],
          ),
        ),
      );

  /// P2 C9：账户范围多选
  Future<void> _pickAccountScope() async {
    final store = widget.controller.store;
    if (store == null) return;
    final picked = await _showMultiScope(
      title: '选择账户范围',
      options: [
        for (final a in store.state.accounts)
          if (!a.hidden) (id: a.id, label: a.displayName),
      ],
      selected: _accountFilter,
    );
    if (picked != null)
      setState(() => _accountFilter
        ..clear()
        ..addAll(picked));
  }

  /// P2 C9：分类范围多选（支出一级分类 + 二级分类）
  Future<void> _pickCategoryScope() async {
    final store = widget.controller.store;
    if (store == null) return;
    final picked = await _showMultiScope(
      title: '选择分类范围',
      options: [
        for (final cat in store.state.categories) (id: cat.id, label: cat.name),
      ],
      selected: _categoryFilter,
    );
    if (picked != null)
      setState(() => _categoryFilter
        ..clear()
        ..addAll(picked));
  }

  /// 通用多选弹层：空结果表示不限制，勾选部分表示限定范围。
  Future<Set<String>?> _showMultiScope({
    required String title,
    required List<({String id, String label})> options,
    required Set<String> selected,
  }) {
    final temp = Set<String>.of(selected);
    return showAppSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: ConstrainedBox(
            constraints:
                BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                pickerHeader(title: title, trailing: '${temp.length} 项已选'),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final o in options)
                        CheckboxListTile(
                          value: temp.contains(o.id),
                          title: Text(o.label,
                              style: TextStyle(fontSize: 14, color: pal.label)),
                          onChanged: (v) => setSheet(() {
                            if (v == true) {
                              temp.add(o.id);
                            } else {
                              temp.remove(o.id);
                            }
                          }),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: secondaryButton('不限', () {
                          temp.clear();
                          Navigator.pop(ctx, <String>{});
                        }),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child:
                            primaryButton('确定', () => Navigator.pop(ctx, temp)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
