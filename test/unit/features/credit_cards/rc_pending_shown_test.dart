import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Map<String, dynamic> _fixture() =>
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>;

AppController _c() {
  final c = AppController();
  c.replaceState(IcostState.fromJson(_fixture()));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Record creditOf(AppController c, String srcId) => c.store!.state.records
      .firstWhere((r) => '${r.raw['rcCreditOf'] ?? ''}' == srcId);

  test('部分到账：外面流水显示已入账的积分，未入账的从预计到账查看', () {
    final c = _c();
    final s = c.store!;
    final r = <String, dynamic>{
      'id': 'rc_partial',
      'type': 'expense',
      'amount': 4940,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'pulse',
      'note': '消费',
      'date': '2026-12-07T22:37',
      'rcAccountId': 'rc',
      'rcPoints': 297,
      'rcStatus': 'pending',
      'rcSubCurrency': 'CNY',
      'tagIds': <String>[],
      'ledger': s.state.ledger,
    };
    (s.state.raw['records'] as List).insert(0, r);
    s.relinkLegacyRcCreditRecords();

    expect(s.postRcPointsNow('rc_partial', points: 215), isTrue);
    final credit = creditOf(c, 'rc_partial');
    // 登记过入账就转为「RC 积分入账」并在外面显示已到账金额（215）
    expect(credit.raw['rcPendingRecord'], isFalse);
    expect(credit.note, 'RC 积分入账');
    expect(credit.amount, closeTo(215, 1e-9));
    expect(credit.raw['rcExpectedPoints'], closeTo(297, 1e-9));
    expect(credit.raw['rcArrivedShown'], closeTo(215, 1e-9));
  });

  test('全额到账：流水转为积分入账并显示已入账积分', () {
    final c = _c();
    final s = c.store!;
    final r = <String, dynamic>{
      'id': 'rc_full',
      'type': 'expense',
      'amount': 3963.91,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'pulse',
      'note': '消费',
      'date': '2026-12-09T12:53',
      'rcAccountId': 'rc',
      'rcPoints': 175,
      'rcStatus': 'pending',
      'rcSubCurrency': 'CNY',
      'tagIds': <String>[],
      'ledger': s.state.ledger,
    };
    (s.state.raw['records'] as List).insert(0, r);
    s.relinkLegacyRcCreditRecords();

    expect(s.postRcPointsNow('rc_full', points: 174), isTrue);
    expect(creditOf(c, 'rc_full').amount, closeTo(174, 1e-9));

    expect(s.postRcPointsNow('rc_full', points: 1), isTrue);
    final credit = creditOf(c, 'rc_full');
    expect(credit.raw['rcPendingRecord'], isFalse);
    expect(credit.amount, closeTo(175, 1e-9));
  });

  test('样例数据默认账户已更名为 Reward+', () {
    final c = _c();
    expect(c.state!.accounts.any((a) => a.name == 'Reward+'), isTrue);
    expect(c.state!.accounts.any((a) => a.name == '汇丰 Rewards'), isFalse);
  });
}
