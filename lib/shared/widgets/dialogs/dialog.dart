import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/forms/keypad.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

/// 10^n，用于按小数位数四舍五入（金额 2 位 / 基金净值 4 位）
double _pow10(int n) {
  var v = 1.0;
  for (var i = 0; i < n; i++) {
    v *= 10;
  }
  return v;
}

/// 统一数字输入弹层：一个可编辑的金额框 + 计算器键盘（支持 + - × ÷），
/// 不弹系统键盘。框内金额可直接改（光标插入 / 退格），按键会改写框里的值。
/// 返回最终数值；取消返回 null。
Future<double?> appAskNumber(
  BuildContext context, {
  required String title,
  double initial = 0,
  String prefix = '',

  /// 保留小数位数：金额默认 2 位；基金净值等场景传 4 位。
  int decimals = 2,

  /// 是否允许输入负数（仅信用卡欠款/溢缴款口径，负=溢缴款）。
  bool allowNegative = false,
}) async {
  final r = await showAppSheet<({double amount, int option})>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _NumberPadSheet(
      title: title,
      initial: initial,
      prefix: prefix,
      decimals: decimals,
      allowNegative: allowNegative,
    ),
  );
  return r?.amount;
}

/// 带选项的数字输入弹层：金额框下方多一个分段选择（如「记入转出账户 / 转入账户」）。
/// 返回金额与选中的选项下标；取消返回 null。
Future<({double amount, int option})?> appAskNumberWithOption(
  BuildContext context, {
  required String title,
  double initial = 0,
  String prefix = '',
  required List<String> options,
  int optionIndex = 0,
  int decimals = 2,
}) {
  return showAppSheet<({double amount, int option})>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _NumberPadSheet(
      title: title,
      initial: initial,
      prefix: prefix,
      options: options,
      optionIndex: optionIndex,
      decimals: decimals,
    ),
  );
}

class _NumberPadSheet extends StatefulWidget {
  const _NumberPadSheet({
    required this.title,
    required this.initial,
    required this.prefix,
    this.options,
    this.optionIndex = 0,
    this.decimals = 2,
    this.allowNegative = false,
  });

  final String title;
  final double initial;
  final String prefix;

  /// 金额下方的分段选项（为空则不显示）
  final List<String>? options;
  final int optionIndex;

  /// 保留小数位数（金额 2 位 / 基金净值 4 位）
  final int decimals;

  /// 是否允许输入负数。仅信用卡欠款/溢缴款口径开启（负=溢缴款），
  /// 其余金额弹层一律不允许负号，避免记错账。
  final bool allowNegative;

  @override
  State<_NumberPadSheet> createState() => _NumberPadSheetState();
}

class _NumberPadSheetState extends State<_NumberPadSheet> {
  late final TextEditingController _ctl;
  late int _option;

  static const _ops = ['+', '-', '×', '÷'];

  String _fmt(double v) {
    final s = v.toStringAsFixed(widget.decimals);
    return s.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  /// 算式实时预览：只有含运算符且能求值才显示，尾部悬空运算符按已输入部分计算。
  String? get _preview {
    final text = _ctl.text.trim();
    if (!text.contains(RegExp(r'[+\-×÷]'))) return null;
    final trimmed = text.replaceFirst(RegExp(r'[+\-×÷.]+$'), '');
    final v = Keypad.evaluate(trimmed.isEmpty ? text : trimmed);
    if (v == null) return null;
    final factor = _pow10(widget.decimals);
    return _fmt((v * factor).round() / factor);
  }

  @override
  void initState() {
    super.initState();
    // 未开启负数口径时保持旧行为：初始值取绝对值；
    // 信用卡（allowNegative）保留符号，溢缴款以负数回显（负=溢缴款）。
    final text =
        _fmt(widget.allowNegative ? widget.initial : widget.initial.abs());
    // 默认全选：第一次按键直接替换旧金额；点框内可把光标放到任意位置编辑。
    _ctl = TextEditingController(text: text)
      ..selection = TextSelection(baseOffset: 0, extentOffset: text.length);
    _option = widget.optionIndex;
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _commit(String text, int caret) {
    final c = caret < 0 ? 0 : (caret > text.length ? text.length : caret);
    _ctl.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: c),
    );
    // 算式输入时同步刷新上方的实时预览胶囊（普通数字输入也不会误改光标）。
    if (mounted) setState(() {});
  }

