import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';
import 'package:youshu_app/shared/widgets/lists/swipe_actions.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('右滑复制 Pulse 消费：两笔 RC 流水各自独立，改金额只重算对应那笔', (t) async {
    t.view.physicalSize = const Size(800, 1400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(() => t.view.reset());
    final c = _c();
    final s = c.store!;
    final old = s.addRecord({
      'type': 'expense',
      'amount': 2000,
      'currency': 'HKD',
      'catId': 'food',
      'accountId': 'pulse',
      'note': 'pulse 消费',
      'date': '2026-12-09T12:00',
      'tagIds': <String>[],
    });
    c.commit();
    await t.pumpWidget(MaterialApp(home: BillsPage(controller: c)));
    await t.pumpAndSettle(const Duration(milliseconds: 300));

    final row = find.ancestor(
        of: find.text('pulse 消费'), matching: find.byType(SwipeActions));
    final sw = t.widget<SwipeActions>(row.first);
    sw.leftActions.first.onTap();
    await t.pumpAndSettle(const Duration(milliseconds: 200));

    // 复制单与原单各有一条 RC 流水，rcCreditOf 指向各自源单
    final displays =
        s.state.records.where((r) => r.raw['rcCreditRecord'] == true).toList();
    expect(displays.length, 2);
    final sources = s.state.records.where((r) => r.note == 'pulse 消费').toList();
    expect(sources.length, 2);
    for (final src in sources) {
      expect(displays.where((d) => d.raw['rcCreditOf'] == src.id).length, 1,
          reason: '源单 ${src.id} 应有且仅有一条自己的 RC 流水');
    }

    final copy = sources.firstWhere((r) => r.id != old.id);
    // 改复制单金额：只有复制单的积分与流水变化，原单保持原值
    final oldPts = old.rcPoints;
    s.updateRecord(copy.id, {
      'type': copy.type,
      'amount': 4000,
      'currency': copy.currency,
      'catId': copy.catId,
      'accountId': copy.accountId,
      'note': copy.note,
      'date': copy.date,
      'fee': 0,
      'discount': 0,
      'tagIds': copy.tagIds,
      'ledger': copy.ledger,
      'channel': null,
      'excludeFromStats': false,
      'excludeFromBudget': false,
      'extra': {'autoArrive': false},
    });
    final oldAfter = s.state.records.firstWhere((r) => r.id == old.id);
    final copyAfter = s.state.records.firstWhere((r) => r.id == copy.id);
    expect(oldAfter.rcPoints, closeTo(oldPts, 0.01));
    expect(copyAfter.rcPoints, closeTo(oldPts * 2, 0.01));

    final afterDisplays =
        s.state.records.where((r) => r.raw['rcCreditRecord'] == true).toList();
    expect(
        afterDisplays
            .firstWhere((d) => d.raw['rcCreditOf'] == old.id)
            .amount
            .toDouble(),
        closeTo(oldPts, 0.01));
    expect(
        afterDisplays
            .firstWhere((d) => d.raw['rcCreditOf'] == copy.id)
            .amount
            .toDouble(),
        closeTo(oldPts * 2, 0.01),
        reason: '改金额后 RC 流水应匹配新的积分');
  });
}
