import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/finance_center/domain/net_worth_service.dart';
import 'package:youshu_app/features/finance_center/presentation/widgets/fin_common.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/charts/charts.dart';
import 'package:youshu_app/shared/widgets/common.dart';

/// 个人净资产中心：总资产 / 总负债 / 净资产、日 / 月 / 年趋势与变化、
/// 资产构成、负债构成（含债务中心独立登记的贷款 / 借款，已去重）。
class NetWorthCenterPage extends StatefulWidget {
  final AppController controller;
  const NetWorthCenterPage({super.key, required this.controller});

  @override
  State<NetWorthCenterPage> createState() => _NetWorthCenterPageState();
}

class _NetWorthCenterPageState extends State<NetWorthCenterPage> {
  int _range = 30;

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const SizedBox.shrink();
    final r = NetWorthService.build(store);

    return IcosPage(
      title: '净资产中心',
      children: [
        const SizedBox(height: 2),
        finCard(
          title: '净资产总览',
          subtitle: '总负债已合并债务中心的独立贷款 / 借款（与账户负债去重）',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('净资产'),
                  style: TextStyle(fontSize: 11.5, color: pal.secondary)),
              const SizedBox(height: 4),
              Text(
                finAmt(store, r.netWorth),
                style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                    color: pal.label),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 10),
              finMetrics([
                ('总资产', finAmt(store, r.totalAssets), null),
                ('总负债', finAmt(store, r.totalLiabilities), pal.red),
                (
                  '净资产',
                  finAmt(store, r.netWorth),
                  r.netWorth >= 0 ? pal.label : pal.red
                ),
              ]),
              const SizedBox(height: 12),
              Container(height: 0.5, color: pal.separator),
              const SizedBox(height: 10),
              finMetrics([
                (
                  '较昨日',
                  r.dayChange == null ? '—' : finAmt(store, r.dayChange!, signed: true),
                  r.dayChange == null ? null : finDeltaColor(r.dayChange!)
                ),
                (
                  '较上月',
                  r.monthChange == null
                      ? '—'
                      : '${finAmt(store, r.monthChange!, signed: true)}'
                          '${r.monthChangePct == null ? '' : ' (${finPct(r.monthChangePct!)})'}',
                  r.monthChange == null ? null : finDeltaColor(r.monthChange!)
                ),
                (
                  '较去年',
                  r.yearChange == null
                      ? '—'
                      : '${finAmt(store, r.yearChange!, signed: true)}'
                          '${r.yearChangePct == null ? '' : ' (${finPct(r.yearChangePct!)})'}',
                  r.yearChange == null ? null : finDeltaColor(r.yearChange!)
                ),
              ]),
            ],
          ),
        ),
        // ---------------- 趋势 ----------------
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: icosSegmented(
            const [('30', '近 30 天'), ('90', '近 90 天'), ('365', '近一年')],
            '$_range',
            (v) => setState(() => _range = int.parse(v)),
          ),
        ),
        finCard(
          title: '净资产走势',
          trailing: Text(
            '${r.series.length} 天有快照',
            style: TextStyle(fontSize: 11, color: pal.secondary),
          ),
          child: _trend(store, r),
        ),
        // ---------------- 资产构成 ----------------
        finCard(
          title: '资产构成',
          trailing: Text(finAmt(store, r.totalAssets),
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w600, color: pal.label)),
          child: r.assetItems.isEmpty
              ? emptyState(
                  icon: Icons.account_balance_wallet_outlined,
                  title: '暂无资产',
                  text: '添加账户并填写余额后，这里会显示资产构成',
                  pad: 18)
              : Column(
                  children: [
                    for (var i = 0; i < r.assetItems.length; i++)
                      _compRow(
                        store,
                        r.assetItems[i],
                        _assetColors[(r.assetItems[i].key)] ??
                            pal.tint.withValues(alpha: 0.75 - 0.1 * (i % 4)),
                      ),
                  ],
                ),
        ),
        // ---------------- 负债构成 ----------------
        finCard(
          title: '负债构成',
          trailing: Text(finAmt(store, r.totalLiabilities),
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w600, color: pal.red)),
          child: r.liabilityItems.isEmpty
              ? emptyState(
                  icon: Icons.credit_score_outlined,
                  title: '当前没有负债',
                  text: '信用卡欠款、应付待付、贷款借款都会在这里按类别列示',
                  pad: 18)
              : Column(
                  children: [
                    for (var i = 0; i < r.liabilityItems.length; i++)
                      _compRow(
                        store,
                        r.liabilityItems[i],
                        _liabColors[r.liabilityItems[i].key] ?? pal.red,
                      ),
                    if (r.standaloneDebt > 0.004)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: finNote(
                            '其中「贷款 / 借款」来自债务管理中心登记的剩余本金；已关联信用卡 / 应付账户的债务不重复计入。'),
                      ),
                  ],
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 30),
          child: Text(
            tr('净资产 = 账户资产（含权益券包剩余成本）− 账户负债 − 债务中心独立债务；'
                '趋势来自每日净资产快照，只展示真实存在的日期，不补假数据。'),
            style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6),
          ),
        ),
      ],
    );
  }

  static const Map<String, Color> _assetColors = {
    'cash': Color(0xFF1677FF),
    'invest': Color(0xFF13C2C2),
    'receivable': Color(0xFF722ED1),
    'fixed': Color(0xFFFA8C16),
    'other': Color(0xFF8C8C8C),
    'benefit': Color(0xFF52C41A),
  };

  static const Map<String, Color> _liabColors = {
    'credit': Color(0xFFF5222D),
    'payable': Color(0xFFFA8C16),
    'loan': Color(0xFF722ED1),
    'borrow': Color(0xFFEB2F96),
    'other': Color(0xFF8C8C8C),
  };

  Widget _trend(store, NetWorthReport r) {
    final pts = r.series.length > _range
        ? r.series.sublist(r.series.length - _range)
        : r.series;
    if (pts.length < 2) {
      return emptyState(
        icon: Icons.show_chart,
        title: '还没有足够的历史快照',
        text: '每次打开 App 会记录一次净资产，连续两天后即可看到走势',
        pad: 20,
      );
    }
    final values = <double>[for (final p in pts) p.value];
    final step = math.max(1, (pts.length / 5).round());
    final labels = <String>[
      for (var i = 0; i < pts.length; i++)
        (i % step == 0 || i == pts.length - 1)
            ? pts[i].date.substring(5).replaceAll('-', '/')
            : ''
    ];
    final hi = values.reduce(math.max);
    final lo = values.reduce(math.min);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TrendChart(
            values: values,
            labels: labels,
            area: true,
            height: 170,
            color: pal.tint),
        const SizedBox(height: 8),
        Text(
          '区间最高 ${finAmt(store, hi, decimals: 0)} · 最低 ${finAmt(store, lo, decimals: 0)} · '
          '区间变化 ${finAmt(store, values.last - values.first, signed: true)}',
          style: TextStyle(fontSize: 11.5, color: pal.secondary),
        ),
      ],
    );
  }

  Widget _compRow(store, NetWorthItem it, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                  width: 8,
                  height: 8,
                  decoration:
                      BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(it.label,
                    style: TextStyle(fontSize: 12.5, color: pal.label)),
              ),
              Text(
                '${finAmt(store, it.amount)} · ${(it.pct * 100).toStringAsFixed(1)}%',
                style: TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w600, color: pal.label),
              ),
            ],
          ),
          const SizedBox(height: 5),
          finBar(it.pct, color: color, height: 5),
        ],
      ),
    );
  }
}