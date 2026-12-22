/// 财务中心共用 UI 小部件与格式化工具（全部复用既有设计 Token：pal / tr / card）。
import 'package:flutter/material.dart';

import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 尊重「隐藏金额」开关的本位币金额文案。
String finAmt(Store store, double v, {int decimals = 2, bool signed = false}) {
  if (store.state.hideAmounts) return '****';
  final sym = symbolOf(store.baseCurrency());
  final abs = fmtMoney(v.abs(), decimals: decimals);
  if (signed) return v >= 0 ? '+$sym$abs' : '-$sym$abs';
  return v < 0 ? '-$sym$abs' : '$sym$abs';
}

/// 原币金额文案（不经过本位币折算）。
String finCentsText(int cents, {int decimals = 2}) =>
    (cents / 100.0).toStringAsFixed(decimals);

/// 百分比变化文案，如 +12.3% / -4.0%。
String finPct(double ratio, {int decimals = 1, bool signed = true}) {
  final p = ratio * 100;
  final s = '${p.toStringAsFixed(decimals)}%';
  return signed && p > 0 ? '+$s' : s;
}

/// 涨跌配色：收入/上涨用红（国内习惯），下跌/减少用绿。
Color finDeltaColor(double v) => v >= 0 ? pal.red : pal.green;

/// 圆角卡片：可选标题行 + 内容。
Widget finCard({
  String? title,
  String? subtitle,
  Widget? trailing,
  required Widget child,
  EdgeInsets padding = const EdgeInsets.fromLTRB(14, 12, 14, 14),
}) {
  return Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 12),
    padding: padding,
    decoration: BoxDecoration(
      color: pal.surface,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr(title),
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: pal.label)),
                      if (subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(tr(subtitle),
                              style: TextStyle(
                                  fontSize: 11, color: pal.secondary)),
                        ),
                    ],
                  ),
                ),
                if (trailing != null) trailing,
              ],
            ),
          ),
        child,
      ],
    ),
  );
}

/// 小圆角标签（确定性 / 状态 / 级别）。
Widget finBadge(String text, {Color? color}) {
  final c = color ?? pal.tint;
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
    decoration: BoxDecoration(
      color: c.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      tr(text),
      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: c),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );
}

/// 细进度条。
Widget finBar(double pct, {Color? color, double height = 6}) {
  final v = pct.isNaN ? 0.0 : pct.clamp(0.0, 1.0);
  return ClipRRect(
    borderRadius: BorderRadius.circular(999),
    child: LinearProgressIndicator(
      value: v,
      minHeight: height,
      backgroundColor: pal.surfaceAlt,
      valueColor: AlwaysStoppedAnimation<Color>(color ?? pal.tint),
    ),
  );
}

/// 三列数字指标（等宽）。
Widget finMetrics(List<(String, String, Color?)> items) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var i = 0; i < items.length; i++)
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr(items[i].$1),
                  style: TextStyle(fontSize: 11, color: pal.secondary)),
              const SizedBox(height: 3),
              Text(
                items[i].$2,
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: items[i].$3 ?? pal.label),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
    ],
  );
}

/// 表单分组标签。
Widget finFormLabel(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(2, 12, 2, 6),
      child: Text(tr(text),
          style: TextStyle(
              fontSize: 12, fontWeight: FontWeight.w600, color: pal.secondary)),
    );

/// 轻量文本输入框（普通键盘）。
Widget finTextField(
  TextEditingController ctl, {
  String? hint,
  int maxLines = 1,
  TextInputType? keyboardType,
  ValueChanged<String>? onChanged,
  int? maxLength,
}) {
  return TextField(
    controller: ctl,
    maxLines: maxLines,
    minLines: 1,
    maxLength: maxLength,
    keyboardType: keyboardType,
    onChanged: onChanged,
    decoration: appInputDecoration(hintText: hint),
  );
}

/// 统一底部表单弹层：标题 + 可滚动内容 + 底部安全区避让键盘。
Future<T?> showFinSheet<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
}) {
  return showAppSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) {
      final bottom = MediaQuery.of(ctx).viewInsets.bottom;
      final maxH = MediaQuery.of(ctx).size.height * 0.86;
      return Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(tr(title),
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: pal.label)),
                    ),
                    closeButton(() => Navigator.pop(ctx)),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  child: builder(ctx),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// 弹层底部按钮行：取消 + 主操作。
Widget finSheetActions(
  BuildContext ctx, {
  String okText = '保存',
  required VoidCallback? onOk,
}) {
  return Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Row(
      children: [
        Expanded(
          child: secondaryButton('取消', () => Navigator.pop(ctx)),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: onOk == null
              ? Opacity(opacity: 0.45, child: primaryButton(okText, () {}))
              : primaryButton(okText, onOk),
        ),
      ],
    ),
  );
}

/// 浅色提示块。
Widget finNote(String text, {Color? color, IconData icon = Icons.info_outline}) {
  final c = color ?? pal.tint;
  return Container(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    decoration: BoxDecoration(
      color: c.withValues(alpha: 0.07),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: c),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text,
              style: TextStyle(fontSize: 11.5, color: pal.secondary, height: 1.55)),
        ),
      ],
    ),
  );
}

/// 日期加减（'yyyy-MM-dd'）。
String finShiftDay(String key, int delta) {
  final d = DateTime.tryParse(key) ?? DateTime.now();
  final n = DateTime(d.year, d.month, d.day + delta);
  return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}

/// 月份加减（'yyyy-MM'）。
String finShiftMonth(String ym, int delta) {
  final p = ym.split('-');
  final y = int.tryParse(p[0]) ?? DateTime.now().year;
  final m = int.tryParse(p.length > 1 ? p[1] : '1') ?? 1;
  final d = DateTime(y, m + delta, 1);
  return '${d.year}-${d.month.toString().padLeft(2, '0')}';
}

/// 页面内顶部返回按钮（IcosPage 自带返回；用于子视图切换时自绘标题行）。
Widget finBackRow(BuildContext ctx, String title, {Widget? trailing}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      children: [
        navArrow(Icons.arrow_back_ios_new, () => Navigator.pop(ctx), size: 18),
        const SizedBox(width: 4),
        Expanded(
          child: Text(tr(title),
              style: TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w700, color: pal.label)),
        ),
        if (trailing != null) trailing,
      ],
    ),
  );
}