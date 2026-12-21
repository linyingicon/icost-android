import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  fixedMonth = '2026-11'; // 示例数据固定在 2026-11
  testWidgets('账单行标签胶囊使用标签自身颜色（对齐 Web，而非统一蓝底）', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: BillsPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 「海外」标签色 #FF9F0A（橙色，非蓝）；账单「Amazon 耳机」带此标签
    final chipText = find.text('海外');
    expect(chipText, findsWidgets, reason: '账单列表应显示海外标签');

    // 找到胶囊 Container：其 decoration 背景应为橙色 12% 淡底
    final chip = find.ancestor(
        of: chipText.first,
        matching: find.byWidgetPredicate((w) {
          if (w is! Container || w.decoration is! BoxDecoration) return false;
          final d = w.decoration as BoxDecoration;
          return d.borderRadius == BorderRadius.circular(999);
        }));
    expect(chip, findsWidgets, reason: '标签应为全圆角胶囊');

    final container = tester.widget<Container>(chip.first);
    final deco = container.decoration as BoxDecoration;
    final orange = hexColor('#FF9F0A');
    final expected = orange.withValues(alpha: 0.12);
    expect(deco.color, expected, reason: '胶囊背景应为标签自身颜色 12% 淡底，而非统一蓝底');

    final radius = deco.borderRadius as BorderRadius;
    expect(radius.topLeft.x, 999, reason: '全圆角胶囊');

    // 文字颜色 = 标签色，且加粗
    final txt = tester.widget<Text>(
        find.descendant(of: chip.first, matching: find.text('海外')).first);
    expect(txt.style?.color, orange, reason: '胶囊文字应为标签自身颜色');
    expect(txt.style?.fontWeight, FontWeight.w700,
        reason: '胶囊文字应加粗（对齐 Web 700）');
  });

  test('tagChip 对空颜色回退为蓝色', () {
    final chip = tagChip('测试', '');
    expect(chip, isA<Container>());
    final deco = (chip as Container).decoration as BoxDecoration;
    expect(deco.color, hexColor('#0A84FF').withValues(alpha: 0.12));
  });
}
