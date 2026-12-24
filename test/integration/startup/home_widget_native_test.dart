import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 桌面小组件原生层与 Dart 侧 HomeWidgetBridge 的一致性回归。
/// 防止 Android 原生目录缺失或被裁掉时，小组件页面只剩 UI、原生通道静默失效。
void main() {
  const kt = 'android/app/src/main/kotlin/com/icost/icost_flutter/MainActivity.kt';
  const provider =
      'android/app/src/main/kotlin/com/icost/icost_flutter/YouShuWidgetProvider.kt';
  const manifest = 'android/app/src/main/AndroidManifest.xml';
  const widgetInfo = 'android/app/src/main/res/xml/you_shu_widget_info.xml';
  const layout = 'android/app/src/main/res/layout/widget_today.xml';
  const bridge = 'lib/features/finance_center/data/home_widget_bridge.dart';

  test('桌面小组件通道名与方法 Dart 与 Kotlin 一致', () {
    final dart = File(bridge).readAsStringSync();
    final main = File(kt).readAsStringSync();
    expect(dart, contains("MethodChannel('com.youshu.app/widget')"));
    expect(main, contains('"com.youshu.app/widget"'));
    expect(main, contains('"updateWidget"'));
    expect(main, contains('"consumeInitialAction"'));
    expect(main, contains('"widgetAction"'));
  });

  test('桌面小组件原生注册、布局与快捷记账动作齐全', () {
    final m = File(manifest).readAsStringSync();
    final info = File(widgetInfo).readAsStringSync();
    final lay = File(layout).readAsStringSync();
    final prov = File(provider).readAsStringSync();

    expect(m, contains('.YouShuWidgetProvider'));
    expect(m, contains('@xml/you_shu_widget_info'));
    expect(info, contains('@layout/widget_today'));
    expect(info, contains('android:widgetCategory="home_screen"'));
    for (final id in [
      'tv_today',
      'tv_month',
      'tv_balance',
      'btn_expense',
      'btn_income',
    ]) {
      expect(lay, contains('@+id/$id'), reason: '布局缺少 $id');
    }
    expect(prov, contains('"quick_expense"'));
    expect(prov, contains('"quick_income"'));
    expect(prov, contains('MainActivity.deliverWidgetAction(action)'));
  });

  test('隐私遮罩开启时原生不落盘真实金额', () {
    final prov = File(provider).readAsStringSync();
    expect(prov, contains('val privacy = data["privacy"] != false'));
    expect(prov, contains('if (privacy) "****"'));
    expect(prov, contains('if (privacy) "隐私遮罩" else ""'));
  });
}
