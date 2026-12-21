import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';

import 'package:youshu_app/shared/utils/responsive.dart';

import 'app_typography.dart' show withIos26FontFallback;

/// ─── 具名颜色常量：消除散落的魔法数字，统一在取色板维护 ───
const int kFallbackAccentArgb = 0xFF3F4F7A; // hexColor / dot 解析失败时的中性黛蓝
const int kPickerAccentArgb = 0xFF1677FF; // 分类选择弹层的默认分类色
const Color kDeepenTarget = Color(0xFF10141C); // 由主题色推导渐变深色端的混色目标

/// 图表 / 统计分类色板：深浅各一套，切主题时分类色跟着变。
/// 拉开色相与明度，保证饼图相邻扇区可区分。
const List<Color> kChartColorsDark = <Color>[
  Color(0xFF5AA9FF),
  Color(0xFFC08BFF),
  Color(0xFFFFB44D),
  Color(0xFF4ED89A),
  Color(0xFF5AD1E6),
  Color(0xFF8C9BFF),
  Color(0xFFFFD766),
  Color(0xFF93A0B4),
];
const List<Color> kChartColorsLight = <Color>[
  Color(0xFF2477E8),
  Color(0xFF8257DC),
  Color(0xFFE8833A),
  Color(0xFF1F9E68),
  Color(0xFF0BA5B4),
  Color(0xFF5963D8),
  Color(0xFFD9A015),
  Color(0xFF7D8798),
];

/// 账户类型渐变色（credit / recharge / invest / receivable / payable / rc / fund）
const List<Color> kCreditGradient = <Color>[
  Color(0xFFFF8F6B),
  Color(0xFFE0473C)
];
const List<Color> kRechargeGradient = <Color>[
  Color(0xFFFFC44D),
  Color(0xFFF0A500)
];
const List<Color> kInvestGradient = <Color>[
  Color(0xFF2FD5A8),
  Color(0xFF0FA47B)
];
const List<Color> kReceivableGradient = <Color>[
  Color(0xFFA795FF),
  Color(0xFF6C5CE7)
];
const List<Color> kPayableGradient = <Color>[
  Color(0xFFFF87A6),
  Color(0xFFE8436B)
];
const List<Color> kRcGradient = <Color>[Color(0xFFFFD86B), Color(0xFFE0A500)];

/// 权益账户类型渐变（金橙色，与资产页权益账户分组一致）
const List<Color> kBenefitGradient = <Color>[
  Color(0xFFFFD166),
  Color(0xFFE8951F)
];
const List<Color> kFundGradient = <Color>[Color(0xFF5B9BFF), Color(0xFF2A6DF4)];

/// 全局取色板：深色模式只需换一套值，各页面统一引用 p.*
/// 语义命名对照 Web 版：bg 页面底、surface 卡片、label 主文字、secondary 次要文字
class Palette {
  final Brightness brightness;
  final Color bg;
  final Color surface;
  final Color surfaceAlt;
  final Color label;
  final Color secondary;
  final Color tertiary;
  final Color separator;
  final Color chevron;
  final Color track;
  final Color tint;
  final Color tintDeep; // 品牌渐变深色端
  final Color red;
  final Color green;
  final Color orange;
  final Color blueSoft;
  final Color redSoft;
  final Color iconTile;
  final Color shadow; // 统一卡片投影色

  /// 「涨 / 盈利 / 达标」语义绿：只用于进度条和盈亏对比，
  /// 其余界面不再大面积使用墨绿色（用户反馈不好看）。
  Color get posGreen => brightness == Brightness.dark
      ? const Color(0xFF34C77B)
      : const Color(0xFF1E9E63);

  const Palette({
    required this.brightness,
    required this.bg,
    required this.surface,
    required this.surfaceAlt,
    required this.label,
    required this.secondary,
    required this.tertiary,
    required this.separator,
    required this.chevron,
    required this.track,
    required this.tint,
    required this.tintDeep,
    required this.red,
    required this.green,
    required this.orange,
    required this.blueSoft,
    required this.redSoft,
    required this.iconTile,
    required this.shadow,
  });

  Palette copyWith({Color? tint, Color? blueSoft}) => Palette(
        brightness: brightness,
        bg: bg,
        surface: surface,
        surfaceAlt: surfaceAlt,
        label: label,
        secondary: secondary,
        tertiary: tertiary,
        separator: separator,
        chevron: chevron,
        track: track,
        tint: tint ?? this.tint,
        tintDeep: tint != null ? _deepen(tint) : this.tintDeep,
        red: red,
        green: green,
        orange: orange,
        blueSoft: blueSoft ?? this.blueSoft,
        redSoft: redSoft,
        iconTile: iconTile,
        shadow: shadow,
      );

