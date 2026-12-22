import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/models/icon_library.dart'
    show materialIcon, emojiLineAsset;
import 'package:youshu_app/data/models/emoji_vector.dart'
    show vectorIconForEmoji, kEmojiVectorEntries;
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/widgets/avatar_image.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/utils/responsive.dart';
import 'package:youshu_app/shared/theme/app_theme.dart';

// 设计 Token 与共享卡片组件统一收敛到 shared/，此处 re-export 兼容旧调用。
export 'package:youshu_app/shared/theme/app_theme.dart'
    show kRadiusCard, kRadiusTile, kRadiusChip;
export 'package:youshu_app/shared/widgets/cards/app_card.dart'
    show groupTitle, card;

// 日期键工具随 common 一起可用：页面只 import common 就能拿到 todayDateKey / dateKey
export 'package:youshu_app/core/utils/date_keys.dart'
    show dateKey, todayDateKey, monthKeyOf, minuteStamp;

/// 十六进制颜色解析（'#RRGGBB' / 'RRGGBB' / 'AARRGGBB'）：解析失败用 fallback。
/// 之前 5 个页面各写一份 `int.tryParse(hex.replaceAll('#',''), radix:16)`，出错码不统一。
Color parseHexColor(String? hex, {int fallback = 0x1677FF}) {
  final raw = (hex ?? '').replaceAll('#', '').trim();
  final v = int.tryParse(raw, radix: 16);
  return Color((v ?? fallback) | 0xFF000000);
}

/// 文本输入的数值解析：空串 / 非法输入一律 0
num inputNumber(String raw) => num.tryParse(raw.trim()) ?? 0;

/// 文本输入的金额解析（double）
double inputDouble(String raw) => double.tryParse(raw.trim()) ?? 0;

/// 文本输入的整数解析
int inputInt(String raw) => int.tryParse(raw.trim()) ?? 0;

/// 图表 / 统计分类统一色板（图表页与回顾页共用，避免两套 iOS 色板并存）。
/// 深浅色各一套，切主题时分类色跟着变；配色拉开色相与明度，饼图更易区分。
List<Color> chartPalette() =>
    isDarkPalette ? kChartColorsDark : kChartColorsLight;

/// 勾选中标记：全 App 统一，跟随当前主题色（圆形实心 + 白勾）
Widget checkMark({double size = 18}) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: pal.tint, shape: BoxShape.circle),
      child: const Icon(Icons.check, size: 12, color: Colors.white),
    );

/// 选择器统一标题行：18/700 标题 + 右侧胶囊计数，
/// 让账户 / 分类 / 选项等底部选择器共用同一套头部观感。
Widget pickerHeader({
  required String title,
  String? trailing,
  EdgeInsets padding = const EdgeInsets.fromLTRB(20, 12, 20, 8),
}) {
  return Padding(
    padding: padding,
    child: Row(
      children: [
        Expanded(
          child: Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w700, color: pal.label)),
        ),
        if (trailing != null && trailing.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
                color: pal.surfaceAlt, borderRadius: BorderRadius.circular(20)),
            child: Text(trailing,
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: pal.secondary)),
          ),
      ],
    ),
  );
}

/// 选择器统一搜索框：淡底圆角 + 放大镜 + 清除按钮。
Widget pickerSearchField({
  required TextEditingController controller,
  required ValueChanged<String> onChanged,
  required String hint,
  VoidCallback? onClear,
}) {
  return Container(
    height: 42,
    margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      color: pal.surfaceAlt,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: pal.separator.withValues(alpha: 0.45)),
    ),
    child: Row(
      children: [
        Icon(Icons.search, size: 18, color: pal.tertiary),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            controller: controller,
            onChanged: onChanged,
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(fontSize: 13, color: pal.tertiary),
              filled: false,
              contentPadding: EdgeInsets.zero,
              border: InputBorder.none,
              isDense: true,
            ),
            style: TextStyle(fontSize: 13, color: pal.label),
          ),
        ),
        if (onClear != null)
          GestureDetector(
            onTap: onClear,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Icon(Icons.close, size: 16, color: pal.tertiary),
            ),
          ),
      ],
    ),
  );
}

/// 选择器分组小标题。
Widget pickerSectionLabel(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
      child: Text(
        text,
        style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
            color: pal.tertiary),
      ),
    );

/// 选择器分组容器：淡底圆角块 + hairline 分隔，区别于弹层底色。
Widget pickerGroup(List<Widget> rows) => Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      decoration: BoxDecoration(
          color: pal.surfaceAlt, borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Container(
                  height: 0.5,
                  margin: const EdgeInsets.only(left: 16),
                  color: pal.separator),
            rows[i],
          ],
        ],
      ),
    );

/// 失败类文案判定：[showAppToast] 未显式传 ok 时按文案自动选图标，
/// 页面不必逐个标注 ok:false，错误关键词集中在这一个正则里维护。
bool looksLikeErrorToast(String message) => _errorToastRe.hasMatch(message);

final _errorToastRe = RegExp(
    r'失败|错误|无效|不存在|不能为空|已存在|至少要|请先|请输入|请填写|请检查|请重试|请确保|没有|不能|不足|已过期|冲突|超限|有误|不支持|已满');

/// 全局轻提示：居中深色胶囊 + 状态图标（iOS HUD 风格），
/// 取代默认的整条黑色 SnackBar，删除/保存等结果反馈更精致。
/// ok 不传时按 [looksLikeErrorToast] 自动判定成功 / 失败图标。
void showAppToast(BuildContext context, String message,
    {bool? ok, String? actionLabel, VoidCallback? onAction}) {
  if (!context.mounted) return;
  final success = ok ?? !looksLikeErrorToast(message);
  final messenger = ScaffoldMessenger.of(context);
  final maxW = MediaQuery.sizeOf(context).width - 96;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(
    behavior: SnackBarBehavior.floating,
    backgroundColor: Colors.transparent,
    elevation: 0,
    padding: EdgeInsets.zero,
    shape: const RoundedRectangleBorder(),
    margin: EdgeInsets.fromLTRB(
        32, 0, 32, MediaQuery.of(context).padding.bottom + 22),
    duration: const Duration(milliseconds: 1800),
    content: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          constraints: BoxConstraints(maxWidth: maxW),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          decoration: BoxDecoration(
            color: isDarkPalette
                ? const Color(0xF22C2C2E)
                : const Color(0xF21C1C1E),
            borderRadius: BorderRadius.circular(100),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.16),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                success ? Icons.check_circle : Icons.error_outline,
                size: 17,
                color:
                    success ? const Color(0xFF34C759) : const Color(0xFFFF9F0A),
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  tr(message),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      height: 1.25,
                      color: Colors.white),
                ),
              ),
              if (actionLabel != null) ...[
                const SizedBox(width: 12),
                GestureDetector(
                  onTap: () {
                    messenger.hideCurrentSnackBar();
                    onAction?.call();
                  },
                  child: Text(actionLabel,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: pal.tint)),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  ));
}

