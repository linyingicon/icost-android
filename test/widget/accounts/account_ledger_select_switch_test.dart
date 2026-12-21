import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 2000);
  t.view.devicePixelRatio = 1;
  addTearDown(() => t.view.reset());
}

/// 打开账户表单 → 编辑字段 → 保存，返回结果 map
Future<Map<String, dynamic>> _saveForm(
  WidgetTester tester,
  AppController c, {
  bool selectable = false,
  Account? account,
  Map<String, String>? preset,
}) async {
  Map<String, dynamic>? result;
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (ctx) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () async {
              result = await showModalBottomSheet<Map<String, dynamic>>(
                context: ctx,
                isScrollControlled: true,
                builder: (_) => account == null
                    ? AccountFormSheet(
                        controller: c,
                        preset: preset ?? {'type': 'fund', 'name': '测试账户'})
                    : AccountFormSheet(controller: c, account: account),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle(const Duration(milliseconds: 300));
  if (selectable) {
    // 打开归属账本弹层，选一个非当前账本
    await tester.tap(find.text('归属到账本').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    await tester.tap(find.text('旅行账本').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
  }
  await tester.tap(find.text('保存'));
  await tester.pumpAndSettle(const Duration(milliseconds: 300));
  expect(result, isNotNull);
  if (result!['_splitAccounts'] != null) {
    return (result!['_splitAccounts'] as List).first as Map<String, dynamic>;
  }
  return result!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('账户归属账本开关默认关闭', () {
    expect(_c().store!.state.settings.accountLedgerSelectable, isFalse);
  });

  testWidgets('资产页含账户归属账本开关且可切换', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: AccountsPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('账户可选择归属账本'), findsOneWidget);
    expect(find.text('开启后，添加/编辑账户时可指定归属账本'), findsOneWidget);
  });

  testWidgets('开关关闭时新增账户归属当前账本', (tester) async {
    await _size(tester);
    final c = _c();
    final current = c.store!.state.ledger;
    final saved = await _saveForm(tester, c);
    expect(saved['ledger'], current, reason: '未开启账本选择时，新账户应归属当前账本');
  });

  testWidgets('开关开启时可选择归属账本', (tester) async {
    await _size(tester);
    final c = _c();
    c.store!.state.settings.raw['accountLedgerSelectable'] = true;
    // 确保弹层里有「旅行账本」可选
    c.store!.addLedger('旅行账本');
    final saved = await _saveForm(tester, c, selectable: true);
    expect(saved['ledger'], '旅行账本');
  });

  testWidgets('开关关闭但账户已有明确归属时保留不变', (tester) async {
    await _size(tester);
    final c = _c();
    final acc = c.store!.addAccount({
      'name': '旅行卡',
      'type': 'fund',
      'balance': 100,
      'ledger': '旅行账本',
    });
    final saved = await _saveForm(tester, c, account: acc);
    expect(saved['ledger'], '旅行账本', reason: '已有明确归属的账户不应因编辑其它字段被挪到当前账本');
  });
}
