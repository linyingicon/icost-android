import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/assets/presentation/pages/assets_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  testWidgets('资产页入口行箭头右对齐（同一列）', (tester) async {
    _size(tester);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: AssetsPage(controller: _c()))),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    const keys = [
      'arrow-credit',
      'arrow-health',
      'arrow-xborder',
      'arrow-currency'
    ];
    final rights = <String, double>{};
    for (final k in keys) {
      final f = find.byKey(ValueKey(k));
      expect(f, findsOneWidget, reason: '应找到箭头：$k');
      rights[k] = tester.getRect(f).right;
    }
    final values = rights.values.toList();
    for (var i = 1; i < values.length; i++) {
      expect((values[i] - values[0]).abs(), lessThan(1.0),
          reason: '箭头应右对齐：$rights');
    }
  });
}
