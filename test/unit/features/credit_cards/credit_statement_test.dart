import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Store _store() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  return Store(IcostState.fromJson(d));
}

Account _card(Store s,
        {int billDay = 5, int dueDay = 10, bool inPeriod = false}) =>
    s.addAccount({
      'name': '测试信用卡',
      'type': 'credit',
      'currency': 'CNY',
      'balance': 0,
      'limit': 10000,
      'billDay': billDay,
      'dueDay': dueDay,
      'billInPeriod': inPeriod,
    });

Account _fund(Store s) => s.addAccount({
      'name': '测试储蓄卡',
      'type': 'fund',
      'currency': 'CNY',
      'balance': 5000,
    });

void _spend(Store s, Account card, num amount, String date) {
  s.addRecord({
    'type': 'expense',
    'amount': amount,
    'currency': 'CNY',
    'catId': 'food',
    'accountId': card.id,
    'date': date,
    'note': '消费',
  });
}

void _repay(Store s, Account fund, Account card, num amount, String date) {
  s.addRecord({
    'type': 'transfer',
    'amount': amount,
    'currency': 'CNY',
    'accountId': fund.id,
    'toAccountId': card.id,
    'date': date,
    'note': '信用卡还款',
  });
}

void main() {
  final now = DateTime(2026, 12, 7);

  test('账单日 5 号：3 号还款后，6 号消费算未出账，不计入 10 号本期', () {
    final s = _store();
    final card = _card(s);
    final fund = _fund(s);
    _spend(s, card, 1000, '2026-11-10T12:00');
    _repay(s, fund, card, 1000, '2026-12-03T12:00');
    _spend(s, card, 200, '2026-12-06T12:00');

    final st = s.creditStatement(card, now: now)!;
    expect(st.statementDate, DateTime(2026, 12, 5));
    expect(st.dueDate, DateTime(2026, 12, 10));
    expect(st.amount, 0);
    expect(st.unbilled, 200);
    expect(st.totalDebt, 200);
    expect(st.periodStart, DateTime(2026, 11, 5));
    expect(st.periodEnd, DateTime(2026, 12, 4));
  });

  test('未还款时本期应还 1000，6 号消费 200 仍未出账', () {
    final s = _store();
    final card = _card(s);
    _spend(s, card, 1000, '2026-11-10T12:00');
    _spend(s, card, 200, '2026-12-06T12:00');

    final st = s.creditStatement(card, now: now)!;
    expect(st.amount, 1000);
    expect(st.unbilled, 200);
    expect(st.totalDebt, 1200);
  });

  test('部分还款 600 后本期应还 400', () {
    final s = _store();
    final card = _card(s);
    final fund = _fund(s);
    _spend(s, card, 1000, '2026-11-10T12:00');
    _repay(s, fund, card, 600, '2026-12-03T12:00');

    final st = s.creditStatement(card, now: now)!;
    expect(st.amount, 400);
    expect(st.unbilled, 0);
  });

  test('账单日当天消费：开关关时算下一期，开时算本期', () {
    final s1 = _store();
    final c1 = _card(s1);
    _spend(s1, c1, 100, '2026-11-10T12:00');
    _spend(s1, c1, 50, '2026-12-05T12:00');
    final off = s1.creditStatement(c1, now: now)!;
    expect(off.amount, 100);
    expect(off.unbilled, 50);

    final s2 = _store();
    final c2 = _card(s2, inPeriod: true);
    _spend(s2, c2, 100, '2026-11-10T12:00');
    _spend(s2, c2, 50, '2026-12-05T12:00');
    final on = s2.creditStatement(c2, now: now)!;
    expect(on.amount, 150);
    expect(on.unbilled, 0);
  });

  test('账单日 20 号、还款日 10 号：跨月还款日取次月 10 号', () {
    final s = _store();
    final card = _card(s, billDay: 20, dueDay: 10);
    _spend(s, card, 300, '2026-11-15T12:00');
    final st = s.creditStatement(card, now: now)!;
    expect(st.statementDate, DateTime(2026, 11, 20));
    expect(st.dueDate, DateTime(2026, 12, 10));
  });

  test('未设置账单日时不计算账期', () {
    final s = _store();
    final card = _card(s, billDay: 0);
    _spend(s, card, 100, '2026-12-06T12:00');
    expect(s.creditStatement(card, now: now), isNull);
  });

  test('转账已把账单日后的消费也还清（余额归零）：不再显示未出账', () {
    final s = _store();
    final card = _card(s);
    final fund = _fund(s);
    // 账单日后有 200 消费，本来属于「未出账」
    _spend(s, card, 1200, '2026-11-10T12:00');
    _spend(s, card, 200, '2026-12-06T12:00');
    // 但用户转账还了 1400，把本期 + 未出账全部还清，卡内余额已归零
    _repay(s, fund, card, 1400, '2026-12-03T12:00');

    expect(s.accTotalBase(card), 0, reason: '转账全额还清后卡内余额为 0');
    final st = s.creditStatement(card, now: now)!;
    expect(st.amount, 0);
    expect(st.unbilled, 0, reason: '已经没有欠款，就不能再对外显示「未出账 200」');
    expect(st.totalDebt, 0);
  });

  test('部分还款余额仍为负时，未出账按剩余欠款封顶', () {
    final s = _store();
    final card = _card(s);
    final fund = _fund(s);
    // 账单日后 500 消费，只还了 100，卡内还欠 200+500-100...用简单数：
    _spend(s, card, 1000, '2026-11-10T12:00');
    _spend(s, card, 200, '2026-12-06T12:00');
    _repay(s, fund, card, 100, '2026-12-03T12:00');

    // 余额 = -1100：本期应还 900，未出账 200
    final st = s.creditStatement(card, now: now)!;
    expect(st.amount, 900);
    expect(st.unbilled, 200);
    expect(st.totalDebt, 1100);
  });
}
