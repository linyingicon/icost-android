import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/analytics/presentation/pages/charts_page.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  testWidgets('统计页灰底改白底+分隔线：分段控件/结余小卡/洞察图标块', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final pal = kLight;
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ChartsPage(controller: _c()))));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    // 所有带 BoxDecoration 的 Container 里，白底(surface)且带 separator 细描边的，
    // 就是这次从 surfaceAlt 灰底改过来的块。至少有：分段控件条 + 总支出 + 总收入 + 4 个洞察图标 ≈ 7 处。
    final containers = tester.widgetList<Container>(find.byType(Container));
    int whiteWithBorder = 0;
    int grayAlt = 0;
    for (final c in containers) {
      final deco = c.decoration;
      if (deco is! BoxDecoration) continue;
      final color = deco.color;
      final border = deco.border;
      if (color == pal.surface && border is BoxBorder && border.top.width > 0) {
        whiteWithBorder++;
      }
      if (color == pal.surfaceAlt) grayAlt++;
    }

    expect(whiteWithBorder, greaterThanOrEqualTo(7),
        reason: '分段控件条 + 总支出/总收入 + 4 个洞察图标块都应是白底+分隔线');
    // 当前月视图下不应再有 surfaceAlt 灰底块（剩余的日期按钮/chip 在范围视图或筛选态才出现）
    expect(grayAlt, 0, reason: '统计页主要展示区不应再有灰色块');
  });
}
