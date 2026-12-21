import 'package:flutter/material.dart';

import 'package:youshu_app/shared/theme/app_colors.dart';

/// 计算器键盘：支持 + - × ÷ 与小数，按「先乘除后加减」求值。
/// 不弹系统键盘是刻意的——金额输入区在 iOS / Android 上的避让行为不一致。
/// 布局与配色对齐 Web 版 editor 的 .keypad。

/// 轻量按压反馈：数字键与动作键共用，按下时短暂缩放 + 降透明度，
/// 比系统 ripple 更贴近 iCost 的克制风格。
class _CalcKey extends StatefulWidget {
  const _CalcKey({
    required this.child,
    required this.onTap,
    this.scale = 0.95,
  });

  final Widget child;
  final VoidCallback onTap;
  final double scale;

  @override
  State<_CalcKey> createState() => _CalcKeyState();
}

class _CalcKeyState extends State<_CalcKey> {
  bool _down = false;

  void _set(bool value) {
    if (_down == value || !mounted) return;
    setState(() => _down = value);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: const Duration(milliseconds: 80),
        curve: Curves.easeOut,
        child: AnimatedOpacity(
          opacity: _down ? 0.86 : 1,
          duration: const Duration(milliseconds: 80),
          child: widget.child,
        ),
      ),
    );
  }
}

class Keypad extends StatelessWidget {
  final String expression;
  final ValueChanged<String> onChanged;
  final VoidCallback onDone;

  /// 新建时显示「保存再记 + 完成」双按钮；编辑时只显示「保存」通栏按钮
  final bool editing;

  /// 保存后再记一笔（清空当前输入继续记）
  final VoidCallback? onDoneAndAgain;

  /// 提供后由外部接管按键（如按光标位置插入），不再走默认的末尾追加逻辑
  final ValueChanged<String>? onKey;

  Keypad({
    super.key,
    required this.expression,
    required this.onChanged,
    required this.onDone,
    this.editing = false,
    this.onDoneAndAgain,
    this.onKey,
  });

  static const _ops = ['+', '-', '×', '÷'];

  void _tap(String key) {
    final handler = onKey;
    if (handler != null) {
      handler(key);
      return;
    }
    if (key == '⌫') {
      if (expression.isNotEmpty) {
        onChanged(expression.substring(0, expression.length - 1));
      }
      return;
    }
    if (_ops.contains(key)) {
      if (expression.isEmpty) return;
      final last = expression[expression.length - 1];
      if (_ops.contains(last)) {
        onChanged(expression.substring(0, expression.length - 1) + key);
      } else if (last == '.') {
        onChanged('${expression.substring(0, expression.length - 1)}$key');
      } else {
        onChanged('$expression$key');
      }
      return;
    }
    if (key == '=') {
      // 按「=」把整条算式算成结果，替换掉输入框里的表达式
      if (expression.isEmpty) return;
      final trimmed = expression.replaceFirst(RegExp(r'[+\-×÷.]+$'), '');
      final v = evaluate(trimmed.isEmpty ? expression : trimmed);
      if (v != null) onChanged(formatResult(v));
      return;
    }
    if (key == '.') {
      final segment = expression.split(RegExp('[+\\-×÷]')).last;
      if (segment.contains('.')) return;
      onChanged(segment.isEmpty ? '${expression}0.' : '$expression.');
      return;
    }
    // 数字：避免连续前导 0
    final segment = expression.split(RegExp('[+\\-×÷]')).last;
    if (segment == '0') {
      onChanged('${expression.substring(0, expression.length - 1)}$key');
      return;
    }
    if (expression.length >= 12) return;
    onChanged('$expression$key');
  }

  /// 求值；不合法时返回 null。按先乘除后加减，用双栈实现。
  static double? evaluate(String expr) {
    if (expr.isEmpty) return 0;
    final nums = <double>[];
    final ops = <String>[];
    var buf = '';

    /// 待入栈数字的符号：-1 表示一元负号修饰（负=溢缴款口径）。
    var sign = 1.0;
    bool pushNum() {
      final v = double.tryParse(buf);
      if (v == null) return false;
      nums.add(sign * v);
      buf = '';
      sign = 1.0;
      return true;
    }

    int prec(String op) => (op == '×' || op == '÷') ? 2 : 1;
    bool apply() {
      if (nums.length < 2 || ops.isEmpty) return false;
      final b = nums.removeLast();
      final a = nums.removeLast();
      final op = ops.removeLast();
      if (op == '÷' && b == 0) return false;
      nums.add(op == '+'
          ? a + b
          : op == '-'
              ? a - b
              : op == '×'
                  ? a * b
                  : a / b);
      return true;
    }

    for (var i = 0; i < expr.length; i++) {
      final ch = expr[i];
      if ('0123456789.'.contains(ch)) {
        buf += ch;
      } else if ('+-×÷'.contains(ch)) {
        // 一元负号：出现在串首，或紧跟另一个运算符（如 -500、500*-2、200+-50）。
        // 此时不产生运算，只把随后数字的符号取反，支持连续负号 --5。
        if (ch == '-' && buf.isEmpty && (nums.isEmpty || ops.isNotEmpty)) {
          sign = -sign;
          continue;
        }
        if (buf.isEmpty) return null;
        if (!pushNum()) return null;
        while (ops.isNotEmpty && prec(ops.last) >= prec(ch)) {
          if (!apply()) return null;
        }
        ops.add(ch);
      } else {
        return null;
      }
    }
    if (buf.isEmpty || !pushNum()) return null;
    while (ops.isNotEmpty) {
      if (!apply()) return null;
    }
    return nums.length == 1 ? nums.first : null;
  }

