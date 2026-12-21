/// 公共卡片 / 分组标题组件（P1-10，从 `ui/common.dart` 抽出）。
///
/// 被多个页面复用的 iOS 风格分组卡片与分组标题统一放在这里；
/// `ui/common.dart` 会 re-export，保持旧 import 兼容。
library;

import 'package:flutter/material.dart';

import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/theme/app_theme.dart';

/// 列表分组标题（小字、次要色）。文案支持 i18n。
Widget groupTitle(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
      child: Text(tr(text), style: AppTypography.groupTitle),
    );

/// iOS 风格圆角分组卡片（行间由 0.5 分隔线分开）。
Widget card(List<Widget> rows) => Container(
      decoration: ShapeDecoration(
        color: pal.surface,
        // iOS 连续圆角（超椭圆），比普通 RRect 更接近系统卡片
        shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(kRadiusCard)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Container(
                  height: 0.5,
                  margin: const EdgeInsets.only(left: 16),
                  color: pal.separator),
            // Flutter 3.50 起：ListTile 若被带背景色的 DecoratedBox（本卡片的
            // ShapeDecoration）包裹，其背景/ink splash 会被遮挡并触发断言。
            // 给每行包一层透明 Material，让 ListTile 的墨迹画在自己的 Material 上，
            // 视觉完全不变，同时满足框架要求。
            Material(
              type: MaterialType.transparency,
              child: rows[i],
            ),
          ],
        ],
      ),
    );
