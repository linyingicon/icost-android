import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

/// 启动屏（native windowBackground）必须与 Flutter 首帧背景色一致，
/// 否则冷启动时 native 纯白 → Flutter 浅灰（或深色下不一致）会闪一下。
void main() {
  test('浅色启动屏颜色与 kLight.bg 一致', () {
    final xml =
        File('android/app/src/main/res/values/colors.xml').readAsStringSync();
    final m = RegExp(r'name="launch_background_color">#([0-9A-Fa-f]{8})')
        .firstMatch(xml);
    expect(m, isNotNull, reason: '缺少 launch_background_color 定义');
    // XML 为 AARRGGBB，Flutter Color 的 value 同为 AARRGGBB
    final argb = int.parse(m!.group(1)!, radix: 16);
    expect(argb, kLight.bg.toARGB32(),
        reason: '浅色启动屏背景必须等于 kLight.bg (#F2F2F7)，避免白屏闪烁');
  });

  test('深色启动屏颜色与 kDark.bg 一致', () {
    final xml = File('android/app/src/main/res/values-night/colors.xml')
        .readAsStringSync();
    final m = RegExp(r'name="launch_background_color">#([0-9A-Fa-f]{8})')
        .firstMatch(xml);
    expect(m, isNotNull, reason: '缺少深色 launch_background_color 定义');
    final argb = int.parse(m!.group(1)!, radix: 16);
    expect(argb, kDark.bg.toARGB32(), reason: '深色启动屏背景必须等于 kDark.bg (#000000)');
  });

  test('两个 drawable 都引用统一颜色资源，不再是纯白/系统色', () {
    for (final f in [
      'android/app/src/main/res/drawable/launch_background.xml',
      'android/app/src/main/res/drawable-v21/launch_background.xml',
    ]) {
      final xml = File(f).readAsStringSync();
      expect(xml, contains('@color/launch_background_color'),
          reason: '$f 应引用统一颜色资源');
      expect(xml, isNot(contains('@android:color/white')),
          reason: '$f 不应再用纯白（会与 Flutter 浅灰底产生色差）');
    }
  });
}
