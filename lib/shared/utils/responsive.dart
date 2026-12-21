import 'package:flutter/material.dart';

/// ─── 响应式适配统一常量 ───
/// 手机保持原样铺满；平板 / 桌面居中限宽，避免内容被拉得过长、弹层铺满整屏。

/// 平板 / 宽屏断点，与 app_shell 主导航切换阈值保持一致。
const double kTabletBreakpoint = 720;

/// 超大屏断点（平板横屏 / 桌面），主内容区适度放宽以利用空间。
const double kExtraWideBreakpoint = 1180;

/// 主 Tab 内容区基准最大宽度。
const double kMainContentMaxWidth = 760;

/// 超大屏主 Tab 内容区最大宽度。
const double kMainContentWideMaxWidth = 900;

/// 二级页面（IcosPage）宽屏下内容最大宽度。
const double kPageContentMaxWidth = 740;

/// 底部弹层宽屏下最大宽度。
const double kSheetMaxWidth = 600;

/// 是否平板 / 宽屏。
bool isTabletWide(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= kTabletBreakpoint;

/// 是否超大屏。
bool isExtraWide(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= kExtraWideBreakpoint;
