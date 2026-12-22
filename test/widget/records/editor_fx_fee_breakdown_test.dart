import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('港币换人民币：到账换算卡片把净损益与优惠、手续费、往返并成一条',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final c = _c();
    final rec = Record({
      'id': 'fx_fee_preview',
      'type': 'transfer',
      'amount': 704.28,
      'currency': 'HKD',
      'accountId': 'hsbc',
      'toAccountId': 'cmb',
      'toCurrency': 'CNY',
      'toAmount': 598.00,
      'fee': 16.93,
      'discount': 27,
      'feeSide': 'from',
      'discountSide': 'from',
      'date': '2026-12-22T10:00',
      'ledger': c.store!.state.ledger,
    });

    await tester.pumpWidget(MaterialApp(
      home: EditorPage(
        controller: c,
        defaultMonth: nowMonth(),
        record: rec,
      ),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('含费用净损益'), findsOneWidget);
    expect(
      find.textContaining('优惠 27.00 HKD · 手续费 16.93 HKD'),
      findsOneWidget,
    );
    // 三条长提示已合并，不再重复出现解释句与往返明细
    expect(find.textContaining('预计换汇损失'), findsNothing);
    expect(find.textContaining('保存后计入汇兑损益'), findsNothing);
    expect(find.textContaining('往返预估'), findsNothing);
    expect(find.textContaining('含费用明细：'), findsNothing);
    // 汇率行与「恢复按汇率」已精简掉
    expect(find.text('恢复按汇率'), findsNothing);
    expect(find.textContaining('1 HKD ='), findsNothing);
    expect(find.text('参考汇率'), findsNothing);
    expect(find.text('已存整体汇率'), findsNothing);
    expect(tester.takeException(), isNull, reason: '390px 下不应溢出');
  });

  testWidgets('没有优惠也没有手续费时只显示预计换汇损益一条', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final c = _c();
    final rec = Record({
      'id': 'fx_plain_preview',
      'type': 'transfer',
      'amount': 704.28,
      'currency': 'HKD',
      'accountId': 'hsbc',
      'toAccountId': 'cmb',
      'toCurrency': 'CNY',
      'toAmount': 598.00,
      'toAmountManual': true,
      'date': '2026-12-22T10:00',
      'ledger': c.store!.state.ledger,
    });

    await tester.pumpWidget(MaterialApp(
      home: EditorPage(
        controller: c,
        defaultMonth: nowMonth(),
        record: rec,
      ),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.textContaining('含费用净损益'), findsNothing);
    expect(find.textContaining('预计换汇'), findsOneWidget);
    expect(find.textContaining('保存后计入汇兑损益'), findsNothing);
    expect(tester.takeException(), isNull, reason: '390px 下不应溢出');
  });
}
