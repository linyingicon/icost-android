import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:youshu_app/shared/theme/app_colors.dart';

class DonutSection {
  final String label;
  final double value;
  final Color color;
  DonutSection(this.label, this.value, this.color);
}

/// 环形占比图：自绘，不引第三方图表库，保证两端线宽与圆角一致
class DonutChart extends StatelessWidget {
  final List<DonutSection> sections;
  final double size;
  final double thickness;
  final String centerTop;
  final String centerBottom;

  DonutChart({
    super.key,
    required this.sections,
    this.size = 132,
    this.thickness = 14,
    this.centerTop = '',
    this.centerBottom = '',
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: CustomPaint(painter: _DonutPainter(sections, thickness)),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(centerTop,
                  style: TextStyle(fontSize: 11, color: pal.secondary)),
              SizedBox(height: 2),
              Text(centerBottom,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            ],
          ),
        ],
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  final List<DonutSection> sections;
  final double thickness;
  _DonutPainter(this.sections, this.thickness);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(
        center: size.center(Offset.zero), radius: (size.width - thickness) / 2);
    final total = sections.fold<double>(0.0, (a, s) => a + s.value);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = thickness;
    if (total <= 0) {
      paint.color = pal.separator;
      canvas.drawCircle(rect.center, rect.width / 2, paint);
      return;
    }
    var start = -math.pi / 2;
    final gap = 0.035;
    for (final s in sections) {
      final sweep = s.value / total * (2 * math.pi);
      paint.color = s.color;
      canvas.drawArc(
          rect, start + gap / 2, math.max(0, sweep - gap), false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) => old.sections != sections;
}

/// 净资产折线：固定 6 个月，点与标签直接用数据值
class TrendChart extends StatelessWidget {
  final List<double> values;
  final List<String> labels;
  final bool area;
  final double height;
  final Color? color;

  TrendChart(
      {super.key,
      required this.values,
      required this.labels,
      this.area = false,
      this.height = 150,
      this.color});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: CustomPaint(
        painter: _TrendPainter(values, area: area, color: color),
        child: Padding(
          padding: EdgeInsets.only(top: height - 32),
          child: Row(
            children: [
              // 标签等分宽度，超长省略，避免窄屏/标签多时溢出
              for (var i = 0; i < labels.length; i++)
                Expanded(
                  child: Text(labels[i],
                      textAlign: i == 0
                          ? TextAlign.start
                          : (i == labels.length - 1
                              ? TextAlign.end
                              : TextAlign.center),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10, color: pal.secondary)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  final List<double> values;
  final bool area;
  final Color? color;
  _TrendPainter(this.values, {this.area = false, this.color});

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final chartH = size.height - 32;
    final maxV = values.reduce(math.max);
    final minV = values.reduce(math.min);
    final flat = (maxV - minV) == 0;
    final span = flat ? 1.0 : (maxV - minV);
    final dx = size.width / (values.length - 1);

    final grid = Paint()
      ..color = pal.separator
      ..strokeWidth = 0.5;
    for (var i = 0; i < 3; i++) {
      final y = 12 + chartH * i / 2;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    Offset point(int i) {
      final v = values[i];
      final y = flat
          ? 12 + chartH / 2
          : 12 + chartH - (v - minV) / span * (chartH - 8) - 4;
      return Offset(dx * i, y);
    }

    final path = Path()..moveTo(point(0).dx, point(0).dy);
    for (var i = 1; i < values.length; i++) {
      path.lineTo(point(i).dx, point(i).dy);
    }
    final lineColor = color ?? pal.tint;
    if (area) {
      final fill = Path.from(path)
        ..lineTo(size.width, size.height - 24)
        ..lineTo(0, size.height - 24)
        ..close();
      canvas.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              lineColor.withValues(alpha: 0.30),
              lineColor.withValues(alpha: 0.02)
            ],
          ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke,
    );
    for (var i = 0; i < values.length; i++) {
      canvas.drawCircle(point(i), 2.6, Paint()..color = lineColor);
    }
  }

  @override
  bool shouldRepaint(covariant _TrendPainter old) =>
      old.values != values || old.area != area || old.color != color;
}

/// 收支柱状图：按天/周/月分组，双子（支出红/收入绿），自绘
class BarChart extends StatelessWidget {
  final List<double> expense;
  final List<double> income;
  final List<String> labels;
  final double height;

  BarChart({
    super.key,
    required this.expense,
    required this.income,
    required this.labels,
    this.height = 150,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Column(
        children: [
          Expanded(
            child: CustomPaint(
              painter: _BarPainter(expense, income),
              size: Size.infinite,
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final l in labels)
                Expanded(
                    child: Text(l,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 9, color: pal.secondary))),
            ],
          ),
        ],
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  final List<double> expense;
  final List<double> income;
  _BarPainter(this.expense, this.income);

  @override
  void paint(Canvas canvas, Size size) {
    final n = expense.length;
    if (n == 0) return;
    final maxV = [for (final v in expense) v, for (final v in income) v]
        .fold<double>(0.0, (a, b) => a > b ? a : b);
    if (maxV <= 0) return;
    final baseY = size.height;
    final chartH = size.height - 6;
    final slot = size.width / n;
    final barW = (slot * 0.32).clamp(2.0, 14.0);

    final grid = Paint()
      ..color = pal.separator
      ..strokeWidth = 0.5;
    for (var i = 1; i <= 2; i++) {
      final y = baseY - chartH * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    for (var i = 0; i < n; i++) {
      final cx = slot * i + slot / 2;
      final eh = (expense[i] / maxV) * chartH;
      final ih = (income[i] / maxV) * chartH;
      if (eh > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx - barW - 1, baseY - eh, barW, eh),
            const Radius.circular(2),
          ),
          Paint()..color = pal.red,
        );
      }
      if (ih > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx + 1, baseY - ih, barW, ih),
            const Radius.circular(2),
          ),
          Paint()..color = pal.posGreen,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BarPainter old) =>
      old.expense != expense || old.income != income;
}
