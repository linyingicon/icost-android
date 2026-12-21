/// 应用启动入口：平台初始化 → 预热插件（带超时）→ runApp。
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../app.dart';
import '../config/app_config.dart';

Future<void> runAppBootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 玻璃库预热：正常机型几百毫秒完成，能避免导航栏 / 底栏毛玻璃退化。
  // 但这是 runApp 之前唯一的 await，必须带超时。插件若在真机上挂起
  // （着色器编译失败、平台通道无回调），runApp 永远不会执行，首帧不会出现，
  // 界面层的看门狗 Timer 也来不及注册，Android 上就是「打开 App 无限转圈」。
  // 超时/异常后照常启动，玻璃表面退化为无模糊占位帧，功能不受影响。
  try {
    await LiquidGlassWidgets.initialize().timeout(AppConfig.glassInitTimeout);
  } catch (_) {
    // 预热失败不阻塞启动
  }
  runApp(const IcostApp());
}
