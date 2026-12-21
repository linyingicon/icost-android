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
  testWidgets('记账页填写优惠 10 / 手续费 2：余额 −92，支出 102、收入 10', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _c();
    final s = c.store!;
    final acc = s.account('alipay')!;
    final before = s.accTotalIn(acc, s.accMain(acc));

    await tester.pumpWidget(MaterialApp(
      home: EditorPage(
        controller: c,
        defaultMonth: nowMonth(),
        preset: {'accountId': acc.id, 'amount': 100, 'catId': 'food'},
      ),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 优惠与手续费合并入口：优惠 10
    await tester.tap(find.text('优惠/手续费'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    final sheet = find.byType(BottomSheet).last;
    final fields = find.descendant(of: sheet, matching: find.byType(TextField));
    await tester.tap(fields.at(0));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    var pad = find.byType(BottomSheet).last;
    await tester.tap(find.descendant(of: pad, matching: find.text('1')).first);
    await tester.tap(find.descendant(of: pad, matching: find.text('0')).first);
    await tester.pump();
    await tester.tap(find.descendant(of: pad, matching: find.text('保存')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 手续费 2
    await tester.tap(fields.at(1));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    pad = find.byType(BottomSheet).last;
    await tester.tap(find.descendant(of: pad, matching: find.text('2')).first);
    await tester.pump();
    await tester.tap(find.descendant(of: pad, matching: find.text('保存')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 确认合并弹层
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 保存这一笔
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final month = nowMonth();
    final recs = s.recordsForMonth(month);
    final mainRec =
        recs.firstWhere((r) => r.type == 'expense' && r.amount == 100);
    final extras =
        s.state.records.where((r) => r.companionOf == mainRec.id).toList();
    expect(extras.length, 2, reason: '优惠和手续费应各生成一条独立账单');
    final feeRec = extras.firstWhere((e) => e.note == '手续费');
    final discountRec = extras.firstWhere((e) => e.note == '优惠');
    expect(feeRec.type, 'expense');
    expect(feeRec.amount, 2);
    expect(discountRec.type, 'income');
    expect(discountRec.amount, 10);

    // 余额：100 + 手续费 2 - 优惠 10
    expect(s.accTotalIn(acc, s.accMain(acc)), closeTo(before - 92, 0.001));

    final sum = s.summary(s.statRecords(recs));
    expect(sum.expense, greaterThanOrEqualTo(102));
    expect(sum.income, greaterThanOrEqualTo(10));
  });
}
