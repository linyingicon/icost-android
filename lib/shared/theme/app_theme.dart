/// 统一主题 Token 出口（P1-10）。
///
/// - 颜色：`app_colors.dart`（随主题 / 强调色切换的取色板）
/// - 尺寸：`app_dimensions.dart`（圆角 / 间距）
/// - 字体：`app_typography.dart`
/// 兼容性：`shared/widgets/common.dart` 会 re-export 圆角常量，旧页面无需修改。
library;

export 'app_colors.dart';
export 'app_dimensions.dart';
export 'app_typography.dart';
