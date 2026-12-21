import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/ledgers/presentation/pages/ledgers_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  testWidgets('账本管理里新建账本，列表即时出现', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: LedgersPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.text('新建账本'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField).first, '测试账本');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    expect(c.store!.state.ledgers.any((l) => l.name == '测试账本'), isTrue);
    expect(find.text('测试账本'), findsOneWidget);
  });
}