  /// 由主题色推导渐变深色端，保证自定义 accent 也有层次
  static Color _deepen(Color c) => Color.lerp(c, kDeepenTarget, 0.28) ?? c;
}

/// 品牌主色渐变：按钮 / 强调块统一使用，避免大面积平涂
LinearGradient get accentGradient => LinearGradient(
      colors: [pal.tint, pal.tintDeep],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );

/// 浅色调：严格对齐 iOS 系统分组列表（grouped）配色，
/// 灰底 + 纯白卡片 + 细 hairline 分层，不使用重投影与彩色大色块。
const Palette kLight = Palette(
  brightness: Brightness.light,
  bg: Color(0xFFF2F2F7),
  surface: Color(0xFFFFFFFF),
  surfaceAlt: Color(0xFFEFEFF4),
  label: Color(0xFF1C1C1E),
  secondary: Color(0xFF8E8E93),
  tertiary: Color(0xFFC7C7CC),
  separator: Color(0xFFE5E5EA),
  chevron: Color(0xFFC7C7CC),
  track: Color(0xFFE9E9EB),
  tint: Color(0xFF007AFF),
  tintDeep: Color(0xFF0062CC),
  red: Color(0xFFFF3B30),
  green: Color(0xFF248A3D),
  orange: Color(0xFFFF9500),
  blueSoft: Color(0xFFEAF2FF),
  redSoft: Color(0xFFFFECEB),
  iconTile: Color(0xFFF2F2F7),
  shadow: Color(0x0D000000),
);

const Palette kDark = Palette(
  brightness: Brightness.dark,
  bg: Color(0xFF000000),
  surface: Color(0xFF1C1C1E),
  surfaceAlt: Color(0xFF2C2C2E),
  label: Color(0xFFFFFFFF),
  secondary: Color(0xFF8E8E93),
  tertiary: Color(0xFF636366),
  separator: Color(0xFF38383A),
  chevron: Color(0xFF48484A),
  track: Color(0xFF3A3A3C),
  tint: Color(0xFF0A84FF),
  tintDeep: Color(0xFF0060DF),
  red: Color(0xFFFF453A),
  green: Color(0xFF30D158),
  orange: Color(0xFFFF9F0A),
  blueSoft: Color(0xFF10243D),
  redSoft: Color(0xFF3A1D1F),
  iconTile: Color(0xFF2C2C2E),
  shadow: Color(0x4D000000),
);

/// 当前生效的取色板（App 入口按 theme 赋值；各页面直接读 p）
Palette pal = kLight;

/// 全局统一卡片投影：iOS 分组列表基本不用投影，这里只保留一层极淡的浮起感
List<BoxShadow> get softShadow => [
      BoxShadow(color: pal.shadow, blurRadius: 8, offset: const Offset(0, 2)),
    ];

/// 深色判定改为读取 brightness：自定义主题色时 copyWith 会生成新实例，
/// 旧写法 `pal == kDark` 会误判为浅色，导致图表/头像反色失效。
bool get isDarkPalette => pal.brightness == Brightness.dark;

Palette paletteFor(Brightness b, {String accent = ''}) {
  final base = b == Brightness.dark ? kDark : kLight;
  final hex = accent.replaceFirst('#', '').toUpperCase();
  if (hex.length != 6 ||
      hex == '0A84FF' ||
      hex == '4B5563' ||
      hex == '3F4F7A') {
    return base;
  }
  final v = int.tryParse(hex, radix: 16);
  if (v == null) return base;
  final c = Color(0xFF000000 | v);
  return base.copyWith(
      tint: c,
      blueSoft: c.withValues(alpha: b == Brightness.dark ? 0.24 : 0.12));
}

