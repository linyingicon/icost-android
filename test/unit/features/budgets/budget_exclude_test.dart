import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Map<String, dynamic> _input(Record r, {required bool excludeBudget}) =>
    <String, dynamic>{
      'type': r.type,
      'amount': r.amount,
      'currency': r.currency,
      'catId': r.catId,
      'accountId': r.accountId,
      'note': r.note,
      'date': r.date,
      'fee': r.fee,
      'discount': r.discount,
      'tagIds': r.tagIds,
      'ledger': r.ledger,
      'excludeFromStats': r.excludeFromStats,
      'excludeFromBudget': excludeBudget,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const month = '2026-12';

  test('勾选不计预算后，月度预算已用（剩余预算）立即排除这笔支出', () {
    final s = _c().store!;
    s.setBudgetMonthly(1000);
    final budgetBefore = s.monthBudgetSpend(month);

    final r = s.addRecord({
      'type': 'expense',
      'amount': 300,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'cmb',
      'note': '预算测试',
      'date': '2026-12-05T10:00',
      'excludeFromBudget': false,
    });

    expect(s.monthBudgetSpend(month), closeTo(budgetBefore + 300, 1e-9));

    s.updateRecord(r.id, _input(r, excludeBudget: true));
    expect(s.monthBudgetSpend(month), closeTo(budgetBefore, 1e-9));
  });

  test('到账附加手续费跟随主单的不计预算标记', () {
    final s = _c().store!;
    final id = s.addRecord({
      'type': 'expense',
      'amount': 200,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'cmb',
      'note': '待到账',
      'date': '2026-12-03T10:00',
      'pendingSettlement': true,
      'settlementExpectedAt': '2026-12-20',
    }).id;
    s.confirmSettlementArrival(id, amount: null, accountId: 'cmb');
    s.addArrivalExtras(id, accountId: 'cmb', fee: 10);

    final withFee = s.monthBudgetSpend(month);
    final main = s.state.records.firstWhere((r) => r.id == id);
    s.updateRecord(id, _input(main, excludeBudget: true));

    final extras = s.state.records
        .where((r) => r.companionOf == id && r.raw['arrivalExtra'] == true)
        .toList();
    expect(extras, isNotEmpty);
    expect(extras.every((r) => r.excludeFromBudget), isTrue,
        reason: '到账附加账单应继承主单的不计预算标记');
    expect(s.monthBudgetSpend(month), closeTo(withFee - 210, 1e-9),
        reason: '主单 200 + 手续费 10 都应从预算口径移除');
  });
}
