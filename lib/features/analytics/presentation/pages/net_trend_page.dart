import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:youshu_app/shared/theme/app_colors.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/shared/widgets/charts/charts.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 净值趋势（对齐 Web openNetTrendPage）：30 天 / 90 天 / 一年，每日快照走势
class NetTrendPage extends StatefulWidget {
  final AppController controller;
  const NetTrendPage({super.key, required this.controller});

  @override
  State<NetTrendPage> createState() => _NetTrendPageState();
}

class _NetTrendPageState extends State<NetTrendPage> {
  int _range = 30;

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const SizedBox.shrink();
    final hide = store.state.hideAmounts;
    final symbol = symbolOf(store.baseCurrency());
    final daily = store.state.settings.netDaily;
    final keys = daily.keys.where((k) => daily[k] is num).toList()..sort();
    final endKey = keys.isEmpty ? todayDateKey() : keys.last;
    final from = _shiftKey(endKey, -(_range - 1));

    final values = <double>[];
    final labels = <String>[];
    num? last;
    final step = math.max(1, (_range / 6).round());
    for (var i = 0; i < _range; i++) {
      final k = _shiftKey(from, i);
      final v = daily[k];
      if (v is num) last = v;
      values.add(last == null ? 0 : (last.toDouble() * 100).round() / 100);
      labels.add(i % step == 0 && i >= 2 && i <= _range - 4
          ? '${k.substring(5, 7)}/${k.substring(8, 10)}'
          : '');
    }

    final current = store.accountTotals().net;
    final firstVal = values.firstWhere((v) => v != 0, orElse: () => 0);
    final delta = current - firstVal;
    final maxV = values.isEmpty ? 0.0 : values.reduce(math.max);
    final minV = values.isEmpty ? 0.0 : values.reduce(math.min);
    final pct = firstVal == 0 ? null : (delta / firstVal.abs() * 100);
    final rangeLabel = _range == 365 ? '一年前' : '$_range 天前';

    return IcosPage(
      title: '净资产趋势',
      children: [
        const SizedBox(height: 4),
        _seg(),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('当前净资产'),
                  style: TextStyle(fontSize: 12, color: pal.secondary)),
              const SizedBox(height: 6),
              Text(
                hide ? '****' : '$symbol${fmtMoney(current, decimals: 2)}',
                style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                    color: pal.label),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 6),
              Text(
                '较 $rangeLabel ${delta >= 0 ? '+' : '-'}${hide ? '****' : '$symbol${fmtMoney(delta.abs(), decimals: 2)}'}'
                '${pct == null ? '' : ' · ${delta >= 0 ? '+' : ''}${pct.round()}%'}',
                style: TextStyle(
                    fontSize: 12, color: delta >= 0 ? pal.red : pal.green),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(16)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(tr('净资产走势'),
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: pal.label)),
                  const Spacer(),
                  Text('${keys.length} 天有快照',
                      style: TextStyle(fontSize: 11, color: pal.secondary)),
                ],
              ),
              const SizedBox(height: 10),
              if (keys.length < 2)
                emptyState(
                    icon: Icons.show_chart,
                    title: '还没有快照',
                    text: '每次打开 App 会记一次净资产，明天起就能看到走势',
                    pad: 30)
              else
                TrendChart(
                    values: values,
                    labels: labels,
                    area: true,
                    height: 176,
                    color: pal.tint),
              const SizedBox(height: 6),
              Container(height: 0.5, color: pal.separator),
              const SizedBox(height: 8),
              Text.rich(
                TextSpan(children: [
                  TextSpan(
                      text: '区间高 / 低 ',
                      style: TextStyle(fontSize: 11.5, color: pal.secondary)),
                  TextSpan(
                      text: hide
                          ? '****'
                          : '$symbol${fmtMoney(maxV, decimals: 0)} / $symbol${fmtMoney(minV, decimals: 0)}',
                      style: TextStyle(
                          fontSize: 11.5,
                          color: pal.label,
                          fontWeight: FontWeight.w600)),
                  TextSpan(
                      text: '  ${delta >= 0 ? '整体向上' : '整体向下'}',
                      style: TextStyle(fontSize: 11.5, color: pal.secondary)),
                ]),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 12, 6, 0),
          child: Text(tr('每天记一次净资产（含多币种折算），最多留 800 天；关闭资产功能的账户不计入。'),
              style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6)),
        ),
      ],
    );
  }

  Widget _seg() => Align(
        alignment: Alignment.centerLeft,
        child: icosSegmented(
          const [('30', '30 天'), ('90', '90 天'), ('365', '一年')],
          '$_range',
          (v) => setState(() => _range = int.parse(v)),
        ),
      );
}

String _shiftKey(String key, int delta) {
  final d = DateTime.tryParse(key) ?? DateTime.now();
  final n = d.add(Duration(days: delta));
  return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}
