import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';

AppController _controller() {
  final c = AppController();
  c.replaceState(IcostState.fromJson(
      jsonDecode(File('assets/sample_state.json').readAsStringSync())
          as Map<String, dynamic>));
  return c;
}

String _nowIso() {
  final n = DateTime.now();
  String p(int v) => v.toString().padLeft(2, '0');
  return '${n.year}-${p(n.month)}-${p(n.day)}T${p(n.hour)}:${p(n.minute)}';
}

void main() {
  testWidgets('账单页支持多选删除', (tester) async {
    tester.view.physicalSize = const Size(390, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final c = _controller();
    final store = c.store!;
    for (var i = 0; i < 3; i++) {
      store.addRecord({
        'type': 'expense',
        'amount': 10.0,
        'accountId': 'a1',
        'catId': 'c1',
        'note': '多选测试$i',
        'date': _nowIso(),
      });
    }
    final month = nowMonth();
    final visibleCount = store.recordsForMonth(month).length;
    expect(visibleCount, greaterThanOrEqualTo(3));

    await tester.pumpWidget(MaterialApp(home: BillsPage(controller: c)));
    await tester.pumpAndSettle();

    // 长按任一账单进入多选 → 全选 → 已选数量正确
    await tester.longPress(find.textContaining('多选测试0').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('全选'));
    await tester.pumpAndSettle();
    expect(find.text('已选 $visibleCount 项'), findsOneWidget);

    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '删除').last);
    await tester.pumpAndSettle();

    // 本月账单清空，删除后不可恢复
    expect(store.recordsForMonth(month), isEmpty);
    expect(find.text('全选'), findsNothing); // 已退出多选模式
  });
}