/// 通用按压反馈：包住任意可点区域，按下轻微缩放 + 变暗，松手回弹。
/// 替代裸 GestureDetector——「点了没反应」是界面最常见的交互问题；
/// 主按钮 / 次级按钮 / 关闭钮 / 导航栏操作钮统一走这里。
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.scale = 0.97,
    this.opacity = 0.78,
    this.debounce = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double scale;
  final double opacity;

  /// 保存 / 提交类主操作传 true：节流窗口内连续点击只触发一次。
  final bool debounce;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  late final DebouncedAction _debounced =
      DebouncedAction(() => widget.onTap?.call());

  void _set(bool v) {
    if (_down == v || !mounted) return;
    setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap == null
          ? null
          : widget.debounce
              ? _debounced.call
              : widget.onTap,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOut,
        child: AnimatedOpacity(
          opacity: _down ? widget.opacity : 1,
          duration: const Duration(milliseconds: 90),
          child: widget.child,
        ),
      ),
    );
  }
}

/// 次级按钮：与 primaryButton 配套（sync/currency 不再各写一套）
Widget secondaryButton(String label, VoidCallback onTap) => Pressable(
      onTap: onTap,
      debounce: true,
      child: Container(
        height: 50,
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          color: pal.surfaceAlt,
          shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(14)),
        ),
        child: Text(tr(label),
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.w600, color: pal.tint)),
      ),
    );

/// 二级页顶部操作按钮：iOS 导航栏按钮（无底色，主题蓝图标）
Widget pageAction(
        {required IconData icon, required VoidCallback onTap, String? label}) =>
    Pressable(
      onTap: onTap,
      child: SizedBox(
        width: kMinTapTarget,
        height: kMinTapTarget,
        child: Center(
          child: label == null
              ? Icon(icon, size: 22, color: pal.tint)
              : Text(label,
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w400,
                      color: pal.tint)),
        ),
      ),
    );

/// 表单选择字段（iOS 风格）：淡底圆角行 + 右侧当前值 + 箭头，点击弹底部选择列表。
Widget formPickerRow({
  required String label,
  required String value,
  required VoidCallback onTap,
}) =>
    GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: ShapeDecoration(
          color: pal.surfaceAlt,
          shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(12)),
        ),
        child: Row(
          children: [
            Text(label, style: TextStyle(fontSize: 13, color: pal.secondary)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(value,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, color: pal.label)),
            ),
            const SizedBox(width: 4),
            Icon(CupertinoIcons.chevron_right, size: 14, color: pal.chevron),
          ],
        ),
      ),
    );

/// 底部单列选择器（iOS 风格）：用于替代 Material 下拉菜单。
Future<String?> showAppPickerSheet(
  BuildContext context, {
  required String title,
  required List<(String, String)> options,
  String? selected,
}) =>
    showAppSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  pickerHeader(title: title),
                  pickerGroup([
                    for (final o in options)
                      pickRow(
                        title: o.$2,
                        selected: o.$1 == selected,
                        onTap: () => Navigator.pop(ctx, o.$1),
                      ),
                  ]),
                ],
              ),
            ));

/// 轻量导航箭头（月份 / 期间切换、关闭弹层）：无底色，点击区 36×36。
Widget navArrow(IconData icon, VoidCallback onTap, {double size = 20}) =>
    GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: kMinTapTarget,
        height: kMinTapTarget,
        child: Center(child: Icon(icon, size: size, color: pal.tint)),
      ),
    );

/// 弹层右上角关闭按钮：无底色，视觉为 18pt 灰色 ×。
/// 有按压反馈：纯图标按钮点了没反应是常见交互问题。
/// 热区 44×44，满足 iOS 最小触控区域，视觉仍保持紧凑。
Widget closeButton(VoidCallback onTap, {Color? color}) => Pressable(
      onTap: onTap,
      child: SizedBox(
        width: kMinTapTarget,
        height: kMinTapTarget,
        child: Center(
            child: Icon(Icons.close, size: 18, color: color ?? pal.secondary)),
      ),
    );

/// 连续点击 / 重复提交防抖器。
///
/// 用于保存、删除、提交等「一次业务动作只能触发一次」的入口；
/// 节流窗口内的后续点击直接忽略，避免异步保存期间用户连点造成重复写入。
class DebouncedAction {
  DebouncedAction(this._action,
      {this.interval = const Duration(milliseconds: 500)});

  final VoidCallback _action;
  final Duration interval;
  DateTime? _lastRun;

  void call() {
    final now = DateTime.now();
    if (_lastRun != null && now.difference(_lastRun!) < interval) return;
    _lastRun = now;
    _action();
  }

  /// 异常后允许立即重试，不必等节流窗口结束。
  void reset() => _lastRun = null;
}

/// 二级页统一外壳：与 Web `.page` 同构
/// head（32 圆返回 + 居中 20/700 标题 + 11 副标题 + 右侧圆钮）+ 滚动内容 + 可选 footer
/// 主 Tab 页的大标题折叠外壳（iOS 26 行为）：
/// - 大标题/操作行作为第一个 sliver 随内容滚走；
/// - 滚动超过 [collapseAt] 后，顶部浮现玻璃紧凑标题条；
/// - 内容可一直滚到悬浮玻璃标签栏下方。
class TabLargeTitlePage extends StatefulWidget {
  final String title;
  final Widget header;
  final List<Widget> children;
  final EdgeInsets padding;
  final double collapseAt;

  const TabLargeTitlePage({
    super.key,
    required this.title,
    required this.header,
    required this.children,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 96),
    this.collapseAt = 56,
  });

  @override
  State<TabLargeTitlePage> createState() => _TabLargeTitlePageState();
}

class _TabLargeTitlePageState extends State<TabLargeTitlePage> {
  final _ctl = ScrollController();
  bool _collapsed = false;

  @override
  void initState() {
    super.initState();
    _ctl.addListener(_onScroll);
  }

  @override
  void dispose() {
    _ctl.removeListener(_onScroll);
    _ctl.dispose();
    super.dispose();
  }

