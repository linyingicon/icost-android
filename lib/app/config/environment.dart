/// 运行环境与预览深链入口。
library;

import 'package:flutter/foundation.dart' show kIsWeb;

class Environment {
  Environment._();

  static bool get isWeb => kIsWeb;
  static bool get isMobile => !kIsWeb;

  /// 截图 / 调试预览：`?screen=xxx` 或 `--dart-define=SCREEN=xxx`。
  static String? get screenOverride {
    const fromDefine = String.fromEnvironment('SCREEN');
    final q = Uri.base.queryParameters['screen'];
    final screen = q ?? (fromDefine.isEmpty ? null : fromDefine);
    return (screen == null || screen.isEmpty) ? null : screen;
  }
}
