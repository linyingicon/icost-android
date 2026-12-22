import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/presentation/finance_feature_registry.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/common.dart';

/// 功能入口显示设置：只负责开关，不承载具体业务操作。
/// 开启的功能展示在图表页快捷区和财务工作台；关闭仅隐藏入口，不删除数据。
class FeatureDisplayPage extends StatefulWidget {
  final AppController controller;

  const FeatureDisplayPage({super.key, required this.controller});

  @override
  State<FeatureDisplayPage> createState() => _FeatureDisplayPageState();
}

class _FeatureDisplayPageState extends State<FeatureDisplayPage> {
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

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _toggle(String id, bool value) {
    final store = widget.controller.store;
    if (store == null) return;
    store.setFinanceFeatureEnabled(id, value);
    widget.controller.commit();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const Scaffold(body: SizedBox.shrink());

    final enabledCount = kFinanceFeatures
        .where((f) => store.financeFeatureEnabled(f.id))
        .length;

    return IcosPage(
      title: '功能显示',
      children: [
        Container(
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: pal.blueSoft,
            borderRadius: BorderRadius.circular(kRadiusCard),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, size: 18, color: pal.tint),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  '关闭后仅隐藏图表页和财务工作台中的入口，不会删除账单、账户、凭证或其他业务数据。当前显示 $enabledCount / ${kFinanceFeatures.length} 项。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.55,
                    color: pal.label,
                  ),
                ),
              ),
            ],
          ),
        ),
        for (final group in kFinanceFeatureGroups) ...[
          groupTitle(group),
          card([
            for (final feature
                in kFinanceFeatures.where((f) => f.group == group))
              optionRow(
                icon: feature.icon,
                iconColor: feature.color(pal),
                title: feature.title,
                sub: feature.description,
                right: icosSwitch(
                  store.financeFeatureEnabled(feature.id),
                  (v) => _toggle(feature.id, v),
                ),
                onTap: () => _toggle(
                  feature.id,
                  !store.financeFeatureEnabled(feature.id),
                ),
              ),
          ]),
        ],
        const SizedBox(height: 20),
      ],
    );
  }
}