  /// 按键插入到光标处（而不是只追加到末尾），这样框里的金额可以随意修改。
  void _onKey(String key) {
    final text = _ctl.text;
    var sel = _ctl.selection;
    if (!sel.isValid) sel = TextSelection.collapsed(offset: text.length);
    final start =
        sel.start < 0 ? 0 : (sel.start > text.length ? text.length : sel.start);
    final end =
        sel.end < 0 ? 0 : (sel.end > text.length ? text.length : sel.end);

    if (key == '⌫') {
      if (start != end) {
        _commit(text.replaceRange(start, end, ''), start);
      } else if (start > 0) {
        _commit(text.replaceRange(start - 1, start, ''), start - 1);
      }
      return;
    }

    // 「=」：把整条算式算成结果并替换框里的内容（按当前小数位四舍五入）
    if (key == '=') {
      final cur = text.trim();
      if (cur.isEmpty) return;
      final trimmed = cur.replaceFirst(RegExp(r'[+\-×÷.]+$'), '');
      final v = Keypad.evaluate(trimmed.isEmpty ? cur : trimmed);
      if (v == null) {
        showAppToast(context, '算式有误，请检查');
        return;
      }
      final factor = _pow10(widget.decimals);
      final s = _fmt((v * factor).round() / factor);
      _commit(s, s.length);
      return;
    }

    // 运算符只接在末尾，避免拼出非法算式
    if (_ops.contains(key)) {
      if (text.isEmpty) {
        // 仅 allowNegative（信用卡口径）允许以负号开头输入负数
        if (widget.allowNegative && key == '-') _commit('-', 1);
        return;
      }
      final last = text[text.length - 1];
      if ('0123456789.'.contains(last)) {
        _commit('$text$key', text.length + 1);
      } else if (_ops.contains(last)) {
        // allowNegative 时末尾运算符后的「-」作为一元负号保留（如 200+-50），
        // 其余场景按旧逻辑替换成新运算符
        if (widget.allowNegative && key == '-') {
          _commit('$text-', text.length + 1);
        } else {
          _commit('${text.substring(0, text.length - 1)}$key', text.length);
        }
      }
      return;
    }

    // 数字 / 小数点：插到光标所在的那一段数字里
    final before = text.substring(0, start);
    final after = text.substring(end);
    final segStart = before.lastIndexOf(RegExp(r'[+\-×÷]')) + 1;
    final rel = after.indexOf(RegExp(r'[+\-×÷]'));
    final segEnd = rel < 0 ? text.length : end + rel;
    final segment = text.substring(segStart, segEnd);

    if (key == '.') {
      if (segment.contains('.')) return;
      _commit(text.replaceRange(start, end, '.'), start + 1);
      return;
    }
    if (text.length >= 14) return;
    // 段内只有一个 0 时直接替换掉，避免出现 05
    if (segment == '0' && start == segEnd) {
      _commit(text.replaceRange(segStart, segEnd, key), segStart + 1);
      return;
    }
    _commit(text.replaceRange(start, end, key), start + 1);
  }

