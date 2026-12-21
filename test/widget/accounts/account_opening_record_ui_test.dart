import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';

void main() {
  testWidgets('新增账户填写初始金额后生成账户创建记录', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final c = AppController();
    c.replaceState(IcostState.fromJson(
        jsonDecode(File('assets/sample_state.json').readAsStringSync())
            as Map<String, dynamic>));

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => createAccountFlow(ctx, c),
              child: const Text('add'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('add'));
    await tester.pumpAndSettle();

    final cash = find.text('现金钱包');
    await tester.ensureVisible(cash);
    await tester.tap(cash);
    await tester.pumpAndSettle();

    // 账户名称
    await tester.enterText(find.byType(TextField).first, '测试现金');
    // 余额输入框（唯一一个不弹系统键盘的输入框）
    final balField = find.byWidgetPredicate(
        (w) => w is TextField && w.keyboardType == TextInputType.none);
    expect(balField, findsOneWidget);
    await tester.enterText(balField, '1234');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final rec = c.store!.state.records.where((r) => r.note == '账户创建').toList();
    expect(rec.length, 1);
    expect(rec.first.amount.toDouble(), 1234);
    expect(rec.first.type, 'income');
  });
}