  void _onScroll() {
    final v = _ctl.hasClients && _ctl.offset > widget.collapseAt;
    if (v != _collapsed) setState(() => _collapsed = v);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        CustomScrollView(
          controller: _ctl,
          slivers: [
            SliverToBoxAdapter(child: widget.header),
            SliverPadding(
              padding: widget.padding,
              // 用 builder 懒加载：SliverChildListDelegate 会一次性构建全部子项，
              // 账单上千条时光是构建 widget 就会卡住首屏。builder 只构建可视区域。
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, i) => widget.children[i],
                  childCount: widget.children.length,
                  addAutomaticKeepAlives: false,
                  addRepaintBoundaries: false,
                ),
              ),
            ),
          ],
        ),
        // 顶部滚动边缘：紧凑标题条。用接近实色的渐变替代 useOwnLayer 玻璃，
        // 避免滚动时每帧做高斯合成导致掉帧（与底栏同一套优化策略）。
        if (_collapsed)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              height: 50,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: isDarkPalette
                      ? [const Color(0xF226262A), const Color(0xE626262A)]
                      : [const Color(0xF7FFFFFF), const Color(0xEEFFFFFF)],
                ),
                border: Border(
                  bottom: BorderSide(
                    color: pal.separator.withValues(alpha: 0.6),
                    width: 0.5,
                  ),
                ),
              ),
              child: Center(
                child: Text(
                  tr(widget.title),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: pal.label),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class IcosPage extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final List<Widget> actions;
  final String? subtitle;
  final Widget? footer;
  final EdgeInsets padding;

  /// 用自定义控件替换居中标题（Web 的 page({center})：分段控件等）
  final Widget? center;

  const IcosPage({
    super.key,
    required this.title,
    required this.children,
    this.actions = const [],
    this.subtitle,
    this.footer,
    this.center,
    this.padding = const EdgeInsets.fromLTRB(16, 4, 16, 28),
  });

  @override
  Widget build(BuildContext context) {
    final column = Column(
      children: [
        _head(context),
        Expanded(
          child: ListView(padding: padding, children: children),
        ),
        if (footer != null)
          Padding(
            padding: EdgeInsets.fromLTRB(
                16, 6, 16, 10 + MediaQuery.of(context).padding.bottom),
            child: footer,
          ),
      ],
    );
    return Scaffold(
      backgroundColor: pal.bg,
      body: SafeArea(
        bottom: false,
        // 平板/桌面：内容居中限宽，避免表单和列表被拉得过长；手机保持铺满。
        child: isTabletWide(context)
            ? Center(
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(maxWidth: kPageContentMaxWidth),
                  child: column,
                ),
              )
            : column,
      ),
    );
  }

  Widget _head(BuildContext context) {
    return SizedBox(
      height: 52,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            SizedBox(
              width: 48,
              child: Align(
                alignment: Alignment.centerLeft,
                child: GestureDetector(
                  onTap: () => Navigator.of(context).maybePop(),
                  behavior: HitTestBehavior.opaque,
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: Icon(Icons.chevron_left, size: 28, color: pal.tint),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (center != null)
                    center!
                  else
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                          color: pal.label),
                    ),
                  if (center == null &&
                      subtitle != null &&
                      subtitle!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: pal.secondary),
                      ),
                    ),
                ],
              ),
            ),
            // 单个操作保留原来的 48px 最小宽度；多个图标按 40px/个。
            // 用 minWidth 而非固定 width：像账户排序页的 TextButton('保存')
            // 这类文字操作比图标宽，固定 48px 会右侧溢出（Flutter 3.50 起报错）。
            // 让内容按需撑开，图标按钮仍保持原有紧凑布局。
            if (actions.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: actions.length * 40.0 < 48.0
                      ? 48.0
                      : actions.length * 40.0,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [for (final a in actions) a],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 设置行（iOS 分组列表行）：29×29 淡底图标 + 15 名称 + 右侧值/开关 + 16 箭头
Widget settingRow({
  IconData? icon,
  String? iconAsset,
  required String label,
  String? value,
  Widget? toggle,
  VoidCallback? onTap,
  Color? iconColor,
  bool danger = false,
}) {
  return Material(
    type: MaterialType.transparency,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: SizedBox(
          height: 52,
          child: Row(
            children: [
              if (icon != null || iconAsset != null)
                Container(
                  width: 29,
                  height: 29,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: pal.iconTile,
                      borderRadius: BorderRadius.circular(8)),
                  child: iconAsset != null
                      ? icoGlyph(iconAsset, size: 17)
                      : Icon(icon, size: 17, color: iconColor ?? pal.tint),
                ),
              if (icon != null || iconAsset != null) const SizedBox(width: 12),
              Expanded(
                child: Text(
                  tr(label),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w400,
                      color: danger ? pal.red : pal.label),
                ),
              ),
              if (value != null)
                Flexible(
                  // tight：让数值区占满自己那一半并把文字贴到右侧箭头旁，
                  // loose 时只会按文字固有宽度占位，右侧留出一大截空白，看起来像居中。
                  fit: FlexFit.tight,
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 14, color: pal.secondary),
                  ),
                ),
              if (toggle != null) ...[const SizedBox(width: 6), toggle],
              if (onTap != null) ...[
                const SizedBox(width: 4),
                Icon(CupertinoIcons.chevron_right,
                    size: 15, color: pal.chevron),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// 选项行（iOS 列表行）：34×34 淡底图标 + 15 标题 + 12 副标题 + 右侧内容
Widget optionRow({
  IconData? icon,
  String? iconAsset,
  Widget? iconChild,
  required String title,
  /// 自定义标题：需要单独排版卡号尾号等后缀时传入，优先于 [title]。
  Widget? titleWidget,
  String? sub,
  Widget? right,
  VoidCallback? onTap,
  Color? iconColor,
  Color? titleColor,
  double iconSize = 34,
  EdgeInsets padding = const EdgeInsets.fromLTRB(16, 10, 16, 10),
}) {
  final hasIcon = icon != null || iconAsset != null || iconChild != null;
  return Material(
    type: MaterialType.transparency,
    child: InkWell(
      onTap: onTap,
      child: Container(
        padding: padding,
        child: Row(
          children: [
            if (hasIcon)
              Container(
                width: iconSize,
                height: iconSize,
                alignment: Alignment.center,
                // 淡灰磁贴：与白色卡片形成轻微层次，又不抢内容注意力
                decoration: BoxDecoration(
                    color: pal.iconTile,
                    borderRadius: BorderRadius.circular(9)),
                child: iconChild ??
                    (iconAsset != null
                        ? icoGlyph(iconAsset, size: iconSize * 0.56)
                        : Icon(icon,
                            size: iconSize * 0.56,
                            color: iconColor ?? pal.tint)),
              ),
            if (hasIcon) const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (titleWidget != null)
                    titleWidget
                  else
                    Text(tr(title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w400,
                            color: titleColor ?? pal.label)),
                  if (sub != null && sub.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(tr(sub),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: pal.secondary)),
                    ),
                ],
              ),
            ),
            if (right != null) ...[
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Align(alignment: Alignment.centerRight, child: right),
              ),
            ],
            // Web：可点的行右侧数值后面都跟一个小箭头（开关行除外）
            if (onTap != null && (right == null || right is Text)) ...[
              const SizedBox(width: 5),
              Icon(CupertinoIcons.chevron_right, size: 15, color: pal.chevron),
            ],
          ],
        ),
      ),
    ),
  );
}

