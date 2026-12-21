import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/icon_library.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

/// WCAG 相对亮度（0=黑 1=白）
double _luminance(Color c) {
  // Flutter 3.50 起 Color.r/g/b 已是 0~1 浮点分量
  double channel(double s) {
    return s <= 0.03928
        ? s / 12.92
        : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

/// 两色对比度（1~21）
double _contrast(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  group('线性徽章描边色深浅自适应', () {
    test('深色描边明显亮于浅色描边（提亮 vs 加深）', () {
      for (final hex in kColorBadgeBg) {
        final bg = parseHexColor(hex);
        final light = linearBadgeStroke(bg, dark: false);
        final dark = linearBadgeStroke(bg, dark: true);
        expect(_luminance(dark), greaterThan(_luminance(light)),
            reason: '$hex 深色主题描边应比浅色主题更亮');
      }
    });

    test('深色描边在深色磁贴(#2C2C2E)上对比度充足（>=3:1）', () {
      const tile = Color(0xFF2C2C2E); // pal.surfaceAlt（深色磁贴）
      for (final hex in kColorBadgeBg) {
        final stroke = linearBadgeStroke(parseHexColor(hex), dark: true);
        final ratio = _contrast(stroke, tile);
        expect(ratio, greaterThanOrEqualTo(3.0),
            reason: '$hex 深色描边 $stroke 在深色磁贴对比度仅 $ratio');
      }
    });

    test('浅色描边在浅色磁贴(#F2F2F7)上对比度充足（>=3:1）', () {
      const tile = Color(0xFFF2F2F7); // pal.iconTile（浅色磁贴）
      for (final hex in kColorBadgeBg) {
        final stroke = linearBadgeStroke(parseHexColor(hex), dark: false);
        final ratio = _contrast(stroke, tile);
        expect(ratio, greaterThanOrEqualTo(3.0),
            reason: '$hex 浅色描边 $stroke 在浅色磁贴对比度仅 $ratio');
      }
    });

    test('极端底色：最亮与最暗徽章底色在深色磁贴上都可读', () {
      final bgValues = kColorBadgeBg.map((h) => parseHexColor(h)).toList();
      bgValues.sort((a, b) => _luminance(a).compareTo(_luminance(b)));
      const tile = Color(0xFF2C2C2E);
      for (final bg in [bgValues.first, bgValues.last]) {
        final ratio = _contrast(linearBadgeStroke(bg, dark: true), tile);
        expect(ratio, greaterThanOrEqualTo(3.0),
            reason: '底色 $bg 的深色描边对比度仅 $ratio');
      }
    });

    test('渲染函数随全局主题切换产出对应描边', () {
      final saved = pal;
      addTearDown(() => pal = saved);
      final bg = parseHexColor(kColorBadgeBg.first);

      pal = kLight;
      final lightStroke = linearBadgeStroke(bg, dark: isDarkPalette);
      pal = kDark;
      final darkStroke = linearBadgeStroke(bg, dark: isDarkPalette);

      expect(isDarkPalette, isTrue);
      expect(_luminance(darkStroke), greaterThan(_luminance(lightStroke)));
    });
  });
}
