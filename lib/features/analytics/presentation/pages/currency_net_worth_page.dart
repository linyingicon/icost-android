import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 多币种净资产总览：按币种聚合所有计入净资产的账户余额，
/// 展示各币种原始余额与折合本位币金额，并给出折合合计。
class CurrencyNetWorthPage extends StatelessWidget {
  final AppController controller;
  const CurrencyNetWorthPage({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final store = controller.store;
    if (store == null) {
      return Scaffold(
          body: Center(
              child: appStateView(
                  state: AppViewState.loading, message: '正在载入账本…')));
    }
    final positions = store.currencyNetWorth();
    final base = store.baseCurrency();
    final symbol = symbolOf(base);
    final hide = store.state.hideAmounts;
    String money(double v) => hide ? '****' : fmtMoney(v);
    final total = positions.fold<double>(0, (t, p) => t + p.baseValue);

    // 各币种折合占比（用绝对值，避免负余额导致负百分比）
    final absSum = positions.fold<double>(0, (t, p) => t + p.baseValue.abs());

    return IcosPage(
      title: '多币种净资产',
      subtitle: '全部折算为 $base',
      children: [
        const SizedBox(height: 6),
        card([
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('折合合计'),
                    style: TextStyle(fontSize: 12, color: pal.secondary)),
                const SizedBox(height: 4),
                Text('$symbol${money(total)}',
                    style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                        color: pal.label)),
                const SizedBox(height: 12),
                // 占比条
                if (absSum > 0)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: SizedBox(
                      height: 8,
                      child: Row(
                        children: [
                          for (final p in positions)
                            Expanded(
                              flex: (p.baseValue.abs() / absSum * 1000)
                                  .round()
                                  .clamp(1, 1000),
                              child: Container(color: _colorFor(p.code, base)),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ]),
        const SizedBox(height: 18),
        if (positions.isEmpty)
          emptyState(
              icon: Icons.pie_chart_outline, title: '暂无计入净资产的账户', pad: 48)
        else ...[
          groupTitle('各币种分布（${positions.length}）'),
          card([
            for (final p in positions)
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                            color: _colorFor(p.code, base),
                            borderRadius: BorderRadius.circular(3)),
                      ),
                      const SizedBox(width: 8),
                      Text(p.code,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: pal.label)),
                      const SizedBox(width: 6),
                      Text('${p.accountCount} 个账户',
                          style:
                              TextStyle(fontSize: 10.5, color: pal.tertiary)),
                      const Spacer(),
                      Text('$symbol${money(p.baseValue)}',
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: pal.label)),
                    ]),
                    const SizedBox(height: 3),
                    Padding(
                      padding: const EdgeInsets.only(left: 17),
                      child: Row(children: [
                        Text('原币 ${symbolOf(p.code)}${money(p.balance)}',
                            style:
                                TextStyle(fontSize: 11, color: pal.tertiary)),
                        const Spacer(),
                        if (absSum > 0)
                          Text(
                              '${(p.baseValue.abs() / absSum * 100).toStringAsFixed(1)}%',
                              style:
                                  TextStyle(fontSize: 11, color: pal.tertiary)),
                      ]),
                    ),
                  ],
                ),
              ),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text(
              tr('隐藏、不计净资产及积分账户不参与统计；折算用账户自定汇率（未设则用全局）。'),
              style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.5),
            ),
          ),
        ],
      ],
    );
  }

  Color _colorFor(String code, String base) {
    if (code == base) return pal.tint;
    const palette = [
      Color(0xFF5B8DEF),
      Color(0xFFEFA64B),
      Color(0xFF56B87A),
      Color(0xFFB07BE8),
      Color(0xFFEF6E7E),
      Color(0xFF4BB8C4),
    ];
    final idx = code.codeUnits.fold(0, (a, b) => a + b) % palette.length;
    return palette[idx];
  }
}
