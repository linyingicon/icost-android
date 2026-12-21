import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/features/assets/presentation/pages/assets_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  testWidgets('非香港账户（八达通）也能把币种改成港币', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AccountFormSheet(
          controller: _c(),
          preset: const {'type': 'recharge', 'name': '八达通'},
        ),
      ),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 打开币种选择
    await tester.tap(find.text('CNY').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.text('HKD').last);
    // 取消人民币，只保留港币（港币成为主币种）
    await tester.tap(find.text('CNY').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('HKD'), findsOneWidget);
    expect(find.text('CNY'), findsNothing);
  });

  testWidgets('非香港账户选港币后保存：币种写入 HKD，资产页按 HK\$ 显示', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());
    final c = _c();
    Map<String, dynamic>? saved;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => ElevatedButton(
            onPressed: () async {
              saved = await Navigator.of(ctx).push<Map<String, dynamic>>(
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    body: AccountFormSheet(
                      controller: c,
                      preset: const {'type': 'recharge', 'name': '八达通'},
                    ),
                  ),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 币种改成港币（取消人民币，只保留 HKD）
    await tester.tap(find.text('CNY').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.text('HKD').last);
    await tester.tap(find.text('CNY').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(saved, isNotNull);
    expect(saved!['currency'], 'HKD', reason: '保存不能把选中的港币换成人民币');
    expect((saved!['subs'] as List).first['code'], 'HKD');

    // 落到账户后，资产页金额符号必须是 HK$
    c.store!.addAccount(saved!);
    c.commit();
    expect(c.store!.state.accounts.any((a) => a.name == '八达通'), isTrue);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AssetsPage(controller: c)),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    // 资产页按需构建，先滚动到充值账户分组
    await tester.scrollUntilVisible(find.text('八达通'), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.text('八达通'), findsOneWidget);
    expect(find.text('HK\$0.00'), findsOneWidget, reason: '港币账户不能显示成人民币符号');
  });

  testWidgets('编辑已有的美元账户：币种保持 USD，不会被改成人民币', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());
    final c = _c();
    final paypal = c.store!.state.accounts.firstWhere((a) => a.id == 'paypal');
    Map<String, dynamic>? saved;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => ElevatedButton(
            onPressed: () async {
              saved = await Navigator.of(ctx).push<Map<String, dynamic>>(
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    body: AccountFormSheet(controller: c, account: paypal),
                  ),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('USD'), findsOneWidget);
    expect(find.text('CNY'), findsNothing, reason: '编辑时不应把币种改成人民币');

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(saved, isNotNull);
    expect(saved!['currency'], 'USD');
    expect((saved!['subs'] as List).first['code'], 'USD');
  });

  testWidgets('旧数据 currency 与 subs 不一致时，按 subs 主币种显示金额', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());
    final c = _c();
    final acc = c.store!.state.accounts.firstWhere((a) => a.id == 'cmb');
    // 模拟历史数据：currency 字段残留 CNY，但 subs 主币种是 USD
    acc.raw['currency'] = 'CNY';
    acc.raw['balance'] = 1000;
    acc.raw['subs'] = [
      {'code': 'USD', 'balance': 1000}
    ];
    c.commit();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AssetsPage(controller: c)),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('\$1,000.00'), findsOneWidget,
        reason: '金额与符号都应使用 subs 主币种');
    expect(find.text('¥1,000.00'), findsNothing);
  });
}
