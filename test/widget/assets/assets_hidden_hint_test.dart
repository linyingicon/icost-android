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
  testWidgets('资产页：账户都被隐藏时给出恢复入口', (t) async {
    _size(t);
    final c = _c();
    for (final a in c.store!.state.accounts) {
      a.raw['hidden'] = true;
    }
    c.commit();
    await t.pumpWidget(MaterialApp(home: AssetsPage(controller: c)));
    await t.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('账户被隐藏了'), findsOneWidget);
    expect(find.text('查看隐藏账户'), findsOneWidget);
  });

  testWidgets('资产页：有可见账户时不显示隐藏提示', (t) async {
    _size(t);
    final c = _c();
    await t.pumpWidget(MaterialApp(home: AssetsPage(controller: c)));
    await t.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('账户被隐藏了'), findsNothing);
  });

  testWidgets('资产页：账户账本标记与当前账本不一致时仍显示', (t) async {
    _size(t);
    final c = _c();
    final acc = c.store!.state.accounts.first;
    for (final a in c.store!.state.accounts) {
      a.raw['ledger'] = '另一个账本';
    }
    c.store!.state.raw['ledger'] = '默认账本';
    c.commit();
    await t.pumpWidget(MaterialApp(home: AssetsPage(controller: c)));
    await t.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text(acc.name), findsWidgets, reason: '账本标记对不上时不能让账户从资产页消失');
  });

  testWidgets('资产页：未知账户类型并入资金账户显示', (t) async {
    _size(t);
    final c = _c();
    final acc = c.store!.state.accounts.first;
    acc.raw['type'] = 'legacy_debit';
    c.commit();
    await t.pumpWidget(MaterialApp(home: AssetsPage(controller: c)));
    await t.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text(acc.name), findsWidgets, reason: '恢复旧数据后未知类型也必须能看到账户');
  });

  testWidgets('资产页：恢复数据后自动刷新出账户', (t) async {
    _size(t);
    final c = AppController();
    c.replaceState(IcostState.fromJson(<String, dynamic>{
      'version': 1,
      'ledger': '默认账本',
      'records': <dynamic>[],
      'accounts': <dynamic>[],
      'categories': <dynamic>[],
    }));
    await t.pumpWidget(MaterialApp(home: AssetsPage(controller: c)));
    await t.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('还没有账户'), findsOneWidget);

    // 模拟清空后重新登录 / 恢复备份：整包替换数据
    final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
        as Map<String, dynamic>;
    c.replaceState(IcostState.fromJson(d));
    await t.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('还没有账户'), findsNothing);
    expect(find.text(c.store!.state.accounts.first.name), findsWidgets,
        reason: '恢复数据后资产页必须立即刷新，不能停留在空列表');
  });
}
