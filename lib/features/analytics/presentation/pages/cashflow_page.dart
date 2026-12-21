import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/charts/charts.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 现金流预测：未来 30/60 天余额曲线与最紧张的一天
class CashflowPage extends StatefulWidget {
  final AppController controller;
  const CashflowPage({super.key, required this.controller});

  @override
  State<CashflowPage> createState() => _CashflowPageState();
}

class _CashflowPageState extends State<CashflowPage> {
  int _days = 30;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const Scaffold(body: SizedBox.shrink());
    final symbol = symbolOf(store.baseCurrency());
    final today = DateTime.now();
    final from = DateTime(today.year, today.month, today.day);
    String keyOf(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    // ---- 计划事件 ----
    final evs = <({String date, String name, double amount, String kind})>[];
    for (final p in store.state.periodicBills) {
      if (p['enabled'] == false || p['archived'] == true) continue;
      for (var i = 0; i < _days; i++) {
        final d = from.add(Duration(days: i));
        if (!store.periodicBillMatches(p, d)) continue;
        final double amt =
            (p['amount'] is num ? (p['amount'] as num).toDouble() : 0.0) *
                (p['type'] == 'income' ? 1.0 : -1.0);
        if (amt == 0) continue;
        evs.add((
          date: keyOf(d),
          name: '${p['name'] ?? '周期'}',
          amount: amt,
          kind: '周期'
        ));
      }
    }
    for (final p in store.state.periodic) {
      if (p['archived'] == true || p['enabled'] == false) continue;
      final periods = (p['periods'] is num) ? (p['periods'] as num).toInt() : 0;
      final paid = (p['paid'] is num) ? (p['paid'] as num).toInt() : 0;
      for (var seq = paid + 1; seq <= periods; seq++) {
        final d = store.periodicDueDate(p, seq);
        final key = keyOf(d);
        if (key.compareTo(keyOf(from)) < 0 ||
            key.compareTo(keyOf(from.add(Duration(days: _days - 1)))) > 0)
          continue;
        final double amt =
            (p['amount'] is num ? (p['amount'] as num).toDouble() : 0.0) *
                (p['type'] == 'income' ? 1.0 : -1.0);
        if (amt == 0) continue;
        evs.add((
          date: key,
          name: '${p['name'] ?? '分期'} 第 $seq 期',
          amount: amt,
          kind: '分期'
        ));
      }
    }
    evs.sort((a, b) => a.date.compareTo(b.date));

    final start = store.liquidTotal();
    final byDay = <String, double>{};
    for (final e in evs) {
      byDay[e.date] = (byDay[e.date] ?? 0) + e.amount;
    }
    final values = <double>[];
    final labels = <String>[];
    var bal = start;
    var lowVal = start;
    var lowKey = keyOf(from);
    final step = (_days / 6).round().clamp(1, 30);
    for (var i = 0; i < _days; i++) {
      final d = from.add(Duration(days: i));
      final key = keyOf(d);
      bal += byDay[key] ?? 0;
      values.add(bal);
      labels.add((i % step == 0 || i == _days - 1)
          ? '${key.substring(5, 7)}/${key.substring(8, 10)}'
          : '');
      if (bal < lowVal) {
        lowVal = bal;
        lowKey = key;
      }
    }
    final outflow =
        evs.where((e) => e.amount < 0).fold<double>(0, (s, e) => s - e.amount);
    final inflow =
        evs.where((e) => e.amount > 0).fold<double>(0, (s, e) => s + e.amount);
    final end = from.add(Duration(days: _days - 1));

    return IcosPage(
      title: '现金流预测',
      children: [
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final d in [30, 60]) ...[
              GestureDetector(
                onTap: () => setState(() => _days = d),
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
                  decoration: BoxDecoration(
                    color: _days == d ? pal.surface : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text('未来 $d 天',
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: _days == d ? pal.label : pal.secondary)),
                ),
              ),
            ],
          ],
        ),
        Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
          decoration: BoxDecoration(
              color: pal.tint, borderRadius: BorderRadius.circular(20)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('预计余额 · ${end.month}月${end.day}日',
                  style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.82))),
              const SizedBox(height: 6),
              Text('$symbol${fmtMoney(values.isEmpty ? 0 : values.last)}',
                  style: const TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                      color: Colors.white)),
              const SizedBox(height: 6),
              Text(
                  '现在 $symbol${fmtMoney(start)} · 期间入 $symbol${fmtMoney(inflow, decimals: 0)} 出 $symbol${fmtMoney(outflow, decimals: 0)}',
                  style: TextStyle(
                      fontSize: 11,
                      height: 1.6,
                      color: Colors.white.withValues(alpha: 0.82))),
            ],
          ),
        ),
        chartCard(
          title: '余额曲线',
          right: '${evs.length} 笔计划支出/收入',
          children: [
            const SizedBox(height: 10),
            TrendChart(
                values: values,
                labels: labels,
                area: true,
                height: 150,
                color: pal.tint),
            const SizedBox(height: 8),
            Row(
              children: [
                Text(tr('期间最低点'),
                    style: TextStyle(fontSize: 11, color: pal.secondary)),
                const SizedBox(width: 6),
                Text('${lowKey.substring(5, 7)}/${lowKey.substring(8, 10)}',
                    style: TextStyle(fontSize: 11, color: pal.secondary)),
                const Spacer(),
                Text('$symbol${fmtMoney(lowVal)}',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: lowVal < 0 ? pal.red : pal.label)),
              ],
            ),
          ],
        ),
        if (evs.isEmpty)
          emptyState(
            icon: Icons.show_chart,
            title: '未来没有计划支出',
            text: '在「更多记账设置 → 周期管理」里加固定账单，预测会更准',
            pad: 26,
          )
        else ...[
          const SizedBox(height: 12),
          card([
            for (final e in evs.take(12))
              Padding(
                padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
                child: Row(
                  children: [
                    SizedBox(
                      width: 46,
                      child: Text(
                          '${e.date.substring(5, 7)}/${e.date.substring(8, 10)}',
                          style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: pal.secondary)),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(e.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: pal.label)),
                          const SizedBox(height: 1),
                          Text(e.kind,
                              style: TextStyle(
                                  fontSize: 10.5, color: pal.secondary)),
                        ],
                      ),
                    ),
                    Text(
                        '${e.amount < 0 ? '-' : '+'}$symbol${fmtMoney(e.amount.abs())}',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: e.amount < 0 ? pal.red : pal.green)),
                  ],
                ),
              ),
          ]),
          if (evs.length > 12) fieldHint('只列出最近的 12 笔'),
        ],
        fieldHint('按现有资金叠加周期账单与分期推算；未转账的预算与订阅不计入。'),
      ],
    );
  }
}