/// 单选项行（iOS 列表 / 底部选择器）：左侧可选图标 + 标题 + 右侧勾选。
/// 与 optionRow 的区别是不显示 chevron，右侧固定留给勾选标记。
Widget pickRow({
  IconData? icon,
  String? iconAsset,
  Widget? iconChild,
  required String title,
  Widget? titleWidget,
  String? sub,
  required bool selected,
  VoidCallback? onTap,
  Color? iconColor,
  Color? titleColor,
  double iconSize = 34,
  EdgeInsets padding = const EdgeInsets.fromLTRB(16, 10, 16, 10),
}) =>
    optionRow(
      icon: icon,
      iconAsset: iconAsset,
      iconChild: iconChild,
      title: title,
      titleWidget: titleWidget,
      sub: sub,
      right: selected ? checkMark(size: 20) : const SizedBox.shrink(),
      onTap: onTap,
      iconColor: iconColor,
      titleColor: titleColor,
      iconSize: iconSize,
      padding: padding,
    );

/// 胶囊 chip（iOS）：选中时主题色淡底 + 主题色加粗文字，未选淡灰底。
Widget pillChip({
  required String label,
  bool selected = false,
  VoidCallback? onTap,
  Color? color,
}) {
  final c = color ?? pal.tint;
  return GestureDetector(
    onTap: onTap,
    behavior: HitTestBehavior.opaque,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: selected ? c.withValues(alpha: 0.14) : pal.surfaceAlt,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          color: selected ? c : pal.label,
        ),
      ),
    ),
  );
}

/// 图表卡（Web: .chart-card）：标题 + 右上说明 + 注释 + 内容
Widget chartCard({
  required String title,
  String? right,
  String? note,
  IconData? noteIcon,
  List<Widget> children = const [],
  EdgeInsets margin = const EdgeInsets.only(top: 14),
  bool noteAtBottom = false,
}) =>
    Container(
      margin: margin,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: BorderRadius.circular(kRadiusCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: pal.label)),
              ),
              if (right != null)
                Text(right,
                    style: TextStyle(fontSize: 11, color: pal.secondary)),
            ],
          ),
          if (note != null && !noteAtBottom) ...[
            const SizedBox(height: 8),
            _chartNote(note, noteIcon),
          ],
          ...children,
          if (note != null && noteAtBottom) ...[
            const SizedBox(height: 10),
            _chartNote(note, noteIcon),
          ],
        ],
      ),
    );

Widget _chartNote(String note, IconData? icon) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon != null) ...[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 13, color: pal.secondary),
          ),
          const SizedBox(width: 5),
        ],
        Expanded(
          child: Text(note,
              style: TextStyle(
                  fontSize: 10.5, height: 1.45, color: pal.secondary)),
        ),
      ],
    );

/// 空状态（Web: .empty-state）：56 圆角图标 + 15/700 标题 + 12.5 说明 + 可选操作按钮
Widget emptyState(
        {required IconData icon,
        required String title,
        String? text,
        Widget? action,
        double pad = 34}) =>
    Padding(
      padding: EdgeInsets.symmetric(vertical: pad, horizontal: 12),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              // 空状态图标底：中性淡底，避免整页出现大块彩色
              color: pal.surfaceAlt,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(icon, size: 28, color: pal.secondary),
          ),
          const SizedBox(height: 12),
          Text(title,
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w600, color: pal.label)),
          if (text != null) ...[
            const SizedBox(height: 4),
            Text(text,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 12.5, height: 1.5, color: pal.secondary)),
          ],
          if (action != null) ...[
            const SizedBox(height: 16),
            action,
          ],
        ],
      ),
    );

/// 页面级三态视图：载入 / 空 / 错误，统一图标、文案与重试入口。
/// 只返回内容区，由调用方决定是否套 Scaffold，避免限定页面外壳。
enum AppViewState { loading, empty, error }

Widget appStateView({
  required AppViewState state,
  String? message,
  VoidCallback? onRetry,
  IconData? icon,
  double pad = 34,
}) {
  switch (state) {
    case AppViewState.loading:
      return Padding(
        padding: EdgeInsets.symmetric(vertical: pad),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(strokeWidth: 2.4),
            if (message != null && message.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(message,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: pal.secondary)),
            ],
          ],
        ),
      );
    case AppViewState.empty:
      return emptyState(
        icon: icon ?? Icons.inbox_outlined,
        title: message ?? '暂无数据',
        pad: pad,
      );
    case AppViewState.error:
      return Padding(
        padding: EdgeInsets.symmetric(vertical: pad, horizontal: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: pal.redSoft,
                borderRadius: BorderRadius.circular(18),
              ),
              child:
                  Icon(icon ?? Icons.error_outline, size: 28, color: pal.red),
            ),
            const SizedBox(height: 12),
            Text(message ?? '加载失败，请重试',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: pal.label)),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              primaryButton('重试', onRetry),
            ],
          ],
        ),
      );
  }
}

Widget fieldHint(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
      child: Text(tr(text),
          style: TextStyle(fontSize: 10.5, height: 1.55, color: pal.secondary)),
    );

/// 兼容旧调用：简化导航行
Widget navRow(
        {required String label,
        String? value,
        required VoidCallback? onTap,
        bool danger = false,
        Widget? leading}) =>
    InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(13, 0, 13, 0),
        child: SizedBox(
          height: 50,
          child: Row(
            children: [
              if (leading != null) ...[leading, const SizedBox(width: 10)],
              Expanded(
                child: Text(label,
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: danger ? pal.red : pal.label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ),
              if (value != null)
                Text(value,
                    style: TextStyle(fontSize: 11.5, color: pal.secondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              if (onTap != null) ...[
                const SizedBox(width: 4),
                Icon(CupertinoIcons.chevron_right,
                    size: 13, color: pal.chevron),
              ],
            ],
          ),
        ),
      ),
    );

Color hexColor(String hex, [int fallbackArgb = kFallbackAccentArgb]) {
  var h = hex.replaceFirst('#', '').toUpperCase();
  if (h.length == 6) h = 'FF$h';
  return Color(int.tryParse(h, radix: 16) ?? fallbackArgb);
}

/// Web 风格标签胶囊（对齐 Web .tag-chip / .rec-tag.user）：
/// 标签自身颜色 12% 淡底 + 彩色加粗文字 + 全圆角胶囊。
Widget tagChip(String name, String color,
    {double fontSize = 10.5, double padH = 8, double padV = 2}) {
  final c = hexColor(color.isEmpty ? '#0A84FF' : color);
  return Container(
    padding: EdgeInsets.symmetric(horizontal: padH, vertical: padV),
    decoration: BoxDecoration(
      color: c.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            fontSize: fontSize, fontWeight: FontWeight.w700, color: c)),
  );
}

