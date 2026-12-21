/// 统一文字样式（P1-10 / 目录重构）。
library;

import 'package:flutter/material.dart';

import 'app_colors.dart';

/// iOS 26 字体回退链：不强制打包字体，优先使用平台系统字体；
/// 系统字体缺字时按此顺序回退，保证中文与数字在不同平台字形稳定。
const List<String> kIos26FontFallback = <String>[
  '.SF Pro Text',
  'SF Pro Text',
  'PingFang SC',
  'Hiragino Sans GB',
  'Helvetica Neue',
  'Microsoft YaHei',
  'Noto Sans CJK SC',
];

/// 给任意 TextTheme 追加统一回退链，不指定 fontFamily：
/// Android 仍走系统 Roboto / 厂商字体，iOS 仍走 SF Pro，仅补缺字回退。
TextTheme withIos26FontFallback(TextTheme base) =>
    base.apply(fontFamilyFallback: kIos26FontFallback);

class AppTypography {
  AppTypography._();

  /// 列表分组标题：小字、次要色、稍加字距。
  static TextStyle get groupTitle => TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.1,
        color: pal.secondary,
        fontFamilyFallback: kIos26FontFallback,
      );
}