ThemeData buildTheme(Palette pl) => ThemeData(
      useMaterial3: true,
      brightness: pl.brightness,
      scaffoldBackgroundColor: pl.bg,
      canvasColor: pl.surface,
      dialogBackgroundColor: pl.surface,
      // 统一字体回退：不强制打包字体，平台系统字体优先，缺字按下述链回退。
      textTheme:
          withIos26FontFallback(ThemeData(brightness: pl.brightness).textTheme),
      // Material 控件的点击热区统一按 iOS 44pt 最小可点区域处理。
      materialTapTargetSize: MaterialTapTargetSize.padded,
      colorScheme: ColorScheme.fromSeed(
        seedColor: pl.tint,
        brightness: pl.brightness,
      ).copyWith(surface: pl.surface, onSurface: pl.label),
      splashFactory: NoSplash.splashFactory,
      dividerColor: pl.separator,
      // 遗留 Material 按钮统一成 iOS 观感：无投影、12 连续圆角、主题色底
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: pl.tint,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(0, 46),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(12)),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: pl.tint,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(0, 46),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(12)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: pl.tint,
          side: BorderSide(color: pl.separator),
          minimumSize: const Size(0, 46),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(12)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: pl.tint,
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
        ),
      ),
      // iOS 26：列表行透明底 + 系统行高与内容间距
      listTileTheme: ListTileThemeData(
        tileColor: Colors.transparent,
        selectedTileColor: pl.blueSoft,
        textColor: pl.label,
        iconColor: pl.secondary,
        horizontalTitleGap: 12,
        minLeadingWidth: 20,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      // 少量遗留的原生 Switch 统一成 iOS 系统绿
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected)
                ? const Color(0xFF34C759)
                : pl.track),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      // 极少数仍使用 Material 日期选择器的页面也贴合 iOS 外观
      datePickerTheme: DatePickerThemeData(
        backgroundColor: pl.surface,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: pl.surface,
        headerForegroundColor: pl.label,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: pl.brightness,
        primaryColor: pl.tint,
      ),
      // 全局输入框：淡底 + 圆角 + 无描边；聚焦也不加彩色描边，
      // 避免各个页面出现突兀的绿色/蓝色聚焦圈
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: pl.surfaceAlt,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        hintStyle: TextStyle(color: pl.tertiary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
      // 全局轻提示：深色胶囊 + 白色文字，与 showAppToast 保持同一套语言
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xF21C1C1E),
        elevation: 0,
        insetPadding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        contentTextStyle: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          height: 1.25,
          color: Colors.white,
        ),
        actionTextColor: pl.tint,
        shape: const StadiumBorder(),
      ),
      // 底部弹层统一样式：精致卡片化——更大圆角、柔和遮罩、清晰拖拽条、顶部高光，
      // 一次覆盖全 App 所有底部弹层，避免各页面各写一套导致观感割裂。
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: pl.surface,
        modalBackgroundColor: pl.surface,
        // 遮罩略深一点，让弹层主体更聚焦、层次更分明
        modalBarrierColor: Colors.black.withValues(alpha: 0.42),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        showDragHandle: true,
        dragHandleColor: pl.tertiary,
        dragHandleSize: const Size(40, 4),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      // Android 保持系统转场，iOS 与桌面 Apple 平台使用侧滑返回。
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
          TargetPlatform.fuchsia: CupertinoPageTransitionsBuilder(),
        },
      ),
    );

/// iOS 弹层动画：从底部滑入，easeOut 收尾更利落（Material 默认缓动偏“拖沓”）。
/// 打开 320ms、关闭 240ms，接近系统 sheet 的手感。
const AnimationStyle kIosSheetAnimation = AnimationStyle(
  duration: Duration(milliseconds: 320),
  reverseDuration: Duration(milliseconds: 240),
  curve: Curves.easeOutCubic,
  reverseCurve: Curves.easeInCubic,
);

/// 高频轻量选择器（账户 / 分类等）专用：更短更利落，弹出几乎无等待感。
/// 仅用于内容轻、点击极其频繁的选择弹层，不改全局手感。
const AnimationStyle kFastSheetAnimation = AnimationStyle(
  duration: Duration(milliseconds: 200),
  reverseDuration: Duration(milliseconds: 150),
  curve: Curves.easeOut,
  reverseCurve: Curves.easeIn,
);

/// 居中对话框的 iOS 缩放淡入转场。
///
/// showGeneralDialog 的 transitionBuilder 每帧都会被调用；若在其中直接
/// new CurvedAnimation，进场/退场每一帧都在创建动画对象。这里用一个
/// StatefulWidget 把曲线动画持有在 State 里——transitionBuilder 每帧返回
/// 同类型同 key 的 widget，Flutter 会复用 State，动画对象只创建一次，
/// 消除对话框弹出/关闭时的逐帧对象分配抖动。
class AppDialogTransition extends StatefulWidget {
  final Animation<double> animation;
  final Widget child;

  const AppDialogTransition({
    super.key,
    required this.animation,
    required this.child,
  });

  @override
  State<AppDialogTransition> createState() => _AppDialogTransitionState();
}

class _AppDialogTransitionState extends State<AppDialogTransition> {
  late final Animation<double> _opacity;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _opacity = CurvedAnimation(
      parent: widget.animation,
      curve: Curves.easeOut,
      reverseCurve: Curves.easeIn,
    );
    final scaleCurve = CurvedAnimation(
      parent: widget.animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _scale = Tween<double>(begin: 1.08, end: 1.0).animate(scaleCurve);
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _opacity,
        child: ScaleTransition(scale: _scale, child: widget.child),
      );
}