/// Web 风格标签图标（对齐 Web .tag-ic）：30x30 淡彩底圆角方 + 彩色 tag 图标。
Widget tagIcon(String color,
    {double size = 30, double radius = 9, double iconSize = 17}) {
  final c = hexColor(color.isEmpty ? '#0A84FF' : color);
  return Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(radius)),
    child: Icon(Icons.sell, size: iconSize, color: c),
  );
}

/// 图片按显示尺寸解码：图标资源原图往往比展示尺寸大很多，
/// 一次性解码几十张会在打开记账页/列表时造成明显掉帧。
int _cachePx(double logical) {
  final views = WidgetsBinding.instance.platformDispatcher.views;
  final dpr = views.isEmpty ? 3.0 : views.first.devicePixelRatio;
  return (logical * dpr * 1.3).round();
}

/// 预热图片类图标（品牌 logo 等）：App 启动后空闲时先解码一遍，
/// 首次打开记账页 / 资产页时不再因为批量解码掉帧。
void precacheIconAssets(BuildContext context, Iterable<String> icons,
    {double size = 40}) {
  final seen = <String>{};
  for (final raw in icons) {
    final ic = raw.trim();
    if (!(ic.endsWith('.webp') || ic.endsWith('.png') || ic.endsWith('.jpg'))) {
      continue;
    }
    final path = ic.startsWith('assets/') ? ic : 'assets/icons/$ic';
    if (!seen.add(path)) continue;
    precacheImage(ResizeImage(AssetImage(path), width: _cachePx(size)), context,
        onError: (_, __) {});
  }
}

/// 线性徽章的描边色（外框 + 线稿共用）。
///
/// 线性徽章是无填充的描边风格，描边色必须和背景有足够对比：
/// - 浅色主题：底色加深（原 ×0.52），在白/浅灰磁贴上是深色线稿，清晰；
/// - 深色主题：底色提亮（向白混合 35%），否则中深色描边画在 #2C2C2E
///   这类深色磁贴上对比度极低，线性图标会「看不见」。
///
/// 抽成顶层纯函数便于单测：深浅两套都应保证与各自背景有足够明度差。
Color linearBadgeStroke(Color bg, {required bool dark}) {
  if (dark) return Color.lerp(bg, Colors.white, 0.35) ?? bg;
  return Color.fromARGB(255, (bg.red * 0.52).round(), (bg.green * 0.52).round(),
      (bg.blue * 0.52).round());
}

/// 去掉 Emoji 变体符后再查矢量映射。
/// 同一 emoji 在不同平台可能存成 `♨`（U+2668）或 `♨️`（U+2668 U+FE0F），
/// 带 ZWJ 的组合（如 👩‍🏫）也可能有/无连接符；规范化后才稳定命中。
IconData? vectorIconOf(String glyph) {
  final normalized = glyph
      .replaceAll('\uFE0F', '')
      .replaceAll('\uFE0E', '')
      .replaceAll('\u200D', '')
      .trim();
  final direct = vectorIconForEmoji(glyph) ?? vectorIconForEmoji(normalized);
  if (direct != null) return direct;
  // 映射表的 key 也可能带变体符：逐项做同样规范化后比对。
  for (final entry in kEmojiVectorEntries) {
    final key = entry.$1
        .replaceAll('\uFE0F', '')
        .replaceAll('\uFE0E', '')
        .replaceAll('\u200D', '');
    if (key == normalized) return entry.$2;
  }
  return null;
}

