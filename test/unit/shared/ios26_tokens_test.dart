import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/shared/theme/app_theme.dart';
import 'package:youshu_app/shared/widgets/common.dart';

import '../../source_reader.dart';

void main() {
  setUp(() => pal = kLight);

  group('iOS 26 全局设计 Token', () {
    test('字体回退链存在且不强制覆盖平台系统字体', () {
      final light = buildTheme(kLight);
      final dark = buildTheme(kDark);
      for (final theme in [light, dark]) {
        expect(theme.textTheme.bodyMedium?.fontFamily, isNot('NotoSansSC'),
            reason: '不得强制打包字体，iOS 走 SF Pro，Android 走系统字体');
        expect(theme.textTheme.bodyMedium?.fontFamilyFallback,
            containsAll(kIos26FontFallback.take(3)),
            reason: '中文 / 数字缺字时必须按统一链回退');
      }
      expect(kIos26FontFallback, contains('.SF Pro Text'));
      expect(kIos26FontFallback, contains('PingFang SC'));
    });

    test('深浅色取色板与主题绑定，自定义强调色不破坏深色判定', () {
      final dark = buildTheme(kDark);
      expect(dark.brightness, Brightness.dark);
      expect(dark.scaffoldBackgroundColor, kDark.bg);
      expect(dark.colorScheme.surface, kDark.surface);

      final custom = paletteFor(Brightness.dark, accent: '#FF5533');
      expect(custom.brightness, Brightness.dark);
      pal = custom;
      expect(isDarkPalette, isTrue, reason: 'copyWith 后不能用 pal == kDark 判断深浅色');

      final light = buildTheme(kLight);
      expect(light.brightness, Brightness.light);
      expect(light.scaffoldBackgroundColor, kLight.bg);
    });

    test('圆角 / 间距 / 触控热区 Token 统一', () {
      expect(kRadiusCard, 12);
      expect(kRadiusTile, 12);
      expect(kRadiusChip, 10);
      expect(kRadiusDialog, 26);
      expect(kRadiusSheet, 30);
      expect(kMinTapTarget, 44);
      expect(kSpaceXs, 4);
      expect(kSpaceSm, 8);
      expect(kSpaceMd, 12);
      expect(kSpaceLg, 16);
      expect(kSpaceXl, 24);
    });

    test('全局按钮热区按 44pt 规格', () {
      expect(buildTheme(kLight).materialTapTargetSize,
          MaterialTapTargetSize.padded);
    });
  });

  group('重复提交防抖', () {
    test('节流窗口内只触发一次，reset 后可立即重试', () {
      var count = 0;
      final action = DebouncedAction(() => count++);
      action();
      action();
      action();
      expect(count, 1);
      action.reset();
      action();
      expect(count, 2);
    });
  });

  group('交互细节源码证据', () {
    test('iOS 使用原生玻璃标签栏，Android 保留自身导航与共享视觉语言', () {
      final src = readDartWithParts('lib/app/app_shell.dart');
      expect(src, contains('GlassTabBar.bottom'));
      expect(src, contains('useIOSGlassTabBar'));
      expect(src, contains('adaptiveBrightness: true'));
      expect(src, contains('_glassBar(tabs, idx)'));
      // 头像 / 我的深链必须可落到索引 4
      expect(src, contains('[...visible, 4].contains(_index)'));
    });

    test('页面转场平台分化、底部面板统一拖拽条与安全区', () {
      final src = readDartWithParts('lib/shared/theme/app_colors.dart');
      expect(src, contains('PredictiveBackPageTransitionsBuilder()'));
      expect(src, contains('CupertinoPageTransitionsBuilder()'));
      expect(src, contains('showDragHandle: true'));
      expect(src, contains('MediaQuery.sizeOf(ctx).height * 0.8'));
      expect(src, contains('SingleChildScrollView(child: builder(ctx))'));
    });

    test('主 Tab 与二级页均使用 SafeArea，输入弹层避让键盘', () {
      for (final path in [
        'lib/features/records/presentation/pages/bills_page.dart',
        'lib/features/assets/presentation/pages/assets_page.dart',
        'lib/features/assets/presentation/pages/savings_page.dart',
        'lib/features/analytics/presentation/pages/charts_page.dart',
      ]) {
        expect(readDartWithParts(path), contains('SafeArea'),
            reason: '$path 缺少安全区适配');
      }
      final dialog =
          readDartWithParts('lib/shared/widgets/dialogs/dialog.dart');
      expect(dialog, contains('MediaQuery.viewInsetsOf(context).bottom'));
      expect(dialog, contains('DeferredInputFocus'));
    });

    test('页面关闭后的异步回调有 mounted 保护', () {
      final src = readDartWithParts(
          'lib/features/settings/presentation/pages/check_update_page.dart');
      final idx = src.indexOf('AppInstaller.openInstallSettings()');
      expect(idx, greaterThanOrEqualTo(0));
      final after = src.substring(idx, idx + 220);
      expect(after, contains('if (!mounted) return;'),
          reason: '打开系统设置是异步操作，返回时页面可能已关闭');
    });

    test('记账保存存在连点保护', () {
      final src = readDartWithParts(
          'lib/features/records/presentation/pages/editor_page.dart');
      expect(src, contains('if (_closing) return;'));
    });

    test('源码中无敏感凭据泄露', () {
      final shell = readDartWithParts('lib/app/app_shell.dart');
      expect(shell, isNot(contains('icost1234')));
      expect(shell, isNot(contains('BEGIN PRIVATE KEY')));
    });

    test('Token 文件真实存在', () {
      expect(File('lib/shared/theme/app_dimensions.dart').existsSync(), isTrue);
      expect(File('lib/shared/theme/app_typography.dart').existsSync(), isTrue);
    });
  });
}