/// 操作菜单「选项卡」：只显示名字（强制单行），支持危险态（红色）。
/// 供各页面的选项式弹层统一复用；图标/副标题/箭头等参数仅为旧调用兼容保留，不再渲染。
class SheetOptionCard extends StatelessWidget {
  final String title;

  /// 以下参数均为旧调用兼容保留，现不再渲染：选项只留名字。
  final IconData? icon;
  final String? subtitle;
  final VoidCallback onTap;
  final Color? iconBg;
  final Color? iconColor;
  final Widget? trailing;

  /// 危险操作（删除、清空等）：名字用红色强调语义。
  final bool danger;

  /// 撑满父级宽度：分类「更多」的独立块等宽用；默认随内容宽度。
  final bool fullWidth;

  /// 实色白底：浮在半透明遮罩上的独立块用（灰底在遮罩上显脏）。
  final bool solid;

  const SheetOptionCard({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.iconBg,
    this.iconColor,
    this.danger = false,
    this.trailing,
    this.fullWidth = false,
    this.solid = false,
  });

  @override
  Widget build(BuildContext context) {
    // 精简：去掉图标与右侧箭头，只留名字；强制单行不换行，超长省略。
    final card = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: fullWidth ? double.infinity : null,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: solid ? pal.surface : pal.surfaceAlt,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: pal.separator, width: 0.6),
          ),
          child: Text(
            title,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: danger ? pal.red : pal.label),
          ),
        ),
      ),
    );
    return card;
  }
}

/// 底部弹层「标题头」：简洁纯文字（加粗标题 + 一行说明），不带图标。
/// 图标类装饰占位、抢眼又不涉及功能，用户反馈后去掉；危险态用标题红色强调语义。
/// icon / iconBg / iconColor 参数保留仅为兼容旧调用，现不再渲染。
class SheetHeader extends StatelessWidget {
  final IconData? icon;
  final String title;
  final String subtitle;
  final bool danger;
  final Color? iconBg;
  final Color? iconColor;

  const SheetHeader({
    super.key,
    this.icon,
    required this.title,
    required this.subtitle,
    this.danger = false,
    this.iconBg,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: danger ? pal.red : pal.label)),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(subtitle,
                style:
                    TextStyle(fontSize: 11, height: 1.4, color: pal.secondary)),
          ],
        ],
      ),
    );
  }
}

/// 精致卡片化的「取消」按钮：独立成行、弱化但不隐形。
class SheetCancelButton extends StatelessWidget {
  final VoidCallback onTap;
  final String label;

  /// 实色白底：浮在半透明遮罩上的独立块用。
  final bool solid;

  const SheetCancelButton(
      {super.key, required this.onTap, this.label = '取消', this.solid = false});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 42,
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          backgroundColor: solid ? pal.surface : pal.surfaceAlt,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: pal.secondary)),
      ),
    );
  }
}

/// 输入弹窗统一延迟聚焦：弹窗出现动画期间不弹键盘，
/// 等动画稳定后再聚焦输入框，避免「键盘弹起 + 弹窗缩放 + AnimatedPadding」
/// 三者同帧叠加造成出现/消失卡顿。
///
/// 所有输入弹窗的 TextField 都不再写 `autofocus: true`，改由本组件在入口层
/// 统一延迟聚焦，一处逻辑全 App 生效。无输入框的弹窗调用 nextFocus 也无害。
///
/// 传入 [animation]（弹窗进入动画）时，监听它在 completed 时聚焦——这样既精准
/// 卡在「动画结束」这一刻，又不会引入悬挂定时器（对 flutter_test 友好）。
class DeferredInputFocus extends StatefulWidget {
  final Widget child;
  final Animation<double>? animation;

  const DeferredInputFocus({
    super.key,
    required this.child,
    this.animation,
  });

  @override
  State<DeferredInputFocus> createState() => _DeferredInputFocusState();
}

class _DeferredInputFocusState extends State<DeferredInputFocus> {
  void _focus() {
    if (!mounted || !context.mounted) return;
    // 只聚焦本弹窗 scope 内的第一个输入框；弹窗已关闭则什么都不做。
    final scope = FocusScope.of(context);
    if (!scope.hasFocus) scope.nextFocus();
  }

