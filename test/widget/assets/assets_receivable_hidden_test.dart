import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/assets/presentation/pages/assets_page.dart';
import 'package:youshu_app/features/accounts/presentation/pages/hidden_accounts_page.dart';
import 'package:youshu_app/features/assets/presentation/pages/receivable_page.dart';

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
  testWidgets('资产页不再有下方「应收应付」账户分组，功能集中到上方并排卡', (tester) async {
    _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: AssetsPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 下方重复的「应收应付」分组标题应移除
    expect(find.text('应收应付'), findsNothing, reason: '应收应付两处重复，下方分组应移除');
    // 上方并排卡仍在（应收/应付）
    expect(find.text('应收'), findsWidgets);
    expect(find.text('应付'), findsWidgets);
  });

  testWidgets('点击「应收」并排卡进入应收明细页，列出应收账户并带收款/详情', (tester) async {
    _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: AssetsPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.text('应收').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.byType(ReceivablePage), findsOneWidget,
        reason: '点击应收卡应进入应收明细页');
    expect(find.text('借给同事'), findsOneWidget, reason: '应列出应收账户');
    expect(find.text('收款'), findsWidgets);
    expect(find.text('详情'), findsWidgets);
    // 不应混入应付账户
    expect(find.text('待付房租'), findsNothing);
  });

  testWidgets('点击「应付」并排卡进入应付明细页，列出应付账户并带付款', (tester) async {
    _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: AssetsPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.text('应付').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.byType(ReceivablePage), findsOneWidget);
    expect(find.text('待付房租'), findsOneWidget, reason: '应列出应付账户');
    expect(find.text('付款'), findsWidgets);
  });

  testWidgets('隐藏账户标签可点击进入「已隐藏资产」页并可恢复', (tester) async {
    _size(tester);
    final c = _c();
    // 预置一个隐藏账户（样例里已有一个 hiddenacc）
    expect(c.store!.state.accounts.any((a) => a.hidden), isTrue);

    await tester.pumpWidget(MaterialApp(home: AssetsPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final entry = find.byKey(const Key('hidden-accounts-entry'));
    expect(entry, findsOneWidget, reason: '净资产卡应有隐藏账户入口');
    await tester.tap(entry);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.byType(HiddenAccountsPage), findsOneWidget,
        reason: '点击应进入已隐藏资产页');
    expect(find.text('隐藏账户'), findsOneWidget, reason: '应列出隐藏账户');
    expect(find.text('取消隐藏'), findsOneWidget);

    // 点「取消隐藏」→ 账户恢复
    await tester.tap(find.text('取消隐藏').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    final restored =
        c.store!.state.accounts.firstWhere((a) => a.id == 'hiddenacc');
    expect(restored.hidden, isFalse, reason: '取消隐藏后账户应恢复显示');
  });

  testWidgets('应收结算真实写入：生成转账且待收减少', (tester) async {
    final c = _c();
    final store = c.store!;
    final acc = store.state.accounts.firstWhere((a) => a.id == 'recv');
    final before = store.accTotalBase(acc).abs();
    final recsBefore = store.state.records.length;
    final cash = store.state.accounts.firstWhere((a) => a.id == 'cmb');

    // 结算一半
    final err = store.settleReceivable(acc.id, before / 2, cash.id);
    expect(err, isNull, reason: '合法结算应成功');
    expect(store.state.records.length, recsBefore + 1, reason: '应生成一笔转账记录');
    final after = store.accTotalBase(acc).abs();
    expect(after, lessThan(before), reason: '待收金额应减少');

    final rec = store.state.records.first;
    expect(rec.type, 'transfer');
    expect(rec.note, contains('应收结算'));
  });
}