/// 图标字形：支持 Web 同款 assets/icons/*.webp 与 svg:xxx 语义图标
Widget icoGlyph(String icon, {double size = 22, Color? color}) {
  final ic = icon.trim();
  // 线性图标选择器：mat:rice_bowl → Material Icons outlined 描边图标
  if (ic.startsWith('mat:') && ic.length > 4) {
    final glyph = materialIcon(ic.substring(4));
    if (glyph != null) return Icon(glyph, size: size, color: color ?? pal.tint);
    return Icon(Icons.category_outlined,
        size: size * 0.85, color: color ?? pal.secondary);
  }
  // 系统内置二级分类用 Emoji 作图标：emoji:🍜 → 直接渲染字符
  if (ic.startsWith('emoji:') && ic.length > 6) {
    return Text(ic.substring(6),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: size * 0.92, height: 1));
  }
  // 彩色徽章：cbadge:<emoji>:<colorHex> → 柔和彩色圆角底 + 彩色 Emoji。
  // 每个二级分类按自身名称取底色，保证同组不同项图标各不相同，
  // 也与纯 Emoji Tab（裸字符、无底）明显区分。
  if (ic.startsWith('cbadge:') && ic.length > 7) {
    final parts = ic.split(':');
    final glyph = parts.length > 1 ? parts[1] : '';
    final bg =
        parseHexColor(parts.length > 2 ? parts[2] : null, fallback: 0xFFE8EAF0);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(size * 0.30),
      ),
      child: Text(glyph,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: size * 0.62, height: 1)),
    );
  }
  // 线性徽章：lbadge:<emoji>:<colorHex> → 彩色徽章的白描版。
  // 同一 emoji 的描边线稿（从彩色图描出）+ 同底色加深的描边圆角底，
  // 与彩色 Tab 的 cbadge 逐项一一对应，保证两者样式相似、每项各不相同。
  if (ic.startsWith('lbadge:') && ic.length > 7) {
    final parts = ic.split(':');
    final glyph = parts.length > 1 ? parts[1] : '';
    final bg =
        parseHexColor(parts.length > 2 ? parts[2] : null, fallback: 0xFFE8EAF0);
    // 描边随主题自适应：浅色加深、深色提亮，保证在各自磁贴背景上都看得清
    final stroke = linearBadgeStroke(bg, dark: isDarkPalette);
    // 优先用矢量图标：边缘干净、象形度高，描边色同样跟随深浅主题。
    // 未命中映射的 emoji 回退原描边线稿，保证历史账本兼容。
    final vector = vectorIconOf(glyph);
    final inner = vector != null
        ? Icon(vector, size: size * 0.68, color: stroke)
        : Image.asset(
            emojiLineAsset(glyph),
            width: size * 0.62,
            height: size * 0.62,
            fit: BoxFit.contain,
            cacheWidth: _cachePx(size * 0.62),
            filterQuality: FilterQuality.medium,
            // 白色线稿染成描边色；资产缺失时回退为普通 Emoji 字符
            color: stroke,
            colorBlendMode: BlendMode.srcIn,
            errorBuilder: (_, __, ___) => Text(glyph,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: size * 0.52, height: 1)),
          );
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border.all(color: stroke, width: size * 0.055),
        borderRadius: BorderRadius.circular(size * 0.30),
      ),
      child: inner,
    );
  }
  if (ic.endsWith('.webp') ||
      ic.endsWith('.png') ||
      ic.endsWith('.jpg') ||
      ic.endsWith('.svg')) {
    final path = ic.startsWith('assets/') ? ic : 'assets/icons/$ic';
    final img = Image.asset(
      path,
      width: size,
      height: size,
      fit: BoxFit.contain,
      cacheWidth: _cachePx(size),
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) => Icon(Icons.category_outlined,
          size: size * 0.85, color: color ?? pal.secondary),
    );
    // 线性描边线稿（白色+透明底）：染成主题色 / 传入色，与彩色图标同图形
    // 但可随时深浅色自适应，避免纯黑线稿在深色模式下看不见。
    if (ic.contains('_line.webp')) {
      return ColorFiltered(
        colorFilter: ColorFilter.mode(color ?? pal.tint, BlendMode.srcIn),
        child: img,
      );
    }
    return img;
  }
  final glyph = const {
    'svg:bank': Icons.account_balance,
    'svg:wallet': Icons.account_balance_wallet,
    'svg:card': Icons.credit_card,
    'svg:creditCard': Icons.credit_card,
    'svg:gift': Icons.card_giftcard,
    'svg:cash': Icons.payments_outlined,
    'svg:invest': Icons.trending_up,
    'svg:coin': Icons.monetization_on_outlined,
    'svg:shield': Icons.shield_outlined,
    'svg:book': Icons.menu_book_outlined,
    'svg:receivable': Icons.call_received,
    'svg:payable': Icons.call_made,
    'svg:recharge': Icons.contactless_outlined,
    'svg:saving': Icons.savings_outlined,
    // 账户预设图标（对齐原版通用黄底图标）
    'svg:pocket': Icons.account_balance_wallet_outlined,
    'svg:bus': Icons.directions_bus_outlined,
    'svg:meal': Icons.restaurant_outlined,
    'svg:phone': Icons.smartphone_outlined,
    'svg:member': Icons.card_membership_outlined,
    'svg:fuel': Icons.local_gas_station_outlined,
    'svg:deposit': Icons.savings_outlined,
    'svg:apple': Icons.apple,
    'svg:transit': Icons.directions_transit_outlined,
    'svg:insurance': Icons.verified_user_outlined,
    'svg:stock': Icons.candlestick_chart_outlined,
    'svg:fund': Icons.show_chart,
    'svg:gold': Icons.workspaces_outline,
    'svg:futures': Icons.timeline,
    'svg:crypto': Icons.currency_bitcoin,
    'svg:fixed': Icons.savings_outlined,
    'svg:medical': Icons.health_and_safety_outlined,
    'svg:pension': Icons.elderly_outlined,
    'svg:passbook': Icons.menu_book_outlined,
    'svg:home': Icons.home_outlined,
    'svg:family': Icons.favorite_border,
    'svg:loan': Icons.account_balance_outlined,
    'svg:asset': Icons.inventory_2_outlined,
    'svg:lend': Icons.swipe_right_alt,
    'svg:borrow': Icons.swipe_left_alt,
  }[ic];
  if (glyph != null) return Icon(glyph, size: size, color: color ?? pal.tint);
  return Icon(Icons.category_outlined,
      size: size * 0.85, color: color ?? pal.secondary);
}

/// 账户类型分色（对齐 Web .acc-svg.type-* 渐变）：
/// fund 蓝 / credit 红 / recharge 黄 / invest 绿 / receivable 紫 / payable 粉 / rc 金。
/// 资产页账户行与「选择类型」页统一使用，保证同一账户图标两处一致。
List<Color> accountTypeGradient(String type) {
  switch (type) {
    case 'credit':
    case 'huabei':
      return kCreditGradient;
    case 'recharge':
      return kRechargeGradient;
    case 'invest':
    case 'investChart':
    case 'safe':
      // 理财类改用白底（深色模式用深灰底），不再用墨绿色块
      return isDarkPalette
          ? const <Color>[Color(0xFF2A313C), Color(0xFF1F242C)]
          : const <Color>[Color(0xFFFFFFFF), Color(0xFFF2F5FA)];
    case 'receivable':
      return kReceivableGradient;
    case 'payable':
      return kPayableGradient;
    case 'rc':
      return kRcGradient;
    case 'benefit':
      return kBenefitGradient;
    case 'fund':
    default:
      return kFundGradient;
  }
}

/// 账户类型分色图标（对齐 Web）：
/// 通用图标 = 类型渐变底 + 白色字形；品牌图 = 渐变底上裁切 logo。
/// shape 为 circle（选择类型页）或 rounded（资产页账户行）。
Widget accountTypeIcon(
  String type,
  String icon, {
  double size = 34,
  bool circle = false,
  double glyphSize = 18,
}) {
  final colors = accountTypeGradient(type);
  final neutral = type == 'invest' || type == 'investChart' || type == 'safe';
  final glyphColor = neutral ? pal.tint : Colors.white;
  final borderRadius = circle
      ? BorderRadius.circular(size / 2)
      : BorderRadius.circular(size * 0.294);
  final isAsset = icon.endsWith('.webp') ||
      icon.endsWith('.png') ||
      icon.endsWith('.jpg') ||
      icon.endsWith('.svg');
  return Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      borderRadius: borderRadius,
      border: neutral ? Border.all(color: pal.separator, width: 0.8) : null,
      gradient: LinearGradient(
        colors: colors,
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
    child: isAsset
        ? Image.asset(
            icon.startsWith('assets/') ? icon : 'assets/icons/$icon',
            width: size,
            height: size,
            fit: BoxFit.cover,
            cacheWidth: _cachePx(size),
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, __, ___) =>
                Icon(Icons.account_balance, size: glyphSize, color: glyphColor),
          )
        : icoGlyph(icon, size: glyphSize, color: glyphColor),
  );
}

/// 彩色图标方块（对齐 Web 的分类 / 账户图标磁贴）
Widget iconTile({
  required String icon,
  required String fallback,
  String color = '#7C8DB5',
  double size = 40,
  double radius = 11,
  double glyphScale = 0.62,
}) {
  final tint = hexColor(color);
  final isAsset =
      icon.endsWith('.webp') || icon.endsWith('.png') || icon.endsWith('.jpg');
  return Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [
          tint.withValues(alpha: isDarkPalette ? 0.28 : 0.20),
          tint.withValues(alpha: isDarkPalette ? 0.14 : 0.09),
        ],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(radius),
    ),
    child: isAsset
        ? icoGlyph(icon, size: size * glyphScale)
        : (icon.isEmpty
            ? Text(fallback.isEmpty ? '?' : fallback.characters.first,
                style: TextStyle(
                    fontSize: size * 0.36,
                    fontWeight: FontWeight.w700,
                    color: tint))
            : icoGlyph(icon, size: size * 0.5, color: tint)),
  );
}

