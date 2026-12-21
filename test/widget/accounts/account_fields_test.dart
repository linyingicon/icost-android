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
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  testWidgets('储蓄模板含计入总资产/记账时可被选择；归属账本开关默认关闭不显示', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: AccountFormSheet(
          controller: c,
          preset: {'type': 'fund', 'name': '储蓄卡', 'icon': 'svg:card'}),
    )));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('计入总资产'), findsOneWidget);
    expect(find.text('记账时可被选择'), findsOneWidget);
    expect(find.text('归属到账本'), findsNothing);
  });

  testWidgets('开启账户归属账本开关后，表单显示账本选择', (tester) async {
    await _size(tester);
    final c = _c();
    c.store!.state.settings.raw['accountLedgerSelectable'] = true;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: AccountFormSheet(
          controller: c,
          preset: {'type': 'fund', 'name': '储蓄卡', 'icon': 'svg:card'}),
    )));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('归属到账本'), findsOneWidget);
    expect(find.text('全部账本'), findsOneWidget);
    expect(find.text('设置后，账户仅在指定账本中显示'), findsOneWidget);
  });

  testWidgets('新增账户写入 selectable/ledger，默认 true 与空', (tester) async {
    final c = _c();
    final a = c.store!.addAccount({
      'name': '测试卡',
      'type': 'fund',
      'balance': 100,
      'selectable': false,
      'ledger': '旅行账本',
    });
    expect(a.selectable, isFalse);
    expect(a.ledgerOf, '旅行账本');
    // 老账户未带字段时默认可选 + 全部账本
    final old = c.store!.state.accounts.first;
    expect(old.raw.containsKey('selectable'), isFalse);
    expect(old.selectable, isTrue);
    expect(old.ledgerOf, '');
  });

  testWidgets('香港储蓄卡表单显示 FPS ID，并随保存写入', (tester) async {
    await _size(tester);
    final c = _c();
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
                  builder: (_) => AccountFormSheet(
                    controller: c,
                    preset: {
                      'type': 'fund',
                      'name': '汇丰银行(香港)储蓄卡',
                      'icon': 'svg:card',
                      'region': 'hk',
                    },
                  ),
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

    expect(find.text('FPS ID'), findsOneWidget);
    final container = find
        .ancestor(of: find.text('FPS ID'), matching: find.byType(Container))
        .first;
    final field =
        find.descendant(of: container, matching: find.byType(TextField)).first;
    await tester.enterText(field, '61234567');
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(result, isNotNull);
    // 香港多币种储蓄卡走拆分模式，结果包在 _splitAccounts 里
    final split = result!['_splitAccounts'] as List;
    expect((split.first as Map)['fpsId'], '61234567');
  });

  testWidgets('卡号输入框只在储蓄卡 / 信用卡表单出现', (tester) async {
    await _size(tester);
    final c = _c();
    // 非银行卡类型：两个卡号字段和 FPS 都不应出现
    for (final t in ['invest', 'recharge', 'rc', 'receivable', 'payable']) {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: AccountFormSheet(
                  key: ValueKey('form-$t'),
                  controller: c,
                  preset: {'type': t}))));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      expect(find.text('储蓄卡卡号'), findsNothing, reason: '$t 不应有储蓄卡卡号');
      expect(find.text('信用卡卡号'), findsNothing, reason: '$t 不应有信用卡卡号');
      expect(find.text('FPS ID'), findsNothing, reason: '$t 不应有 FPS ID');
    }
    // 同为资金账户但不是银行卡：钱包 / 电子账户不显示卡号
    for (final n in ['支付宝', '微信钱包', '现金钱包']) {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: AccountFormSheet(
                  key: ValueKey('form-fund-$n'),
                  controller: c,
                  preset: {'type': 'fund', 'name': n}))));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      expect(find.text('储蓄卡卡号'), findsNothing, reason: '$n 不应有储蓄卡卡号');
      expect(find.text('FPS ID'), findsNothing, reason: '$n 不应有 FPS ID');
    }

    // 储蓄卡 / 信用卡：各自的卡号字段存在
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AccountFormSheet(
                key: const ValueKey('form-fund'),
                controller: c,
                preset: {'type': 'fund', 'name': '储蓄卡'}))));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.text('储蓄卡卡号'), findsOneWidget);
    expect(find.text('信用卡卡号'), findsNothing);

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AccountFormSheet(
                key: const ValueKey('form-credit'),
                controller: c,
                preset: {'type': 'credit', 'name': '信用卡'}))));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.text('信用卡卡号'), findsOneWidget);
    expect(find.text('储蓄卡卡号'), findsNothing);
  });

  testWidgets('账户详情只在储蓄卡 / 信用卡展示卡号信息', (tester) async {
    await _size(tester);
    final c = _c();
    final invest = c.store!.addAccount({
      'name': '理财A',
      'type': 'invest',
      'balance': 100,
    });
    // 模拟历史数据 / 改过类型后遗留的卡号字段
    invest.raw['cardNo'] = '6222 0000';
    invest.raw['fpsId'] = '61234567';
    final fund = c.store!.addAccount({
      'name': '招行储蓄卡',
      'type': 'fund',
      'balance': 100,
    });
    fund.raw['cardNo'] = '6222 1111';
    c.commit();

    await tester.pumpWidget(MaterialApp(
        home:
            Scaffold(body: AccountDetailPage(controller: c, account: invest))));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.textContaining('卡号'), findsNothing);
    expect(find.textContaining('FPS ID'), findsNothing);

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: AccountDetailPage(controller: c, account: fund))));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.textContaining('卡号 62221111'), findsOneWidget);
  });

  testWidgets('积分账户表单不显示币种，余额按积分展示', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AccountFormSheet(
                controller: c, preset: {'type': 'rc', 'name': 'Reward+'}))));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    expect(find.text('币种'), findsNothing);
    expect(find.text('积分余额'), findsOneWidget);
  });

  testWidgets('积分账户详情用「分」展示，不出现货币符号', (tester) async {
    await _size(tester);
    final c = _c();
    final rc = c.store!.addAccount({
      'name': 'Reward+',
      'type': 'rc',
      'balance': 1234,
    });
    c.commit();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: AccountDetailPage(controller: c, account: rc))));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    expect(find.text('积分余额'), findsOneWidget);
    expect(find.textContaining('1,234 分'), findsWidgets);
    expect(find.textContaining('¥'), findsNothing);
  });
}

// 追加到 main 外会用独立 main，改为新文件
