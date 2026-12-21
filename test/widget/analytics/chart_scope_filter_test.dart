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

Future<ChartsPageState> _boot(WidgetTester t, AppController c) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
  await t.pumpWidget(MaterialApp(home: ChartsPage(controller: c)));
  await t.pumpAndSettle(const Duration(milliseconds: 300));
  final state = t.state<ChartsPageState>(find.byType(ChartsPage));
  // 示例数据账单在 2026-09~11，切到范围模式覆盖这些月份
  await t.tap(find.text('范围'));
  await t.pumpAndSettle(const Duration(milliseconds: 200));
  state.setRangeForTest('2026-09-01', '2026-11-30');
  await t.pumpAndSettle(const Duration(milliseconds: 200));
  return state;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('P2 C9：账户范围筛选只保留该账户的账单', (tester) async {
    final c = _c();
    final state = await _boot(tester, c);
    final all = state.recordsForTest();
    expect(all.isNotEmpty, isTrue);

    // 选当月实际有账单的账户作为筛选范围
    final accId = all.first.accountId;
    state.setScopeForTest(accounts: {accId});
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    final filtered = state.recordsForTest();
    expect(filtered.isNotEmpty, isTrue);
    for (final r in filtered) {
      expect(r.accountId == accId || r.toAccountId == accId, isTrue,
          reason: '筛选结果必须属于所选账户');
    }
    expect(filtered.length <= all.length, isTrue);
  });

  testWidgets('P2 C9：分类范围筛选只保留该分类账单', (tester) async {
    final c = _c();
    final state = await _boot(tester, c);
    final store = c.store!;
    final firstCat = store.state.categories.first;
    state.setScopeForTest(categories: {firstCat.id});
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    final filtered = state.recordsForTest();
    for (final r in filtered) {
      final parent = store.state.categoryById[r.catId]?.parentId;
      expect(r.catId == firstCat.id || parent == firstCat.id, isTrue,
          reason: '筛选包含二级分类');
    }
  });

  testWidgets('P2 C9：账户+分类同时筛选取交集，清除后恢复', (tester) async {
    final c = _c();
    final state = await _boot(tester, c);
    final store = c.store!;
    final all = state.recordsForTest();
    final acc = store.state.accounts.first;
    final cat = store.state.categories.first;
    state.setScopeForTest(accounts: {acc.id}, categories: {cat.id});
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    final both = state.recordsForTest();
    expect(both.length <= all.length, isTrue);

    state.setScopeForTest(accounts: <String>{}, categories: <String>{});
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(state.recordsForTest().length, all.length, reason: '清除筛选后恢复全部');
  });

  testWidgets('P2 C9：筛选 chip UI 可见', (tester) async {
    final c = _c();
    await _boot(tester, c);
    expect(find.text('全部账户'), findsOneWidget);
    expect(find.text('全部分类'), findsOneWidget);
  });
}