Widget dot(String hex, {double size = 10}) {
  var h = hex.replaceFirst('#', '').toUpperCase();
  if (h.length == 6) h = 'FF$h';
  final v = int.tryParse(h, radix: 16) ?? kFallbackAccentArgb;
  return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
          color: Color(v), borderRadius: BorderRadius.circular(size / 2)));
}

/// 分段控件（iOS segmented）：淡灰轨道 + 白色选中块。
/// 默认按内容宽度排列（min）；传 [expanded] 时等分铺满整行，
/// 记账类型切换 / 股票市场切换 / 金额弹层选项都用这一种实现。
Widget icosSegmented(
    List<(String, String)> items, String value, ValueChanged<String> onTap,
    {bool expanded = false,
    double? height,
    double fontSize = 13,
    Color? selectedColor}) {
  Widget item((String, String) it) {
    final on = value == it.$1;
    return GestureDetector(
      onTap: () => onTap(it.$1),
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: expanded ? (height ?? 34) - 6 : null,
        alignment: expanded ? Alignment.center : null,
        padding: expanded
            ? EdgeInsets.zero
            : const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: BoxDecoration(
          color: on ? pal.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(expanded ? 9 : 7),
          boxShadow: on
              ? const [
                  BoxShadow(
                      color: Color(0x1A000000),
                      blurRadius: 4,
                      offset: Offset(0, 1))
                ]
              : null,
        ),
        child: Text(
          it.$2,
          maxLines: 1,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: on ? FontWeight.w600 : FontWeight.w400,
            color: on ? (selectedColor ?? pal.label) : pal.secondary,
          ),
        ),
      ),
    );
  }

  return Container(
    height: expanded ? height : null,
    padding: EdgeInsets.all(expanded ? 3 : 2),
    decoration: BoxDecoration(
        color: pal.surfaceAlt,
        borderRadius: BorderRadius.circular(expanded ? 12 : 9)),
    child: Row(
      mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
      children: [
        for (final it in items)
          if (expanded) Expanded(child: item(it)) else item(it),
      ],
    ),
  );
}

/// 虚线圆角框（Web 的「＋ 添加」磁贴用 dashed border）
Widget dashedTile(
        {double size = 38, double radius = 11, required Widget child}) =>
    CustomPaint(
      painter: _DashedRRectPainter(radius: radius, color: pal.separator),
      child: SizedBox(width: size, height: size, child: Center(child: child)),
    );

class _DashedRRectPainter extends CustomPainter {
  final double radius;
  final Color color;
  _DashedRRectPainter({required this.radius, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0.6, 0.6, size.width - 1.2, size.height - 1.2),
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      const dash = 4.0, gap = 3.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + dash), paint);
        d += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter old) =>
      old.color != color || old.radius != radius;
}

/// 开关（iOS 风格）：44×26 胶囊，开启为系统绿
Widget icosSwitch(bool on, ValueChanged<bool> onChange) => GestureDetector(
      onTap: () => onChange(!on),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 44,
        height: 26,
        padding: const EdgeInsets.all(3),
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        decoration: BoxDecoration(
          color: on
              ? (isDarkPalette
                  ? const Color(0xFF30D158)
                  : const Color(0xFF34C759))
              : pal.track,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x26000000), blurRadius: 3, offset: Offset(0, 1))
            ],
          ),
        ),
      ),
    );

/// 主按钮：iOS 实心填充按钮（主题蓝 + 连续圆角），不再使用渐变与彩色投影
Widget primaryButton(String label, VoidCallback onTap) => Pressable(
      onTap: onTap,
      debounce: true,
      child: Container(
        height: 50,
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          color: pal.tint,
          shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(16)),
        ),
        child: Text(tr(label),
            style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: Colors.white)),
      ),
    );

Future<String?> askText(BuildContext context, String title, String current,
        {String? hint, int maxLength = 20}) =>
    appAskText(context, title, current, hint: hint, maxLength: maxLength);

/// 统一点击式数字输入框：不弹系统键盘，点击打开带 + - × ÷ 的计算器弹层。
/// 写入 ctl 后调用 [onChanged]（通常是 setState），保证页面刷新。
Widget appNumberField(
  BuildContext context, {
  required String label,
  required TextEditingController ctl,
  String? hint,
  VoidCallback? onChanged,

  /// 保留小数位数：金额默认 2 位；基金净值传 4 位。
  int decimals = 2,
}) {
  // 标签放在输入框「外侧上方」而非 Material 的浮动 labelText：
  // 全局输入框是 filled + 无边框，浮动 label 会压在框顶并被 card 的裁剪切掉上半截。
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 2, bottom: 6),
        child:
            Text(label, style: TextStyle(fontSize: 12, color: pal.secondary)),
      ),
      TextField(
        controller: ctl,
        keyboardType: TextInputType.none,
        showCursor: false,
        onTap: () async {
          final v = await appAskNumber(
            context,
            title: label,
            initial: inputDouble(ctl.text.trim()),
            decimals: decimals,
          );
          if (v == null) return;
          var text = v.toStringAsFixed(decimals);
          if (decimals > 0) text = text.replaceFirst(RegExp(r'\.?0+$'), '');
          ctl.text = text.isEmpty || text == '-' ? '0' : text;
          onChanged?.call();
        },
        decoration: InputDecoration(
          hintText: hint ?? '0.00',
          suffixIcon:
              Icon(Icons.calculate_outlined, size: 18, color: pal.tertiary),
        ),
      ),
    ],
  );
}

Future<bool?> askConfirm(BuildContext context, String title, String message,
        {String okText = '确定', bool danger = true}) =>
    appConfirm(context, title, message, okText: okText, danger: danger);

