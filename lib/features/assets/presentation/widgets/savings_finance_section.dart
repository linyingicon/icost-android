import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/domain/finance_stats.dart';
import 'package:youshu_app/features/finance_center/domain/financial_health_engine.dart';
import 'package:youshu_app/features/finance_center/domain/net_worth_service.dart';
import 'package:youshu_app/features/finance_center/presentation/finance_feature_registry.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/finance_center_page.dart';
import 'package:youshu_app/features/finance_center/presentation/widgets/fin_common.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

/// 存钱首页中的财务融合区：
/// 上方为资产/月结余概览，下方为高频财务工具。
/// 完整功能列表仍由 [FinanceCenterPage] 承载，设置页只负责显隐。
class SavingsFinanceSection extends StatelessWidget {
  final AppController controller;

  const SavingsFinanceSection({super.key, required this.controller});

  static const List<String> _quickIds = <String>[
    'netWorth',
    'cashflow',
    'subscriptions',
    'debt',
  ];

  double _num(dynamic v) =>
      v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

  @override
  Widget build(BuildContext context) {
    final store = controller.store;
    if (store == null) return const SizedBox.shrink();

    final enabled = kFinanceFeatures
        .where((f) => store.financeFeatureEnabled(f.id))
        .toList();
    if (enabled.isEmpty) return const SizedBox.shrink();

    final byId = {for (final f in enabled) f.id: f};
    final netWorthFeature = byId['netWorth'];
    final healthFeature = byId['healthScore'];
    final quickFeatures = <FinanceFeature>[
      for (final id in _quickIds)
        if (byId[id] != null) byId[id]!,
    ].take(4).toList();

    final now = DateTime.now();
    final ym = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final month = FinanceStats.monthStat(store, ym);
    final netWorth = NetWorthService.build(store).netWorth;
    final healthScore = FinancialHealthEngine.evaluate(store).total;
    final savedTotal = store.state.savingPlans
        .where((p) => p['archived'] != true)
        .fold<double>(0, (sum, p) => sum + _num(p['saved']));

    final primaryIsNetWorth = netWorthFeature != null;
    final primaryLabel = primaryIsNetWorth ? '净资产' : '本月结余';
    final primaryValue = primaryIsNetWorth
        ? finAmt(store, netWorth)
        : finAmt(store, month.balance, signed: true);
    final primaryAction = netWorthFeature ?? byId['cashflow'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Row(
            children: [
              Text(
                tr('财务概览'),
                style: TextStyle(fontSize: 13, color: pal.secondary),
              ),
              const Spacer(),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _openWorkbench(context),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tr('全部工具'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: pal.tint,
                      ),
                    ),
                    Icon(Icons.chevron_right, size: 15, color: pal.tint),
                  ],
                ),
              ),
            ],
          ),
        ),
        _OverviewCard(
          primaryLabel: primaryLabel,
          primaryValue: primaryValue,
          healthScore: healthFeature == null ? null : healthScore,
          onPrimaryTap: primaryAction == null
              ? null
              : () => primaryAction.open(context, controller),
          onHealthTap: healthFeature == null
              ? null
              : () => healthFeature.open(context, controller),
          expense: finAmt(store, month.expense),
          balance: finAmt(store, month.balance, signed: true),
          savedTotal: finAmt(store, savedTotal),
        ),
        const SizedBox(height: 10),
        _QuickToolsCard(
          features: quickFeatures,
          onFeature: (f) => f.open(context, controller),
          onAll: () => _openWorkbench(context),
        ),
        const SizedBox(height: 18),
      ],
    );
  }

  void _openWorkbench(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FinanceCenterPage(controller: controller),
      ),
    );
  }
}

class _OverviewCard extends StatelessWidget {
  final String primaryLabel;
  final String primaryValue;
  final int? healthScore;
  final VoidCallback? onPrimaryTap;
  final VoidCallback? onHealthTap;
  final String expense;
  final String balance;
  final String savedTotal;

  const _OverviewCard({
    required this.primaryLabel,
    required this.primaryValue,
    required this.healthScore,
    required this.onPrimaryTap,
    required this.onHealthTap,
    required this.expense,
    required this.balance,
    required this.savedTotal,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPrimaryTap,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [pal.tint, pal.tintDeep],
            ),
            boxShadow: [
              BoxShadow(
                color: pal.tint.withValues(alpha: 0.22),
                blurRadius: 16,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr(primaryLabel),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Colors.white.withValues(alpha: 0.76),
                          ),
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            primaryValue,
                            style: const TextStyle(
                              fontSize: 27,
                              height: 1.08,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.6,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (healthScore != null) ...[
                    const SizedBox(width: 10),
                    GestureDetector(
                      onTap: onHealthTap,
                      behavior: HitTestBehavior.opaque,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 7),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.22),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.favorite_rounded,
                                size: 13,
                                color: Colors.white.withValues(alpha: 0.92)),
                            const SizedBox(width: 4),
                            Text(
                              '${tr('健康分')} $healthScore',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              Container(height: 0.6, color: Colors.white.withValues(alpha: 0.2)),
              const SizedBox(height: 12),
              Row(
                children: [
                  _Metric(label: tr('本月支出'), value: expense),
                  _Metric(label: tr('本月结余'), value: balance),
                  _Metric(label: tr('存钱余额'), value: savedTotal),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  final String label;
  final String value;

  const _Metric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              color: Colors.white.withValues(alpha: 0.72),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickToolsCard extends StatelessWidget {
  final List<FinanceFeature> features;
  final ValueChanged<FinanceFeature> onFeature;
  final VoidCallback onAll;

  const _QuickToolsCard({
    required this.features,
    required this.onFeature,
    required this.onAll,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          for (final feature in features)
            Expanded(
              child: _ToolTile(
                label: feature.shortTitle,
                icon: feature.icon,
                color: feature.color(pal),
                onTap: () => onFeature(feature),
              ),
            ),
          Expanded(
            child: _ToolTile(
              label: tr('全部'),
              icon: Icons.apps_rounded,
              color: pal.tint,
              filled: true,
              onTap: onAll,
            ),
          ),
        ],
      ),
    );
  }
}

class _ToolTile extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final bool filled;

  const _ToolTile({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: filled
                  ? color.withValues(alpha: 0.14)
                  : color.withValues(alpha: 0.11),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, size: 20, color: color),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              height: 1.15,
              fontWeight: FontWeight.w500,
              color: pal.label,
            ),
          ),
        ],
      ),
    );
  }
}