  void _submit() {
    final v = Keypad.evaluate(_ctl.text.trim());
    if (v == null) {
      showAppToast(context, '算式有误，请检查');
      return;
    }
    final factor = _pow10(widget.decimals);
    Navigator.of(context)
        .pop((amount: (v * factor).round() / factor, option: _option));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: ShapeDecoration(
                color: pal.surface,
                shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(
                    color: pal.separator.withValues(alpha: 0.75),
                    width: 0.5,
                  ),
                ),
                shadows: [
                  BoxShadow(
                    color:
                        pal.shadow.withValues(alpha: isDarkPalette ? 0.8 : 0.6),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  )
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: pal.secondary)),
                      ),
                      // 输入算式时给出实时结果，和编辑器里的大金额预览保持一致。
                      if (_preview != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: pal.tint.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text('= $_preview',
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: pal.tint)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (widget.prefix.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Text(widget.prefix.trim(),
                              style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w600,
                                  color: pal.tint)),
                        ),
                      Expanded(
                        child: TextField(
                          controller: _ctl,
                          readOnly: true,
                          showCursor: true,
                          keyboardType: TextInputType.none,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.5,
                              color: pal.label,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ]),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            hintText: widget.title,
                            hintStyle: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w400,
                                color: pal.tertiary),
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 6),
                          ),
                        ),
                      ),
                      if (_ctl.text.isNotEmpty)
                        GestureDetector(
                          onTap: () {
                            _ctl.clear();
                            setState(() {});
                          },
                          behavior: HitTestBehavior.opaque,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: Icon(Icons.cancel_outlined,
                                size: 18, color: pal.tertiary),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          // 金额下方的分段选项：例如「记入转出账户 / 转入账户」
          if (widget.options != null && widget.options!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: icosSegmented(
                [
                  for (var i = 0; i < widget.options!.length; i++)
                    ('$i', widget.options![i])
                ],
                '$_option',
                (v) => setState(() => _option = int.parse(v)),
                expanded: true,
                height: 40,
                fontSize: 12.5,
                selectedColor: pal.tint,
              ),
            ),
          Keypad(
            expression: _ctl.text,
            onChanged: (_) {},
            onKey: _onKey,
            editing: true,
            onDone: _submit,
          ),
        ],
      ),
    );
  }
}

/// 统一弹窗（对齐 Web .dialog-wrap / .dialog）：
/// - 半透明遮罩淡入，卡片轻微缩放淡入（柔和不回弹），关闭反向淡出。
/// - 居中圆角 26 卡片、加粗居中标题、次要色正文、底部等宽实心按钮。
/// - 键盘弹出时整体上移，内容过长时正文区独立滚动，按钮始终可见。
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required Widget Function(BuildContext ctx) builder,
  bool barrierDismissible = true,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: '关闭弹窗',
    barrierColor: Colors.black.withValues(alpha: 0.36),
    transitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (ctx, anim, secAnim) => AnimatedPadding(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
      padding: EdgeInsets.only(
        top: 24,
        bottom: 24 + MediaQuery.viewInsetsOf(ctx).bottom,
      ),
      child: Center(
        child: Material(
          type: MaterialType.transparency,
          // 统一延迟聚焦：监听进入动画，动画结束再弹键盘，避免卡顿。
          child: DeferredInputFocus(animation: anim, child: builder(ctx)),
        ),
      ),
    ),
    // iOS 系统弹窗：从略大缩到正常 + 快速淡入。复用持有动画对象的转场组件，
    // 避免 transitionBuilder 每帧 new CurvedAnimation 造成弹出/关闭抖动。
    transitionBuilder: (ctx, anim, secAnim, child) =>
        AppDialogTransition(animation: anim, child: child),
  );
}

/// 按钮风格：ghost 灰底次要 / primary 主色实心 / danger 危险红底
enum AppButtonStyle { ghost, primary, danger }

/// 带节流保护的 TextButton：外观与普通 TextButton 完全一致，
/// 但 500ms 内的重复点击只会触发一次，避免弹窗「确定」连点造成重复写入。
class DebouncedTextButton extends StatefulWidget {
  const DebouncedTextButton({
    super.key,
    required this.onPressed,
    required this.style,
    required this.child,
  });

  final VoidCallback? onPressed;
  final ButtonStyle? style;
  final Widget child;

  @override
  State<DebouncedTextButton> createState() => _DebouncedTextButtonState();
}

