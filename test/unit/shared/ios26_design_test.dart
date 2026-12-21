import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

void main() {
  test('theme does not force a bundled font over the platform system font', () {
    final theme = buildTheme(kLight);
    // 意图：主题不得全局强制使用打包的 NotoSansSC 覆盖平台系统字体。
    // Flutter 3.50 起 ThemeData 移除了 fontFamily getter，改为检查各文字样式
    // 的字族不是被强制指定的打包字体（默认会是 SDK 平台字族，如 Roboto）。
    const forced = 'NotoSansSC';
    expect(theme.textTheme.bodyMedium?.fontFamily, isNot(forced));
    expect(theme.textTheme.titleLarge?.fontFamily, isNot(forced));
    expect(theme.textTheme.headlineMedium?.fontFamily, isNot(forced));
  });
}
