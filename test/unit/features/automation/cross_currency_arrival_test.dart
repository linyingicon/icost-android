import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Map<String, dynamic> _fixture() =>
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>;

double _sub(Store s, String id, String code) => s
    .accSubs(s.account(id)!)
    .firstWhere((x) => x.code == code)
    .balance
    .toDouble();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Store s;
  setUp(() {
    s = Store(IcostState.fromJson(_fixture()));
  });

  // 10000 HKD 折人民币的基准价值（fixture 汇率约 0.8512）
  double hkd10kBase() => s.convert(10000, 'HKD', 'CNY');

  test('报销跨币种全额到账：港币支出、人民币到账，差额记汇兑损失且不动原币', () {
    final cnyBefore = _sub(s, 'hsbc', 'CNY');
    final hkdBefore = _sub(s, 'hsbc', 'HKD');

    final e = s.addRecord({
      'type': 'expense',
      'amount': 10000,
      'currency': 'HKD',
      'catId': 'meal',
      'accountId': 'hsbc',
      'date': '2026-12-20T10:00',
    });
    s.setClaim(e.id, 'pending');

    // 10000 HKD 按汇率应折 9000 CNY，实际只到账 8800 CNY（银行点差/汇率损失）
    final ok = s.settleClaim(
      e.id,
      amount: 8000,
      accountId: 'hsbc',
      currency: 'CNY',
      full: true,
    );
    expect(ok, isTrue);

    // 人民币子账户按实际到账额增加；港币账户不再因报销到账变动
    expect(_sub(s, 'hsbc', 'CNY'), closeTo(cnyBefore + 8000, 0.01));
    expect(_sub(s, 'hsbc', 'HKD'), closeTo(hkdBefore - 10000, 0.01));

    final raw = e.raw;
    expect(raw['claimStatus'], 'done');
    expect(raw['claimArrivedAmount'], closeTo(10000, 0.01));
    expect('${raw['claimCurrency']}', 'CNY');

    // 报销收入本身是人民币 8800
    final incomes = s.records
        .where((r) => r.linkId == e.id && r.catId == 'claim')
        .toList();
    expect(incomes.length, 1);
    expect(incomes.first.currency, 'CNY');
    expect(incomes.first.amount, closeTo(8000, 0.01));

    // 汇兑损失 200 CNY：noBalance 从属账单，只计统计、不重复扣余额
    final fx = s.records
        .where((r) =>
            r.raw['fxPnl'] == true && r.companionOf == e.id)
        .toList();
    expect(fx.length, 1);
    expect(fx.first.type, 'expense');
    expect(fx.first.currency, 'CNY');
    expect(fx.first.amount, closeTo(hkd10kBase() - 8000, 0.01));
    expect(fx.first.raw['noBalance'], isTrue);
    expect(fx.first.raw['arrivalExtra'], isTrue);
  });

  test('收支延时到账跨币种：港币应付、人民币购汇支付，购汇更多记汇兑损失', () {
    final cnyBefore = _sub(s, 'hsbc', 'CNY');

    final e = s.addRecord({
      'type': 'expense',
      'amount': 10000,
      'currency': 'HKD',
      'catId': 'meal',
      'accountId': 'hsbc',
      'date': '2026-12-20T10:00',
      'pendingSettlement': true,
      'settlementExpectedAt': '2026-12-22',
      'settlementAccountId': 'hsbc',
      'settlementCurrency': 'HKD',
    });
    // 未到账前不扣余额
    expect(_sub(s, 'hsbc', 'CNY'), closeTo(cnyBefore, 0.01));

    // 实际用 9200 CNY 购汇结清 10000 HKD（基准价值 9000 CNY）→ 损失 200
    final ok = s.confirmSettlementArrival(
      e.id,
      amount: 9200,
      accountId: 'hsbc',
      currency: 'CNY',
      full: true,
    );
    expect(ok, isTrue);

    expect(_sub(s, 'hsbc', 'CNY'), closeTo(cnyBefore - 9200, 0.01));
    expect(e.raw['pendingSettlement'], isFalse);

    final fx = s.records
        .where((r) =>
            r.raw['fxPnl'] == true && r.companionOf == e.id)
        .toList();
    expect(fx.length, 1);
    expect(fx.first.type, 'expense');
    expect(fx.first.amount, closeTo(9200 - hkd10kBase(), 0.01));
    expect(fx.first.raw['noBalance'], isTrue);
  });

  test('转账跨币种：实际到账少于参考折算时生成换汇损失，且不重复影响余额', () {
    final hkdBefore = _sub(s, 'hsbc', 'HKD');
    final cnyBefore = _sub(s, 'cmb', 'CNY');

    final t = s.addRecord({
      'type': 'transfer',
      'amount': 10000,
      'currency': 'HKD',
      'accountId': 'hsbc',
      'toAccountId': 'cmb',
      'toCurrency': 'CNY',
      'toAmount': 8000,
      'date': '2026-12-22T10:00',
    });

    // 转出 HKD、到账 CNY 两条腿按实际金额变动
    expect(_sub(s, 'hsbc', 'HKD'), closeTo(hkdBefore - 10000, 0.01));
    expect(_sub(s, 'cmb', 'CNY'), closeTo(cnyBefore + 8000, 0.01));

    final fx = s.records
        .where((r) =>
            r.raw['fxPnl'] == true && r.companionOf == t.id)
        .toList();
    expect(fx.length, 1);
    expect(fx.first.type, 'expense');
    expect(fx.first.currency, 'CNY');
    expect(fx.first.amount, closeTo(hkd10kBase() - 8000, 0.01));
    expect(fx.first.raw['noBalance'], isTrue);
    expect(fx.first.raw['excludeFromBudget'], isTrue);

    // 汇兑账单不动任何账户余额（noBalance）
    expect(_sub(s, 'cmb', 'CNY'), closeTo(cnyBefore + 8000, 0.01));
  });

  test('转账含到账侧手续费时：手续费不重复生成汇兑损益', () {
    final t = s.addRecord({
      'type': 'transfer',
      'amount': 1000,
      'fee': 10,
      'feeSide': 'to',
      'currency': 'CNY',
      'accountId': 'cmb',
      'toAccountId': 'hsbc',
      'toCurrency': 'HKD',
      'date': '2026-12-22T10:00',
    });

    final fx = s.records
        .where(
            (r) => r.raw['fxPnl'] == true && r.companionOf == t.id)
        .toList();
    expect(fx, isEmpty,
        reason: '10 元是显式手续费，已由手续费账单计入，不应再算汇兑损失');
  });

  test('撤销报销到账会一并删除汇兑损益从属账单', () {
    final e = s.addRecord({
      'type': 'expense',
      'amount': 10000,
      'currency': 'HKD',
      'catId': 'meal',
      'accountId': 'hsbc',
      'date': '2026-12-20T10:00',
    });
    s.setClaim(e.id, 'pending');
    s.settleClaim(e.id,
        amount: 8000, accountId: 'hsbc', currency: 'CNY', full: true);
    expect(
        s.records.any((r) =>
            r.raw['fxPnl'] == true && r.companionOf == e.id),
        isTrue);

    expect(s.undoArrival(e.id, 'claim'), isTrue);
    expect(
        s.records.any((r) =>
            r.raw['fxPnl'] == true && r.companionOf == e.id),
        isFalse);
  });
}