class _DebouncedTextButtonState extends State<DebouncedTextButton> {
  late final DebouncedAction _action =
      DebouncedAction(() => widget.onPressed?.call());

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: widget.onPressed == null ? null : _action.call,
        style: widget.style,
        child: widget.child,
      );
}

/// 统一实心圆角按钮（内部仍是 TextButton，保持 widgetWithText(TextButton,..) 可查找）
Widget appButton(
  String label,
  VoidCallback onTap, {
  AppButtonStyle style = AppButtonStyle.primary,
}) {
  final (bg, fg) = switch (style) {
    AppButtonStyle.ghost => (pal.surfaceAlt, pal.label),
    AppButtonStyle.primary => (pal.tint, Colors.white),
    AppButtonStyle.danger => (pal.redSoft, pal.red),
  };
  // 弹窗按钮不默认防抖：验证码输错等场景需要立即重试；
  // 需要防重复的保存入口请显式使用 DebouncedTextButton 或 primaryButton。
  return TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      backgroundColor: bg,
      foregroundColor: fg,
      disabledBackgroundColor: pal.surfaceAlt,
      overlayColor: style == AppButtonStyle.primary
          ? Colors.white.withValues(alpha: 0.16)
          : pal.label.withValues(alpha: 0.06),
      minimumSize: const Size(0, 46),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      textStyle:
          TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: fg),
    ),
    child: Text(tr(label),
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: fg)),
  );
}

/// 从 TextButton 取出文字，便于在 AppDialog 里重建为统一实心按钮
String? _labelOf(Widget? w) {
  if (w == null) return null;
  if (w is Text) return w.data;
  if (w is TextButton && w.child is Text) return (w.child as Text).data;
  return null;
}

/// 继承原按钮的危险色语义：若原「确定」按钮文字是 pal.red，则仍渲染为危险红底。
AppButtonStyle _styleFor(Widget w, int index, bool danger) {
  if (index == 0) return AppButtonStyle.ghost;
  if (danger) return AppButtonStyle.danger;
  if (w is TextButton && w.child is Text) {
    if ((w.child as Text).style?.color == pal.red) return AppButtonStyle.danger;
  }
  return AppButtonStyle.primary;
}

/// 统一弹窗卡片。参数与 AlertDialog 对齐（title/content/actions/backgroundColor/shape），
/// 调用方只需把 showDialog→showAppDialog、AlertDialog→AppDialog 即可完成替换。
/// [danger] 决定「确定」按钮是否用危险红底；[input] 让正文按输入框宽度铺开。
class AppDialog extends StatelessWidget {
  final Widget? title;
  final Widget? content;
  final List<Widget>? actions;
  // 兼容原 AlertDialog 调用点，样式由本组件统一控制，这两个参数忽略
  final Color? backgroundColor;
  final ShapeBorder? shape;
  final bool danger;
  final bool input;

  /// 可选图标徽标：在标题上方渲染品牌渐变圆角块，让弹窗有视觉焦点。
  /// 不传则退化为纯标题（保持旧观感，兼容未改造的调用点）。
  final IconData? icon;

  /// 图标徽标色调；默认按 danger 取主色 / 危险红。
  final Color? iconTone;

  const AppDialog({
    super.key,
    this.title,
    this.content,
    this.actions,
    this.backgroundColor,
    this.shape,
    this.danger = false,
    this.input = false,
    this.icon,
    this.iconTone,
  });

