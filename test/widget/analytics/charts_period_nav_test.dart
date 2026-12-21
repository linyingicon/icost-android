import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/analytics/presentation/pages/charts_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  testWidgets('图表：周可切换到上周，年可切换到去年', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ChartsPage(controller: _c()))));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    await tester.tap(find.text('周').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('本周'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.chevron_left).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('本周'), findsNothing);

    await tester.tap(find.text('年').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    final year = DateTime.now().year;
    expect(find.text('$year 年'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.chevron_left).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('${year - 1} 年'), findsOneWidget);
  });
}
