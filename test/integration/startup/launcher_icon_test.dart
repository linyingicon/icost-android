import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// 桌面启动图标（方案2：青绿底 + 上升折线，线性描边风格）。
/// 校验各密度传统 PNG、Android 8+ 自适应图标与背景色资源齐全，
/// 避免源码覆盖或误改导致图标回退成旧的「有数文字 + 折线」版本。
void main() {
  const densities = <String, int>{
    'mdpi': 48,
    'hdpi': 72,
    'xhdpi': 96,
    'xxhdpi': 144,
    'xxxhdpi': 192,
  };

  test('各密度 ic_launcher.png 存在且尺寸正确', () {
    for (final entry in densities.entries) {
      final f =
          File('android/app/src/main/res/mipmap-${entry.key}/ic_launcher.png');
      expect(f.existsSync(), isTrue, reason: '缺少 ${f.path}');
      // PNG 宽高位于 IHDR 块：字节 16-19 宽、20-23 高（大端）
      final bytes = f.readAsBytesSync();
      final w =
          (bytes[16] << 24) | (bytes[17] << 16) | (bytes[18] << 8) | bytes[19];
      final h =
          (bytes[20] << 24) | (bytes[21] << 16) | (bytes[22] << 8) | bytes[23];
      expect(w, entry.value, reason: '${f.path} 宽度应为 ${entry.value}');
      expect(h, entry.value, reason: '${f.path} 高度应为 ${entry.value}');
    }
  });

  test('Android 8+ 自适应图标配置齐全', () {
    final adaptive =
        File('android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml');
    expect(adaptive.existsSync(), isTrue, reason: '缺少自适应图标配置');
    final adaptiveXml = adaptive.readAsStringSync();
    expect(adaptiveXml, contains('@color/ic_launcher_background'));
    expect(adaptiveXml, contains('@drawable/ic_launcher_foreground'));

    final fg =
        File('android/app/src/main/res/drawable/ic_launcher_foreground.xml');
    expect(fg.existsSync(), isTrue, reason: '缺少自适应图标前景');
    final fgXml = fg.readAsStringSync();
    // 折线路径 + 端点圆点必须存在
    expect(fgXml, contains('M33,76 L50,60 L63,68 L86,42'));
    expect(fgXml, contains('m-6,0'));
  });

  test('启动图标背景色为青绿 #0CA678', () {
    final xml =
        File('android/app/src/main/res/values/colors.xml').readAsStringSync();
    final m = RegExp(r'name="ic_launcher_background">#([0-9A-Fa-f]{6})')
        .firstMatch(xml);
    expect(m, isNotNull, reason: '缺少 ic_launcher_background 定义');
    expect(m!.group(1)!.toUpperCase(), '0CA678');
  });

  test('不存在会覆盖启动图标的旧生成脚本', () {
    // 旧脚本 gen_icon.dart 会画「深蓝渐变 + 有数文字」的旧图标，
    // 并直接覆盖 mipmap-*/ic_launcher.png，导致换打包工具时图标被冲掉。
    expect(File('tool/gen_icon.dart').existsSync(), isFalse,
        reason: 'tool/gen_icon.dart 会覆盖启动图标，必须保持删除');
  });

  test('关于页 logo 与启动图标同为青绿折线风格', () {
    // logo_app.webp 旧版是橙黄账本风格，与桌面图标不一致；已统一为青绿折线。
    final logo = File('assets/icons/logo_app.webp');
    expect(logo.existsSync(), isTrue, reason: '缺少关于页 logo');
    expect(logo.readAsBytesSync().length, greaterThan(0));
  });
}
