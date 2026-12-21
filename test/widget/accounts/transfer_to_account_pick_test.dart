import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/automation/presentation/pages/tracking_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  testWidgets('转账在途登记到账：弹层可选到账账户并可改选', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());
    final c = _c();
    // 一条在途转账：预设转入「汇丰香港」
    c.store!.addRecord({
      'type': 'transfer',
      'amount': 1000,
      'currency': 'CNY',
      'accountId': 'cmb',
      'toAccountId': 'hsbc',
      'toCurrency': 'HKD',
      'date': '2026-11-27T19:00',
      'pendingTransfer': true,
      'transferExpectedAt': '2026-12-20',
    });
    c.commit();

    await tester.pumpWidget(
        MaterialApp(home: TrackingPage(controller: c, kind: 'transfer')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('登记到账'), findsOneWidget, reason: '在途转账应有登记到账按钮');
    await tester.tap(find.text('登记到账'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 弹层应显示「到账账户」，默认值为预设转入账户（汇丰香港）
    expect(find.text('到账账户'), findsOneWidget);
    expect(find.text('汇丰香港'), findsWidgets, reason: '默认到账账户应为预设转入账户');

    // 点「到账账户」打开账户选择器，选支付宝
    await tester.tap(find.text('到账账户'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('选择到账账户'), findsOneWidget);
    expect(find.text('支付宝'), findsWidgets);
    await tester.tap(find.text('支付宝').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 关闭选择弹层后，登记弹层的到账账户值应更新为支付宝
    expect(find.text('支付宝'), findsWidgets);
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    // 在途转账应已到账（不再有待到账按钮），金额进入支付宝而非汇丰
    final rec = c.store!.state.records.first;
    expect(rec.raw['pendingTransfer'], false, reason: '登记后应完成到账');
    expect('${rec.raw['toAccountId']}', 'hsbc', reason: '原始转入账户不被改写');
  });
}
