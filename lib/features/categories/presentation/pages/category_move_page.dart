import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 分类迁移 / 降级 全页（方案③）：顶部返回栏 + 标题 + 副标题 + 目标分类列表。
/// 点击目标分类即完成并自动返回。
class CategoryMovePage extends StatelessWidget {
  final AppController controller;
  final String catId;
  final String catName;

  /// true = 迁移数据（账单改挂目标分类）；false = 降级为二级分类（挂靠目标）
  final bool migrate;

  const CategoryMovePage({
    super.key,
    required this.controller,
    required this.catId,
    required this.catName,
    required this.migrate,
  });

  @override
  Widget build(BuildContext context) {
    final store = controller.store!;
    final pool = store.state.categories
        .where((x) =>
            x.id != catId &&
            x.type == _selfType(store) &&
            (x.parentId == null || x.parentId!.isEmpty))
        .toList();

    return IcosPage(
      title: migrate ? '迁移到' : '降级为二级分类',
      subtitle: migrate ? '含子分类的账单一并迁移' : '自身及子分类一并挂到目标下',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 10, 2, 6),
          child: Text(tr('选择目标分类'),
              style: TextStyle(fontSize: 13, color: pal.secondary)),
        ),
        Container(
          decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: BorderRadius.circular(18),
          ),
          child: pool.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: Text(tr('没有可选的目标分类'),
                        style: TextStyle(fontSize: 13, color: pal.tertiary)),
                  ),
                )
              : Column(
                  children: [
                    for (final t in pool)
                      pickRow(
                        iconChild: iconTile(
                          icon: t.icon,
                          fallback: t.name,
                          color: t.color,
                          size: 30,
                          radius: 9,
                        ),
                        title: t.name,
                        selected: false,
                        onTap: () => _apply(context, controller, t.id),
                      ),
                  ],
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 12, 2, 0),
          child: Text(
            migrate ? '点击目标分类即完成迁移' : '点击目标分类即完成降级',
            style: TextStyle(fontSize: 11.5, color: pal.tertiary),
          ),
        ),
      ],
    );
  }

  String _selfType(Store store) {
    final self = store.state.categories.where((x) => x.id == catId).toList();
    return self.isEmpty ? 'expense' : self.first.type;
  }

  void _apply(BuildContext context, AppController controller, String targetId) {
    final store = controller.store!;
    if (migrate) {
      final n = store.migrateCategory(catId, targetId);
      controller.commit();
      showAppToast(context, n > 0 ? '已迁移 $n 笔账单' : '该分类下没有账单');
    } else {
      final ok = store.demoteCategory(catId, targetId);
      if (ok) controller.commit();
      showAppToast(context, ok ? '已降级为二级分类' : '降级失败');
    }
    Navigator.of(context).pop(true);
  }
}
