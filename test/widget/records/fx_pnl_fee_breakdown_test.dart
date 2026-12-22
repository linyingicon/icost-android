import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/records/presentation/pages/record_detail_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('跨币种转账换汇损益写入手续费/优惠与含费用净损益，金额与统计口径不变', () {
    final s = _c().store!;
    const srcAmt = 10000.0;
    const fee = 50.0;
    const disc = 20.0;
    const toAmount = 8500.0;

    final rec = s.addRecord({
      'type': 'transfer',
      'amount': srcAmt,
      'currency': 'HKD',
      'accountId': 'hsbc',
      'toAccountId': 'cmb',
      'toCurrency': 'CNY',
      'toAmount': toAmount,
      'fee': fee,
      'discount': disc,
      'feeSide': 'to',
      'discountSide': 'to',
      'date': '2026-12-22T10:00',
    });

    final fx = s.records
        .where((r) => r.raw['fxPnl'] == true && r.companionOf == rec.id)
        .toList();
    expect(fx.length, 1);
    final r = fx.first.raw;
    final base = s.baseCurrency();
    final feeBase = s.convert(fee, 'HKD', base);
    final discBase = s.convert(disc, 'HKD', base);
    // 纯汇率差（现有口径）：到账 - 转出本金 + 到账侧手续费 - 到账侧优惠
    final pureDiff = toAmount -
        s.convert(srcAmt, 'HKD', base) +
        feeBase -
        discBase;

    expect(r['fxFeeBase'], closeTo(feeBase, 0.01));
    expect(r['fxDiscountBase'], closeTo(discBase, 0.01));
    expect(r['fxNetPnl'], closeTo(pureDiff - feeBase + discBase, 0.01));
    expect(r['amount'], closeTo(pureDiff.abs(), 0.01),
        reason: '损益金额仍为原口径，不重复计入收支统计');
    expect(r['noBalance'], isTrue);
    expect(r['excludeFromBudget'], isTrue);

    // 独立的手续费 / 优惠账单仍按原口径计入收支统计
    final extras = s.records
        .where((e) => e.companionOf == rec.id)
        .toList();
    expect(extras.length, 3);
    expect(extras.where((e) => e.note == '手续费').single.raw['excludeFromStats'],
        isNot(true));
    expect(extras.where((e) => e.note == '优惠').single.raw['excludeFromStats'],
        isNot(true));
  });

  testWidgets('换汇损益详情展示含费用明细而不溢出 390px', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final c = _c();
    final s = c.store!;
    final rec = s.addRecord({
      'type': 'transfer',
      'amount': 10000,
      'currency': 'HKD',
      'accountId': 'hsbc',
      'toAccountId': 'cmb',
      'toCurrency': 'CNY',
      'toAmount': 8500,
      'fee': 50,
      'discount': 20,
      'feeSide': 'to',
      'discountSide': 'to',
      'date': '2026-12-22T10:00',
    });
    final fx = s.records
        .where((r) => r.raw['fxPnl'] == true && r.companionOf == rec.id)
        .single;

    await tester.pumpWidget(MaterialApp(
      home: RecordDetailPage(
        controller: c,
        recordId: fx.id,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('含费用明细'), findsOneWidget);
    expect(find.textContaining('含费用净损益'), findsOneWidget);
    expect(tester.takeException(), isNull,
        reason: '详情页不应有 RenderFlex 溢出');
  });
}