  @override
  void initState() {
    super.initState();
    final anim = widget.animation;
    if (anim != null) {
      // 进入动画结束的瞬间再聚焦，键盘与缩放动画彻底错开。
      anim.addStatusListener((status) {
        if (status == AnimationStatus.completed) _focus();
      });
    } else {
      // 没有动画（如底部弹层去掉 autofocus）：首帧后再聚焦一次即可，
      // 弹层出现动画是系统控制、时长很短，键盘不再与之同帧硬拼。
      WidgetsBinding.instance.addPostFrameCallback((_) => _focus());
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 统一底部弹层入口：参数与 showModalBottomSheet 一致，
/// 只把动画换成 iOS 手感，页面里无需各自传 sheetAnimationStyle。
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool useSafeArea = false,
  bool isDismissible = true,
  bool enableDrag = true,
  bool? showDragHandle,
  Color? backgroundColor,
  Color? barrierColor,
  ShapeBorder? shape,
  Clip? clipBehavior,
  BoxConstraints? constraints,
  double? elevation,
  bool useRootNavigator = false,
  RouteSettings? routeSettings,
  AnimationController? transitionAnimationController,

  /// 高频轻量选择器可传更快的动画（如 [kFastSheetAnimation]），减少弹出等待感。
  /// 默认仍用 iOS 手感 [kIosSheetAnimation]。
  AnimationStyle? animationStyle,
}) {
  // 平板/桌面：弹层居中限宽，避免铺满整屏被横向拉伸（Flutter 会自动 bottomCenter 对齐）。
  // 保留调用方传入的高度约束（如 maxHeight: 屏幕 0.72），仅补充宽度上限。
  final effective = isTabletWide(context)
      ? BoxConstraints(
          minWidth: constraints?.minWidth ?? 0,
          maxWidth: kSheetMaxWidth,
          minHeight: constraints?.minHeight ?? 0,
          maxHeight: constraints?.maxHeight ?? double.infinity,
        )
      : constraints;
  return showModalBottomSheet<T>(
    context: context,
    // 底部弹层不自动聚焦：去掉各输入框的 autofocus 后，用户点输入框才弹键盘，
    // 不再与滑入动画同帧叠加造成卡顿。
    builder: builder,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    showDragHandle: showDragHandle,
    backgroundColor: backgroundColor,
    barrierColor: barrierColor,
    shape: shape,
    clipBehavior: clipBehavior,
    constraints: effective,
    elevation: elevation,
    useRootNavigator: useRootNavigator,
    routeSettings: routeSettings,
    transitionAnimationController: transitionAnimationController,
    sheetAnimationStyle: animationStyle ?? kIosSheetAnimation,
  );
}

/// 居中的操作菜单对话框：屏幕正中弹出圆角卡片，用于「标题 + 选项卡 + 取消」这类
/// 短操作菜单（替代底部滑出弹层）。与 showAppSheet 共用 pal 配色与选项组件，
/// builder 内容无需改动；只把调用方的 showAppSheet 换成 showOptionDialog 即可。
///
/// - 居中卡片圆角 28、宽度自适应内容并限宽（平板不铺满）
/// - 复用 showAppDialog 同款 iOS 缩放淡入动画与遮罩，风格与全 App 居中对话框一致
/// - 用 MediaQuery.removePadding 抹掉 SafeArea 带入的系统安全区，避免卡片内多余留白
Future<T?> showOptionDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,

  /// 无外壳模式：不套白色大卡片、不加左右留白，内容自身即独立块。
  /// 分类「更多」菜单用它实现「独立等宽块」样式；其余弹窗保持默认白卡片。
  bool bare = false,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: '关闭弹窗',
    barrierColor: Colors.black.withValues(alpha: 0.42),
    transitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (ctx, anim, secAnim) => Center(
      child: MediaQuery.removePadding(
        context: ctx,
        removeTop: true,
        removeBottom: true,
        removeLeft: true,
        removeRight: true,
        // bare 模式保留固定宽度，保证块等宽、不随文字长短变化。
        child: SizedBox(
          width: bare ? 260 : null,
          child: ConstrainedBox(
            // 选项过多时限制在屏幕 80% 高度内并滚动，避免小屏 / 大字体溢出。
            constraints: BoxConstraints(
              maxWidth: 360,
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.8,
            ),
            child: bare
                ? SingleChildScrollView(child: builder(ctx))
                : Padding(
                    // 手机左右留白，避免居中卡片贴边。
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Material(
                      color: pal.surface,
                      borderRadius: BorderRadius.circular(22),
                      clipBehavior: Clip.antiAlias,
                      elevation: 0,
                      child: SingleChildScrollView(child: builder(ctx)),
                    ),
                  ),
          ),
        ),
      ),
    ),
    transitionBuilder: (ctx, anim, secAnim, child) =>
        AppDialogTransition(animation: anim, child: child),
  );
}
