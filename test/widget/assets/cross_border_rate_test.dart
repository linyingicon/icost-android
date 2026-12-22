import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/widgets/forms/keypad.dart';
import 'package:youshu_app/features/records/presentation/pages/record_detail_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Map<String, dynamic> _input() => <String, dynamic>{
      'type': 'transfer',
      'amount': 10000,
      'currency': 'CNY',
      'catId': 'other',
      'accountId': 'cmb',
      'toAccountId': 'hsbc',
      'toCurrency': 'HKD',
      'note': '内地转香港',
      'date': '2026-12-09T10:00',
      'tagIds': <String>[],
    };

Future<void> _open(WidgetTester t, Widget page) async {
  await t.pumpWidget(MaterialApp(home: page));
  await t.pumpAndSettle(const Duration(milliseconds: 250));
}

void main() {
  test('内地卡转香港卡：保存到账金额并按实际到账反推汇率', () {
    final s = _c().store!;
    final r = s.addRecord({..._input(), 'toAmount': 10800});
    expect(r.raw['xborder'], true);
    expect(r.toAmount!.toDouble(), closeTo(10800, 0.01));
    expect(r.raw['xborderRate'], closeTo(1.08, 1e-6));
    expect(r.raw['xborderRefRate'], greaterThan(0));
    expect(s.crossBorderRateOf(r), closeTo(1.08, 1e-6));
    expect(r.raw['xborder'], true);

    // 改到账金额后汇率跟着更新
    s.updateRecord(r.id, {
      ..._input(),
      'toAmount': 10900,
      'extra': <String, dynamic>{'toAmountManual': true},
    });
    final updated = s.state.records.firstWhere((x) => x.id == r.id);
    expect(updated.toAmountManual, isTrue);
    expect(s.crossBorderRateOf(updated), closeTo(1.09, 1e-6));
  });

  test('新账本缺少跨境标签时自动创建并给去程转账打标', () {
    final s = _c().store!;
    final tags = s.state.raw['tags'] as List;
    tags.removeWhere((e) => e is Map && e['name'] == '跨境支付通');

    final r = s.addRecord(_input());
    final tag = s.state.tags.where((t) => t.name == '跨境支付通').toList();

    expect(tag, hasLength(1));
    expect(r.tagIds, contains(tag.single.id));
  });

  test('老记录没有落汇率字段时按到账金额实时计算', () {
    final s = _c().store!;
    final r = Record({
      ..._input(),
      'id': 'legacy-xborder',
      'toAmount': 10750,
      'toAmountManual': true,
      'xborder': true,
    });
    expect(s.crossBorderRateOf(r), closeTo(1.075, 1e-6));
  });

  testWidgets('账单详情显示跨境支付通到账金额与实际汇率，可直接改到账金额', (t) async {
    t.view.physicalSize = const Size(800, 1200);
    t.view.devicePixelRatio = 1.0;
    addTearDown(() => t.view.reset());
    final c = _c();
    final r = c.store!.addRecord({..._input(), 'toAmount': 10800});
    c.commit();
    await _open(t, RecordDetailPage(controller: c, recordId: r.id));

    expect(find.text('跨境转账'), findsOneWidget);
    expect(find.text('到账金额'), findsOneWidget);
    expect(find.text('实际汇率'), findsOneWidget);
    expect(find.text('1 CNY = 1.0800 HKD'), findsOneWidget);

    await t.ensureVisible(find.text('到账金额'));
    await t.tap(find.text('到账金额'));
    await t.pumpAndSettle(const Duration(milliseconds: 250));
    final pad = find.byType(Keypad).last;
    for (final k in ['1', '0', '9', '0', '0']) {
      await t.tap(find.descendant(of: pad, matching: find.text(k)));
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.tap(find.descendant(of: pad, matching: find.text('保存')));
    await t.pumpAndSettle(const Duration(milliseconds: 250));

    expect(find.text('1 CNY = 1.0900 HKD'), findsOneWidget);
    final updated = c.store!.state.records.firstWhere((x) => x.id == r.id);
    expect(updated.toAmount!.toDouble(), closeTo(10900, 0.01));
  });

  testWidgets('记账页手动填到账金额后显示到账金额且不展示汇率行', (t) async {
    final c = _c();
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1.0;
    addTearDown(() => t.view.reset());
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: ElevatedButton(
              child: const Text('GO'),
              onPressed: () => Navigator.of(ctx).push(MaterialPageRoute(
                builder: (_) => EditorPage(
                  controller: c,
                  defaultMonth: '2026-12',
                  preset: {
                    'type': 'transfer',
                    'accountId': 'cmb',
                    'toAccountId': 'hsbc',
                  },
                ),
              )),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.text('GO'));
    await t.pumpAndSettle(const Duration(milliseconds: 250));
    final pad = find.byType(Keypad).first;
    for (final k in ['1', '0', '0', '0', '0']) {
      await t.tap(find.descendant(of: pad, matching: find.text(k)));
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.tap(find.text('到账'));
    await t.pumpAndSettle(const Duration(milliseconds: 250));
    final sheetPad = find.byType(Keypad).last;
    for (final k in ['1', '0', '8', '0', '0']) {
      await t.tap(find.descendant(of: sheetPad, matching: find.text(k)));
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.tap(find.descendant(of: sheetPad, matching: find.text('保存')));
    await t.pumpAndSettle(const Duration(milliseconds: 250));

    expect(find.text('跨境支付通'), findsWidgets);
    expect(find.textContaining('10,800.00'), findsWidgets);
    expect(find.text('恢复按汇率'), findsNothing);
    expect(find.text('实际汇率'), findsNothing);
    expect(find.text('参考汇率'), findsNothing);
  });
}