  @override
  Widget build(BuildContext context) {
    final acts = actions ?? const <Widget>[];
    // 第一个按钮视为「取消」用灰底，其余为「确定」用主色/危险色；
    // 用 Expanded 让它们等宽并排（对齐 Web .dialog .actions）。
    final styled = <Widget>[
      for (var i = 0; i < acts.length; i++) ...[
        if (i > 0) const SizedBox(width: 10),
        Expanded(
          child: SizedBox(
            height: 47,
            child: appButton(
              _labelOf(acts[i]) ?? (i == 0 ? '取消' : '确定'),
              (acts[i] as TextButton).onPressed ?? (() {}),
              style: _styleFor(acts[i], i, danger),
            ),
          ),
        ),
      ],
    ];

    final maxHeight = MediaQuery.sizeOf(context).height * 0.86;
    final bottomPad = styled.isEmpty ? 24.0 : 2.0;

    Widget titleBlock() {
      final label = _labelOf(title) ?? '';
      if (icon == null) {
        // 无图标：保持原居中标题，兼容所有未改造的调用点与测试。
        return Text(
          tr(label),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 17,
            height: 1.3,
            fontWeight: FontWeight.w600,
            color: pal.label,
          ),
        );
      }
      // 有图标：徽标 + 标题左对齐，视觉焦点更强。
      final tone = iconTone ?? (danger ? pal.red : pal.tint);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [tone, tone.withValues(alpha: 0.72)],
              ),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, size: 22, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              tr(label),
              textAlign: TextAlign.left,
              maxLines: 2,
              style: TextStyle(
                fontSize: 17,
                height: 1.3,
                fontWeight: FontWeight.w700,
                color: pal.label,
              ),
            ),
          ),
        ],
      );
    }

    // 纯文本正文用统一次要色居中；表单类（含 TextField/Dropdown/Column）原样渲染。
    Widget contentBlock() {
      final c = content!;
      if (input || c is! Text) return c;
      return DefaultTextStyle(
        style: TextStyle(
          fontSize: 13.5,
          height: 1.65,
          color: pal.secondary,
        ),
        textAlign: TextAlign.center,
        child: c,
      );
    }

    final scrollable = content is SingleChildScrollView;
    // 表单类内容自己带滚动（如新增分期），外层不再嵌套滚动，只给它限高
    final body = scrollable
        ? Padding(
            padding: EdgeInsets.fromLTRB(24, 26, 24, bottomPad),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (title != null) titleBlock(),
                if (content != null) ...[
                  const SizedBox(height: 14),
                  Flexible(child: contentBlock()),
                ],
              ],
            ),
          )
        : SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(24, 26, 24, bottomPad),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (title != null) titleBlock(),
                if (content != null) ...[
                  const SizedBox(height: 14),
                  contentBlock(),
                ],
              ],
            ),
          );

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: 336, maxHeight: maxHeight),
      // iOS 26 玻璃弹窗：半透明材质 + 连续圆角 + 发丝描边
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: (isDarkPalette ? const Color(0xFF1C1C1E) : Colors.white)
              .withValues(alpha: isDarkPalette ? 0.92 : 0.96),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(
              color: pal.separator.withValues(alpha: 0.6), width: 0.5),
          boxShadow: [
            BoxShadow(
              color:
                  Colors.black.withValues(alpha: isDarkPalette ? 0.45 : 0.14),
              blurRadius: 30,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(child: body),
              if (styled.isNotEmpty) ...[
                Divider(height: 0.5, thickness: 0.5, color: pal.separator),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                  child: Row(children: styled),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// iOS 滚轮日期选择：底部弹层 + 连续日期滚轮，替代 Material 日历弹窗。
///
/// 使用按天连续排列的单滚轮：跨月、跨年直接滑动即可，
/// 不需要先分别修改年、月、日三列。
Future<DateTime?> showAppDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  DateTime? firstDate,
  DateTime? lastDate,
}) async {
  final first = DateUtils.dateOnly(firstDate ?? DateTime(2000, 1, 1));
  final last = DateUtils.dateOnly(lastDate ?? DateTime(2100, 12, 31));
  var initial = DateUtils.dateOnly(initialDate);
  if (initial.isBefore(first)) initial = first;
  if (initial.isAfter(last)) initial = last;

  var picked = initial;
  final ok = await showAppSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _WheelSheet(
      title: '选择日期',
      child: _ContinuousDateWheel(
        initialDate: initial,
        firstDate: first,
        lastDate: last,
        onChanged: (d) => picked = d,
      ),
    ),
  );
  return ok == true ? picked : null;
}

