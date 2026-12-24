import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/records/presentation/pages/record_detail_page.dart';
import 'package:youshu_app/shared/widgets/lists/swipe_actions.dart';

AppController _controller() {
  final d = jsonDecode(File('test/fixtures/state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Record _record(Store s) => s.addRecord({
      'type': 'expense',
      'amount': 88,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': s.state.accounts.first.id,
      'date': '2026-12-01T10:00',
      'tagIds': <String>[],
      'ledger': s.state.ledger,
    });

void main() {
  testWidgets('账单被删除后详情层自动关闭，不残留「账单不存在」页', (tester) async {
    addTearDown(() => tester.view.reset());
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    final c = _controller();
    final s = c.store!;
    final r = _record(s);
    c.commit();

    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: nav,
      navigatorObservers: [swipeRouteObserver],
      home: const Scaffold(body: Center(child: Text('账单列表'))),
    ));
    nav.currentState!.push(MaterialPageRoute(
      builder: (_) => RecordDetailPage(
          controller: c, recordId: r.id, initialRecord: r),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    expect(find.text('账单详情'), findsWidgets);

    // 模拟进入「编辑」页后删除该账单再返回：详情层应自动关闭
    nav.currentState!.push(MaterialPageRoute(
      builder: (_) => const Scaffold(body: Center(child: Text('编辑页'))),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    expect(s.deleteRecord(r.id), isTrue);
    c.commit();
    nav.currentState!.pop();
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    expect(find.text('账单列表'), findsOneWidget);
    expect(find.text('账单不存在'), findsNothing);
  });

  testWidgets('resetAllSwipes 让已展开的滑动行立即归位', (tester) async {
    addTearDown(() => tester.view.reset());
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    final key = GlobalKey<SwipeActionsState>();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SwipeActions(
          key: key,
          actions: [
            SwipeAct(
              label: '删除',
              icon: Icons.delete_outline,
              color: Colors.red,
              onTap: () {},
            ),
          ],
          child: Container(height: 80, color: Colors.white),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(SwipeActions), const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(key.currentState!.offset, lessThan(-1));

    resetAllSwipes();
    await tester.pumpAndSettle();
    expect(key.currentState!.offset, 0);
  });
}
