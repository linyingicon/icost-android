/// 统一文字样式（P1-10 / 目录重构）。
library;

import 'package:flutter/material.dart';

import 'app_colors.dart';

class AppTypography {
  AppTypography._();

  /// 列表分组标题：小字、次要色、稍加字距。
  static TextStyle get groupTitle => TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.1,
        color: pal.secondary,
      );
}
