import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/records/presentation/pages/record_detail_page.dart';

AppController _controller() {
  final d = jsonDecode(File('test/fixtures/state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  testWidgets('待到账操作已融进账单详情：登记到账 + 取消待到账', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _controller();
    final s = c.store!;
    final ledger = s.state.ledger;

    var seq = 0;
    Map<String, dynamic> addRaw(Map<String, dynamic> extra) {
      final row = <String, dynamic>{
        'id': 'arrival_test_${seq++}',
        'type': 'expense',
        'amount': 100.0,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'cmb',
        'note': '',
        'date': '2026-12-01T12:00',
        'photo': null,
        'fee': 0,
        'discount': 0,
        'tagIds': <String>[],
        'ledger': ledger,
        'excludeFromStats': false,
        'excludeFromBudget': false,
        ...extra,
      };
      (s.state.raw['records'] as List).insert(0, row);
      return row;
    }

    final refund = addRaw({
      'note': '待退款',
      'refundStatus': 'pending',
      'refundExpectedAt': '2026-12-20',
    });
    final claim = addRaw({
      'note': '待报销',
      'amount': 120,
      'claimStatus': 'pending',
      'claimExpectedAt': '2026-12-22',
      'claimAccountId': 'cmb',
    });
    final transfer = addRaw({
      'type': 'transfer',
      'note': '在途转账',
      'amount': 200,
      'toAccountId': 'hsbc',
      'toCurrency': 'HKD',
      'toAmount': 200,
      'pendingTransfer': true,
      'transferExpectedAt': '2026-12-25',
      'excludeFromStats': true,
      'excludeFromBudget': true,
    });
    final settlement = addRaw({
      'note': '待入账支出',
      'amount': 150,
      'pendingSettlement': true,
      'settlementExpectedAt': '2026-12-26',
    });
    c.commit();

    for (final row in [refund, claim, transfer, settlement]) {
      await tester.pumpWidget(MaterialApp(
        home: RecordDetailPage(controller: c, recordId: '${row['id']}'),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 250));
      expect(find.text('登记到账'), findsWidgets,
          reason: '${row['note']} 应在账单详情里直接登记到账');
    }

    // 转账不支持「取消待到账」，其余三类支持
    for (final row in [refund, claim, settlement]) {
      await tester.pumpWidget(MaterialApp(
        home: RecordDetailPage(controller: c, recordId: '${row['id']}'),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 250));
      expect(find.text('取消待到账'), findsWidgets,
          reason: '${row['note']} 应在账单详情里取消待到账');
    }
  });

  test('账单详情的部分到账登记仍走原有 store 能力', () {
    final s = _controller().store!;
    final rec = s.addRecord({
      'type': 'expense',
      'amount': 200,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'cmb',
      'note': '部分退款',
      'date': '2026-12-01T12:00',
      'refundStatus': 'pending',
      'refundExpectedAt': '2026-12-20',
      'tagIds': <String>[],
      'ledger': s.state.ledger,
    });
    expect(s.settleRefund(rec.id, amount: 50, accountId: 'cmb'), isNotNull);
    expect(rec.raw['refundArrivedAmount'], 50);
    expect(rec.refunded, isFalse);
    expect(s.settleRefund(rec.id, amount: 150, accountId: 'cmb'), isNotNull);
    expect(rec.refunded, isTrue);
  });
}
