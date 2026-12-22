import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/records/presentation/pages/record_detail_page.dart';

/// 回归：历史账单漏写 id 时，列表点进来仍应打开详情，
/// 而不是显示「账单不存在」。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AppController buildController() {
    final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
        as Map<String, dynamic>;
    final c = AppController();
    c.replaceState(IcostState.fromJson(d));
    return c;
  }

  testWidgets('缺 id 的账单带上初始记录也能打开详情', (tester) async {
    final c = buildController();
    final raw = <String, dynamic>{
      'type': 'expense',
      'amount': 27.09,
      'currency': 'HKD',
      'catId': 'other',
      'note': '历史优惠单',
      'date': '2026-12-22T16:33',
      'ledger': c.store!.state.ledger,
    };
    final r = Record(raw);

    await tester.pumpWidget(MaterialApp(
      home: RecordDetailPage(
        controller: c,
        recordId: r.id,
        initialRecord: r,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('账单不存在'), findsNothing);
    expect(find.text('账单详情'), findsWidgets);
    expect(find.text('历史优惠单'), findsWidgets);
  });

  testWidgets('索引查不到但原始列表里存在的 id 仍可打开详情', (tester) async {
    final c = buildController();
    final s = c.store!;
    final raw = <String, dynamic>{
      'id': 'legacy_detail_row',
      'type': 'expense',
      'amount': 8.8,
      'currency': 'CNY',
      'catId': 'other',
      'note': '索引外的老账单',
      'date': '2026-12-22T14:00',
      'ledger': s.state.ledger,
    };
    (s.state.raw['records'] as List).add(raw);

    await tester.pumpWidget(MaterialApp(
      home: RecordDetailPage(controller: c, recordId: 'legacy_detail_row'),
    ));
    await tester.pumpAndSettle();

    expect(find.text('账单不存在'), findsNothing);
    expect(find.text('索引外的老账单'), findsWidgets);
  });
}
