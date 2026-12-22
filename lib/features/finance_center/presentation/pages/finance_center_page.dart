import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/domain/finance_stats.dart';
import 'package:youshu_app/features/finance_center/domain/financial_health_engine.dart';
import 'package:youshu_app/features/finance_center/domain/net_worth_service.dart';
import 'package:youshu_app/features/finance_center/presentation/finance_feature_registry.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/quick_entry_page.dart';
import 'package:youshu_app/features/finance_center/presentation/widgets/fin_common.dart';
import 'package:youshu_app/features/settings/presentation/pages/feature_display_page.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/common.dart';

/// 财务工作台页面。存钱 Tab 和独立路由共用 [FinanceCenterContent]，
/// 避免同一组功能在多个页面重复实现。
class FinanceCenterPage extends StatelessWidget {
  final AppController controller;

  const FinanceCenterPage({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return IcosPage(
      title: '财务工作台',
      children: [
        AnimatedBuilder(
          animation: controller,
          builder: (context, _) =>
              FinanceCenterContent(controller: controller),
        ),
      ],
    );
  }
}

/// 财务工作台内容：财务速览 + 按分组展示已开启功能。
/// 可直接嵌入存钱 Tab 的分段内容，也可放在独立页面中。
class FinanceCenterContent extends StatelessWidget {
  final AppController controller;

  const FinanceCenterContent({super.key, required this.controller});

  void _go(BuildContext context, Widget page) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => page),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = controller.store;
    if (store == null) return const SizedBox.shrink();

    final now = DateTime.now();
    final ym = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final nw = NetWorthService.build(store);
    final ms = FinanceStats.monthStat(store, ym);
    final health = FinancialHealthEngine.evaluate(store);
    final visibleFeatures = kFinanceFeatures
        .where((f) => store.financeFeatureEnabled(f.id))
        .toList();

    return Column(
      children: [
        const SizedBox(height: 2),
        finCard(
          title: '财务速览',
          subtitle: '净资产、本月收支与财务健康分汇总',
          trailing: TextButton(
            onPressed: () => _go(
              context,
              QuickEntryPage(controller: controller, popOnSaved: false),
            ),
            child: Text(tr('快捷记账'), style: const TextStyle(fontSize: 12)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('净资产',
                            style: TextStyle(
                                fontSize: 11.5, color: pal.secondary)),
                        const SizedBox(height: 2),
                        Text(
                          finAmt(store, nw.netWorth),
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.5,
                            color: nw.netWorth >= 0 ? pal.label : pal.red,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('健康分 ${health.total}',
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: pal.tint)),
                      const SizedBox(height: 2),
                      finBadge(health.grade, color: pal.tint),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(height: 0.5, color: pal.separator),
              const SizedBox(height: 10),
              finMetrics([
                ('本月收入', finAmt(store, ms.income), pal.green),
                ('本月支出', finAmt(store, ms.expense), pal.red),
                (
                  '本月结余',
                  finAmt(store, ms.balance, signed: true),
                  ms.balance >= 0 ? pal.label : pal.red
                ),
              ]),
            ],
          ),
        ),
        if (visibleFeatures.isEmpty)
          finCard(
            title: '功能已隐藏',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '可在「我的 → 功能显示」中重新开启需要的财务工具。隐藏入口不会删除已有数据。',
                  style: TextStyle(
                      fontSize: 12.5, height: 1.6, color: pal.secondary),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => _go(
                    context,
                    FeatureDisplayPage(controller: controller),
                  ),
                  icon: const Icon(Icons.tune, size: 18),
                  label: const Text('管理功能显示'),
                ),
              ],
            ),
          ),
        for (final group in kFinanceFeatureGroups)
          if (visibleFeatures.any((f) => f.group == group))
            finCard(
              title: group,
              padding: const EdgeInsets.fromLTRB(6, 10, 6, 6),
              child: Column(
                children: [
                  for (final feature
                      in visibleFeatures.where((f) => f.group == group))
                    _entry(context, feature),
                ],
              ),
            ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 30),
          child: Text(
            tr('财务数据仅保存在本机加密账本中，并随完整备份、恢复与同步流程处理；外部服务依赖会在对应页面明确说明。'),
            style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6),
          ),
        ),
      ],
    );
  }

  Widget _entry(BuildContext context, FinanceFeature feature) {
    final color = feature.color(pal);
    return InkWell(
      onTap: () => feature.open(context, controller),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(feature.icon, size: 19, color: color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(feature.title,
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: pal.label)),
                  const SizedBox(height: 2),
                  Text(feature.description,
                      style: TextStyle(fontSize: 11, color: pal.secondary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 16, color: pal.chevron),
          ],
        ),
      ),
    );
  }
}