/// 连续日期滚轮：每一项是一天，按日期顺序排列，天然支持跨月跨年连续滚动。
class _ContinuousDateWheel extends StatefulWidget {
  const _ContinuousDateWheel({
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
    required this.onChanged,
  });

  final DateTime initialDate;
  final DateTime firstDate;
  final DateTime lastDate;
  final ValueChanged<DateTime> onChanged;

  @override
  State<_ContinuousDateWheel> createState() => _ContinuousDateWheelState();
}

class _ContinuousDateWheelState extends State<_ContinuousDateWheel> {
  static const _weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  static const _itemExtent = 40.0;

  late final int _initialIndex =
      DateUtils.dateOnly(widget.initialDate).difference(widget.firstDate).inDays;
  late final int _count =
      DateUtils.dateOnly(widget.lastDate).difference(widget.firstDate).inDays + 1;
  late final FixedExtentScrollController _controller =
      FixedExtentScrollController(initialItem: _initialIndex);
  late int _selectedIndex = _initialIndex;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _label(DateTime d) {
    final today = DateUtils.dateOnly(DateTime.now());
    final diff = DateUtils.dateOnly(d).difference(today).inDays;
    final dayName = _weekdays[d.weekday - 1];
    final prefix = switch (diff) {
      0 => '今天 · ',
      1 => '明天 · ',
      -1 => '昨天 · ',
      _ => '',
    };
    return '$prefix${d.year}年${d.month}月${d.day}日 $dayName';
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        // 选中行的上下分隔线，保持与原 iOS 滚轮一致的视觉。
        IgnorePointer(
          child: Center(
            child: Container(
              height: _itemExtent,
              margin: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: pal.tint.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ),
        ListWheelScrollView.useDelegate(
          controller: _controller,
          itemExtent: _itemExtent,
          physics: const FixedExtentScrollPhysics(),
          diameterRatio: 1.35,
          perspective: 0.004,
          onSelectedItemChanged: (i) {
            setState(() => _selectedIndex = i);
            widget.onChanged(widget.firstDate.add(Duration(days: i)));
          },
          childDelegate: ListWheelChildBuilderDelegate(
            childCount: _count,
            builder: (context, i) {
              final d = widget.firstDate.add(Duration(days: i));
              final selected = i == _selectedIndex;
              return Center(
                child: Text(
                  _label(d),
                  style: TextStyle(
                    fontSize: selected ? 19 : 16,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? pal.label : pal.secondary,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// iOS 滚轮时间选择。
Future<TimeOfDay?> showAppTimePicker({
  required BuildContext context,
  required TimeOfDay initialTime,
}) async {
  final base = DateTime(2000, 1, 1, initialTime.hour, initialTime.minute);
  var picked = base;
  final ok = await showAppSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _WheelSheet(
      title: '选择时间',
      child: CupertinoDatePicker(
        mode: CupertinoDatePickerMode.time,
        initialDateTime: base,
        use24hFormat: true,
        onDateTimeChanged: (d) => picked = d,
      ),
    ),
  );
  if (ok != true) return null;
  return TimeOfDay(hour: picked.hour, minute: picked.minute);
}

/// 滚轮弹层外壳：取消 / 标题 / 完成 + 滚轮区
class _WheelSheet extends StatelessWidget {
  const _WheelSheet({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 292 + MediaQuery.paddingOf(context).bottom,
      child: Column(
        children: [
          SizedBox(
            height: 48,
            child: Row(
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(tr('取消')),
                ),
                Expanded(
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: pal.label),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: Text(tr('完成')),
                ),
              ],
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

InputDecoration appInputDecoration(
        {String? hintText, String? labelText, String? prefixText}) =>
    InputDecoration(
      hintText: hintText,
      labelText: labelText,
      prefixText: prefixText,
      filled: true,
      fillColor: pal.surfaceAlt,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
    );

/// 统一确认弹窗（替代原生 AlertDialog 的 askConfirm）
Future<bool?> appConfirm(
  BuildContext context,
  String title,
  String message, {
  String okText = '确定',
  String cancelText = '取消',
  bool danger = true,
  bool hideCancel = false,
}) {
  return showAppDialog<bool>(
    context: context,
    builder: (ctx) => AppDialog(
      title: Text(tr(title)),
      content: Text(tr(message)),
      danger: danger,
      actions: [
        if (!hideCancel)
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr(cancelText))),
        TextButton(
            onPressed: () => Navigator.pop(ctx, true), child: Text(tr(okText))),
      ],
    ),
  );
}

/// 统一文本输入弹窗（替代原生 AlertDialog 的 askText）
Future<String?> appAskText(
  BuildContext context,
  String title,
  String current, {
  String? hint,
  int maxLength = 20,
}) async {
  final ctl = TextEditingController(text: current);
  return showAppDialog<String>(
    context: context,
    builder: (ctx) => AppDialog(
      title: Text(title),
      icon: Icons.edit_outlined,
      input: true,
      content: TextField(
        controller: ctl,
        maxLength: maxLength,
        decoration: appInputDecoration(hintText: hint),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('取消'))),
        TextButton(
            onPressed: () => Navigator.pop(ctx, ctl.text),
            child: Text(tr('保存'))),
      ],
    ),
  );
}

/// 生成 4 位随机验证码（1000-9999，保证一定是 4 位、不含前导 0）。
String randomVerifyCode() => (1000 + math.Random().nextInt(9000)).toString();

/// 危险操作二次确认：弹出一个随机 4 位验证码让用户照着输入，
/// 输入一致才返回 true，用于「账户和账单一起删除」这类不可恢复操作防误触。
///
/// [code] 可注入以便测试；正常调用留空则内部随机生成并展示给用户。
Future<bool> appVerifyCode(
  BuildContext context, {
  required String message,
  String? code,
}) async {
  final target = code ?? randomVerifyCode();
  final result = await showAppDialog<bool>(
    context: context,
    builder: (ctx) => _VerifyCodeDialog(
      message: message,
      target: target,
      onCancel: () => Navigator.pop(ctx, false),
      onConfirm: () => Navigator.pop(ctx, true),
    ),
  );
  return result ?? false;
}

/// 验证码弹窗内容：controller 由 State 管理，随 widget 真正移除才 dispose，
/// 避免弹窗关闭动画期间 TextField 引用已释放 controller 导致的焦点断言错误。
class _VerifyCodeDialog extends StatefulWidget {
  final String message;
  final String target;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  const _VerifyCodeDialog({
    required this.message,
    required this.target,
    required this.onCancel,
    required this.onConfirm,
  });

  @override
  State<_VerifyCodeDialog> createState() => _VerifyCodeDialogState();
}

class _VerifyCodeDialogState extends State<_VerifyCodeDialog> {
  final _ctl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_ctl.text.trim() == widget.target) {
      widget.onConfirm();
    } else {
      setState(() => _error = '验证码不正确，请重新输入');
    }
  }

  @override
  Widget build(BuildContext context) => AppDialog(
        title: Text(tr('确认删除')),
        icon: Icons.verified_user_outlined,
        danger: true,
        input: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.message,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 13.5, height: 1.6, color: pal.secondary)),
            const SizedBox(height: 16),
            Text(tr('请输入下方 4 位验证码'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: pal.secondary)),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                color: pal.surfaceAlt,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                widget.target,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 8,
                  color: pal.red,
                ),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _ctl,
              keyboardType: TextInputType.number,
              maxLength: 4,
              decoration: appInputDecoration(hintText: '输入 4 位验证码')
                  .copyWith(counterText: ''),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(_error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: pal.red)),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: widget.onCancel, child: Text(tr('取消'))),
          TextButton(onPressed: _confirm, child: Text(tr('确认删除'))),
        ],
      );
}