  /// 「=」求值后的展示：金额按 2 位小数四舍五入，并去掉多余的 0
  /// （150 → "150"，112.04 → "112.04"，3.333… → "3.33"）
  static String formatResult(double v) {
    final r = (v * 100).round() / 100;
    var s = r.toStringAsFixed(2);
    if (s.contains('.')) {
      s = s.replaceFirst(RegExp(r'0+$'), '');
      if (s.endsWith('.')) s = s.substring(0, s.length - 1);
    }
    return s;
  }

  /// 数字键白底细描边、运算符橙字淡底（最近按下的运算符加深）、退格灰底、
  /// 等号实心主色；按键形状与全局实心按钮一致，统一用连续圆角矩形。
  Widget _key(String label, {bool solid = false}) {
    final isOp = _ops.contains(label);
    final isBack = label == '⌫';
    // 最后按下的运算符高亮，让长算式里「当前运算」一眼可见。
    final active = isOp && expression.isNotEmpty && expression.endsWith(label);

    final Color? bg;
    final Color fg;
    final Gradient? gradient = solid ? accentGradient : null;
    final BorderSide side;
    final List<BoxShadow> shadows;

    if (solid) {
      bg = null;
      fg = Colors.white;
      side = BorderSide.none;
      shadows = [
        BoxShadow(
          color: pal.tint.withValues(alpha: 0.26),
          blurRadius: 10,
          offset: const Offset(0, 4),
        )
      ];
    } else if (isOp) {
      bg = pal.orange.withValues(alpha: active ? 0.22 : 0.10);
      fg = pal.orange;
      side = BorderSide(
        color: pal.orange.withValues(alpha: active ? 0.5 : 0.16),
        width: 0.6,
      );
      shadows = const [];
    } else if (isBack) {
      bg = pal.surfaceAlt;
      fg = pal.secondary;
      side =
          BorderSide(color: pal.separator.withValues(alpha: 0.55), width: 0.5);
      shadows = const [];
    } else {
      bg = pal.surface;
      fg = pal.label;
      side = BorderSide(
        color: pal.separator.withValues(alpha: isDarkPalette ? 0.5 : 0.9),
        width: 0.5,
      );
      shadows = [
        BoxShadow(
          color: pal.shadow.withValues(alpha: isDarkPalette ? 0.7 : 1),
          blurRadius: 4,
          offset: const Offset(0, 1),
        )
      ];
    }

    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
        child: _CalcKey(
          onTap: () => _tap(label),
          child: Container(
            height: 52,
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: bg,
              gradient: gradient,
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(16),
                side: side,
              ),
              shadows: shadows,
            ),
            child: label == '⌫'
                ? Icon(Icons.backspace_outlined, size: 22, color: fg)
                : Text(
                    label,
                    style: TextStyle(
                      fontSize: solid ? 18 : 22,
                      fontWeight: solid
                          ? FontWeight.w700
                          : (isOp ? FontWeight.w600 : FontWeight.w500),
                      color: fg,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 与 Web 一致：数字 1-9 在前，退格/运算符为功能键
    final keys = <List<String>>[
      ['1', '2', '3', '⌫'],
      ['4', '5', '6', '+'],
      ['7', '8', '9', '-'],
      ['.', '0', '×', '÷'],
    ];
    return Container(
      decoration: BoxDecoration(
        color: pal.bg.withValues(alpha: isDarkPalette ? 0.96 : 0.98),
        border: Border(top: BorderSide(color: pal.separator, width: 0.5)),
        // 键盘上沿加一层极淡投影，和上方金额卡拉开层次。
        boxShadow: [
          BoxShadow(
            color: pal.shadow.withValues(alpha: isDarkPalette ? 0.9 : 0.5),
            blurRadius: 12,
            offset: const Offset(0, -2),
          )
        ],
      ),
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final row in keys) Row(children: [for (final k in row) _key(k)]),
          Row(children: [_key('=', solid: true)]),
          const SizedBox(height: 6),
          Row(
            children: [
              if (!editing && onDoneAndAgain != null)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: _action(
                      label: '保存再记',
                      bg: pal.surfaceAlt,
                      fg: pal.label,
                      onTap: onDoneAndAgain!,
                    ),
                  ),
                ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: _action(
                    label: editing ? '保存' : '完成',
                    bg: pal.tint,
                    fg: Colors.white,
                    onTap: onDone,
                    solid: true,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _action({
    required String label,
    required Color bg,
    required Color fg,
    required VoidCallback onTap,
    bool solid = false,
  }) =>
      _CalcKey(
        scale: 0.98,
        onTap: onTap,
        child: Container(
          height: 52,
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: solid ? null : bg,
            gradient: solid ? accentGradient : null,
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(16),
              side: solid
                  ? BorderSide.none
                  : BorderSide(
                      color: pal.separator.withValues(alpha: 0.5), width: 0.5),
            ),
            shadows: solid
                ? [
                    BoxShadow(
                      color: pal.tint.withValues(alpha: 0.26),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    )
                  ]
                : const [],
          ),
          child: Text(
            label,
            style:
                TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: fg),
          ),
        ),
      );
}