/// 用户头像（右上角入口与「我的」页共用）
/// 同一张图 + 同一枚浅蓝底圈，保证两处看起来是同一个头像；
/// 线稿图在深色底上会糊掉，深色模式做反色，让线条保持可辨。
Widget userAvatar(double size,
    {Color? ring,
    double ringWidth = 2,
    bool shadow = false,
    // 仅右上角悬浮头像用：让阴影与标题行的 tabRoundAction 圆钮一致，成对不突兀
    bool roundShadow = false,
    String? imagePath}) {
  final inner = size - ringWidth * 2;
  final customImage = customAvatarImage(imagePath, inner);
  final hasCustom = customImage != null;
  Widget img = customImage != null
      ? customImage
      : Image.asset(
          'assets/icons/ui_avatar.webp',
          width: inner,
          height: inner,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) =>
              Icon(Icons.person, size: inner * 0.6, color: pal.tint),
        );
  if (isDarkPalette && !hasCustom) {
    img = ColorFiltered(
      colorFilter: const ColorFilter.matrix(<double>[
        -1,
        0,
        0,
        0,
        255,
        0,
        -1,
        0,
        0,
        255,
        0,
        0,
        -1,
        0,
        255,
        0,
        0,
        0,
        1,
        0,
      ]),
      child: img,
    );
  }
  return Container(
    width: size,
    height: size,
    padding: EdgeInsets.all(ringWidth),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: pal.blueSoft,
      border: ring == null ? null : Border.all(color: ring, width: ringWidth),
      boxShadow: shadow
          ? [
              BoxShadow(
                  color: roundShadow
                      ? pal.shadow.withValues(alpha: isDarkPalette ? 0.5 : 0.35)
                      : Colors.black.withValues(alpha: 0.10),
                  blurRadius: 9,
                  offset: const Offset(0, 2))
            ]
          : null,
    ),
    clipBehavior: Clip.antiAlias,
    child: ClipOval(child: img),
  );
}

/// Tab 页顶部操作（右上 / 左上角那种）：无底色、品牌蓝
/// 固定 48 高，保证五个 Tab 不管有没有按钮，下面的标题都在同一高度
Widget tabAction(IconData icon, VoidCallback onTap,
    {String? label, double size = 21}) {
  return SizedBox(
    height: 48,
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: size, color: pal.tint),
            if (label != null) ...[
              const SizedBox(width: 4),
              // 无约束宽度下 Text 会撑到 1e5，这里显式限宽
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 96),
                child: Text(label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: pal.tint)),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// Tab 页标题行：与 tabAction 同高的占位，无按钮时用它保持标题位置一致
Widget tabActionGap() => const SizedBox(height: 48, width: 44);

/// 与右上角头像同一套视觉规格的圆形图标按钮：浅蓝底 + 白描边 + 轻阴影。
/// 用于让标题行的功能按钮和悬浮头像「成对」，避免一个纯色线图标、一个
/// 深色圆形头像挨在一起显得突兀。图标用主题色的小尺寸线稿，蓝色面积很小，
/// 整体柔和；尺寸/描边/阴影与 userAvatar(34, ring: surface, shadow: true) 对齐。
Widget tabRoundAction(IconData icon, VoidCallback onTap,
    {String? tooltip, double size = 19}) {
  final btn = SizedBox(
    width: 48,
    height: 48,
    child: Center(
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: pal.blueSoft,
          border: Border.all(color: pal.surface, width: 2),
          boxShadow: [
            BoxShadow(
              color: pal.shadow.withValues(alpha: isDarkPalette ? 0.5 : 0.35),
              blurRadius: 9,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Icon(icon, size: size, color: pal.tint),
      ),
    ),
  );
  return GestureDetector(
    onTap: onTap,
    behavior: HitTestBehavior.opaque,
    child: tooltip == null ? btn : Tooltip(message: tooltip, child: btn),
  );
}

/// 分类选择弹层（与「记一笔」一致：图标 + 名称磁贴，父分类可展开二级分类）。
/// 返回选中的分类 id；取消返回 null。
Future<String?> showCategoryPicker(
  BuildContext context,
  Store store, {
  String? selected,
  bool expenseOnly = true,
  String title = '选择分类',
}) {
  final cats = store.state.categories;
  final parents = cats
      .where((c) =>
          (c.parentId == null || c.parentId!.isEmpty) &&
          (!expenseOnly || c.type != 'income'))
      .toList();
  String? expanded;
  if (selected != null) {
    for (final c in cats) {
      if (c.id == selected && c.parentId != null && c.parentId!.isNotEmpty) {
        expanded = c.parentId;
        break;
      }
    }
  }

  Color colorOf(String hex) => parseHexColor(hex, fallback: kPickerAccentArgb);

  return showAppSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
            builder: (ctx, setSheet) {
              Widget tile(Category c, {required bool isSub, Category? parent}) {
                final kids = isSub
                    ? const <Category>[]
                    : cats.where((k) => k.parentId == c.id).toList();
                final on = c.id == selected ||
                    (!isSub && c.id == expanded) ||
                    (isSub && parent?.id == expanded && c.id == parent?.id);
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (isSub || kids.isEmpty) {
                      Navigator.pop(ctx, c.id);
                    } else {
                      setSheet(() => expanded = expanded == c.id ? null : c.id);
                    }
                  },
                  child: SizedBox(
                    width: 62,
                    child: Column(
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: on
                                ? pal.tint.withValues(alpha: 0.20)
                                : colorOf(c.color).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(13),
                            border: on
                                ? Border.all(color: pal.tint, width: 1.6)
                                : null,
                          ),
                          child: Center(child: icoGlyph(c.icon, size: 23)),
                        ),
                        const SizedBox(height: 4),
                        Text(c.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 10.5,
                                color: on ? pal.tint : pal.secondary,
                                fontWeight:
                                    on ? FontWeight.w700 : FontWeight.w500)),
                      ],
                    ),
                  ),
                );
              }

              final expandedParent = expanded == null
                  ? null
                  : parents.where((p) => p.id == expanded).firstOrNull;
              final kids = expandedParent == null
                  ? const <Category>[]
                  : cats.where((k) => k.parentId == expandedParent.id).toList();
              return SafeArea(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                      maxHeight: MediaQuery.of(ctx).size.height * 0.7),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        pickerHeader(
                            title: title, trailing: '${cats.length} 个分类'),
                        const SizedBox(height: 10),
                        if (parents.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 28),
                            child: Text(tr('暂无可选分类'),
                                style: TextStyle(
                                    fontSize: 13, color: pal.secondary)),
                          ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 12,
                          children: [
                            for (final c in parents) tile(c, isSub: false)
                          ],
                        ),
                        if (expandedParent != null && kids.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                                color: pal.bg,
                                borderRadius: BorderRadius.circular(14)),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${expandedParent.name} · 二级分类',
                                    style: TextStyle(
                                        fontSize: 12.5, color: pal.secondary)),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 10,
                                  children: [
                                    // 「全部」代表父分类本身
                                    tile(expandedParent, isSub: true),
                                    for (final k in kids) tile(k, isSub: true),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ));
}

/// 删除券包购买账单时的补充说明；非购买流水返回 null。
String? benefitPurchaseDeleteHint(Store store, Record r) {
  if (r.benefitRole != 'purchase') return null;
  final p = store.benefit(r.benefitPkgId);
  if (p == null) return null;
  return '这是券包「${p.name}」的购买账单。删除后账户余额同步退回，券包会保留并解除购买登记（成本与付款账户解锁），可稍后在券包编辑页重新登记。';
}
