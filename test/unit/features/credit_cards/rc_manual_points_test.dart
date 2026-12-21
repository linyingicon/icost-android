import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Map<String, dynamic> _fixture() =>
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  late Store store;

  setUp(() {
    store = Store(IcostState.fromJson(_fixture()));
  });

  Record seedManual({
    required String id,
    required String note,
    required num points,
    String type = 'income',
    String accountId = 'rc',
    Map<String, dynamic> extra = const {},
  }) {
    final raw = <String, dynamic>{
      'id': id,
      'type': type,
      'amount': points,
      'currency': 'CNY',
      'catId': '',
      'accountId': accountId,
      'note': note,
      'date': '2026-11-01T10:00',
      'rcAccountId': 'rc',
      'rcPoints': points,
      'rcStatus': 'pending',
      'rcSubCurrency': 'CNY',
      'tagIds': <String>[],
      'ledger': store.state.ledger,
      ...extra,
    };
    (store.state.raw['records'] as List).insert(0, raw);
    return Record(raw);
  }

  test('账户创建的初始积分：默认已入账，不进待到账', () {
    final r = seedManual(id: 'rc_open', note: '账户创建', points: 148);
    expect(isManualRcPoints(r.raw), isTrue);
    // 待到账列表里不出现
    expect(
        store.pendingRcPoints().map((x) => x.id), isNot(contains('rc_open')));
    // 已到账口径按全额
    expect(rcSettledPoints(r.raw), closeTo(148, 1e-9));
  });

  test('手动录入的积分（收入型挂到积分账户）：默认已入账，不进待到账', () {
    final r = seedManual(
      id: 'rc_manual',
      note: '手工补录积分',
      points: 66,
      extra: {'rcManual': true},
    );
    expect(isManualRcPoints(r.raw), isTrue);
    expect(
        store.pendingRcPoints().map((x) => x.id), isNot(contains('rc_manual')));
    expect(rcSettledPoints(r.raw), closeTo(66, 1e-9));
  });

  test('非支出类型的积分（无显式标记）也视为手动，默认已入账', () {
    final r = seedManual(id: 'rc_income', note: '转入积分', points: 30);
    expect(r.type, 'income');
    expect(isManualRcPoints(r.raw), isTrue);
    expect(
        store.pendingRcPoints().map((x) => x.id), isNot(contains('rc_income')));
  });

  test('消费自动积分：仍进待到账，未到账口径为 0', () {
    final raw = <String, dynamic>{
      'id': 'rc_spend',
      'type': 'expense',
      'amount': 4915,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'pulse',
      'note': '餐饮',
      'date': '2026-11-27T19:00',
      'rcAccountId': 'rc',
      'rcPoints': 100,
      'rcStatus': 'pending',
      'rcSubCurrency': 'CNY',
      'tagIds': <String>[],
      'ledger': store.state.ledger,
    };
    (store.state.raw['records'] as List).insert(0, raw);
    final r = Record(raw);
    expect(isManualRcPoints(r.raw), isFalse);
    expect(store.pendingRcPoints().map((x) => x.id), contains('rc_spend'));
    expect(rcSettledPoints(r.raw), closeTo(0, 1e-9));
  });

  test('重算待到账积分不会清掉手动积分的字段', () {
    seedManual(id: 'rc_open2', note: '账户创建', points: 99);
    store.recomputePendingRcPoints();
    final after = store.state.records.firstWhere((x) => x.id == 'rc_open2');
    expect(after.raw['rcAccountId'], 'rc');
    expect(after.raw['rcPoints'], closeTo(99, 1e-9));
    expect(isManualRcPoints(after.raw), isTrue);
  });

  test('规则规范化后手动积分仍默认已入账且不重复计余额', () {
    final rc = store.account('rc')!;
    final beforeBalance = rc.balance;
    // 账户创建流水本身是 income +148，余额应与其一致；规范化不应重复加余额。
    seedManual(id: 'rc_open3', note: '账户创建', points: 148);
    // 该流水的 income 金额也会进余额口径，手动把余额补到期望值以模拟真实初始状态
    final expected = store.rcExpectedBalance(rc);
    final subs = store.accSubs(rc);
    if (subs.isNotEmpty) {
      subs.first.balance = (expected[subs.first.code] ?? 0).toDouble();
    }
    store.normalizeRulesToCurrent();
    expect(store.rcBalanceGap(rc).abs() < 0.01, isTrue,
        reason: '规范化不应让手动积分造成余额虚高');
    expect(beforeBalance, isNotNull);
  });

  test('积分总览：手动积分计入已到账、预计到账为 0', () {
    seedManual(id: 'rc_open4', note: '账户创建', points: 148);
    seedManual(
        id: 'rc_manual2', note: '补录', points: 52, extra: {'rcManual': true});

    num arrived = 0, pending = 0;
    for (final r in store.state.records) {
      if ('${r.raw['rcAccountId'] ?? ''}' != 'rc') continue;
      if (r.raw['rcCreditRecord'] == true) continue;
      final pts = r.rcPostPoints;
      if (pts <= 0) continue;
      final a = rcSettledPoints(r.raw);
      arrived += a;
      pending += (pts - a).clamp(0, double.infinity);
    }
    expect(arrived, greaterThanOrEqualTo(200));
    // 这两笔都不产生待到账
    expect(store.pendingRcPoints().map((x) => x.id),
        isNot(contains(anyOf('rc_open4', 'rc_manual2'))));
    expect(pending, closeTo(0, 1e-9));
  });
}
