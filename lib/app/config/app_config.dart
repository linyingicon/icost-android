/// 应用级运行配置（目录重构：集中启动超时、标题等常量）。
library;

import 'package:flutter/foundation.dart' show kIsWeb;

class AppConfig {
  AppConfig._();

  /// LiquidGlass 预热超时：超时后照常启动（避免首帧永远不出现）。
  static const Duration glassInitTimeout = Duration(seconds: 3);

  /// UI 层启动看门狗：4 秒后 store 仍未就绪则只读兜底，离开转圈页。
  static const Duration uiBootWatchdogTimeout = Duration(seconds: 4);

  /// AppController 启动看门狗。
  static const Duration controllerBootWatchdogTimeout = Duration(seconds: 6);

  /// 启动加载硬超时（到点由看门狗兜底）。
  static const Duration loadHardTimeout = Duration(seconds: 90);

  /// 后台超过该时长回前台需要重新解锁。
  static const Duration lockResumeThreshold = Duration(seconds: 60);

  static const String appTitle = '有数';

  static bool get isWeb => kIsWeb;
  static bool get isMobile => !kIsWeb;
}
