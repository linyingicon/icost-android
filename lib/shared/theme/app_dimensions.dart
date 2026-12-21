/// 统一尺寸 Token：圆角与间距（P1-10 / 目录重构）。
library;

/// 卡片 / 分组列表圆角（iOS inset grouped 规范 10~12）。
const double kRadiusCard = 12;

/// 磁贴 / 小按钮圆角。
const double kRadiusTile = 12;

/// chip / 小徽标圆角。
const double kRadiusChip = 10;

/// 间距 Token（4 的倍数，统一页面留白节奏）。
const double kSpaceXs = 4;
const double kSpaceSm = 8;
const double kSpaceMd = 12;
const double kSpaceLg = 16;
const double kSpaceXl = 24;

/// 弹窗 / 底部面板连续圆角，与 AppDialog、showAppSheet 的视觉规格一致。
const double kRadiusDialog = 26;
const double kRadiusSheet = 30;

/// iOS 人机交互指南最小触控热区（pt）。
/// 视觉尺寸可以更小（如 18pt 图标），但可点区域不得小于 44×44。
const double kMinTapTarget = 44;
