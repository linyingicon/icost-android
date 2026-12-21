import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

/// 按 CNY 读账户余额（hsbc 等多币种账户的 balance 是主币种 HKD）。
double cnyOf(Store s, String id) {
  final acc = s.account(id)!;
  try {
    return acc.subs.firstWhere((x) => x.code == 'CNY').balance.toDouble();
  } catch (_) {
    return acc.balance.toDouble();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('转账在途分批到不同卡：明细逐笔留痕、余额进各自卡、撤销逐批退回', () {
    final c = _c();
    final s = c.store!;
    final beforeHsbc = cnyOf(s, 'hsbc');
    final beforeAlipay = cnyOf(s, 'alipay');

    final t = s.addRecord({
      'type': 'transfer',
      'amount': 1000,
      'currency': 'CNY',
      'catId': 'transfer',
      'accountId': 'cmb',
      'toAccountId': 'hsbc',
      'toCurrency': 'CNY',
      'toAmount': 1000,
      'date': '2026-12-10T10:00',
      'pendingTransfer': true,
      'transferExpectedAt': '2026-12-20',
      'ledger': s.state.ledger,
    });

    // 第一批到汇丰 400，第二批改到支付宝 600
    expect(
        s.confirmTransferArrival(t.id, amount: 400, accountId: 'hsbc'), isTrue);
    expect(cnyOf(s, 'hsbc'), closeTo(beforeHsbc + 400, 0.001));
    expect(s.lastArrivalAccountId(t.id), 'hsbc');

    expect(s.confirmTransferArrival(t.id, amount: 600, accountId: 'alipay'),
        isTrue);
    expect(cnyOf(s, 'alipay'), closeTo(beforeAlipay + 600, 0.001));
    expect(t.raw['pendingTransfer'], false);

    final batches = Record(t.raw).arrivalBatches;
    expect(batches.length, 2);
    expect(batches[0]['amount'], closeTo(400, 0.001));
    expect(batches[0]['accountId'], 'hsbc');
    expect(batches[1]['amount'], closeTo(600, 0.001));
    expect(batches[1]['accountId'], 'alipay');
    expect(s.lastArrivalAccountId(t.id), 'alipay');

    // 撤销：400 退回汇丰、600 退回支付宝，各自的钱回各自的卡
    expect(s.undoArrival(t.id, 'transfer'), isTrue);
    expect(cnyOf(s, 'hsbc'), closeTo(beforeHsbc, 0.001));
    expect(cnyOf(s, 'alipay'), closeTo(beforeAlipay, 0.001));
    expect(Record(t.raw).arrivalBatches, isEmpty);
  });

  test('收支延迟到账分批到不同卡：明细逐笔留痕、余额进各自卡、撤销逐批退回', () {
    final c = _c();
    final s = c.store!;
    final beforeHsbc = cnyOf(s, 'hsbc');
    final beforeAlipay = cnyOf(s, 'alipay');

    final e = s.addRecord({
      'type': 'expense',
      'amount': 900,
      'currency': 'CNY',
      'catId': 'meal',
      'accountId': 'cmb',
      'date': '2026-12-11T10:00',
      'pendingSettlement': true,
      'settlementExpectedAt': '2026-12-20',
      'ledger': s.state.ledger,
    });

    // 第一批支出到汇丰 300，第二批改到支付宝 600（支出 = 扣余额）
    expect(s.confirmSettlementArrival(e.id, amount: 300, accountId: 'hsbc'),
        isTrue);
    expect(cnyOf(s, 'hsbc'), closeTo(beforeHsbc - 300, 0.001));
    expect(s.lastArrivalAccountId(e.id), 'hsbc');

    expect(s.confirmSettlementArrival(e.id, amount: 600, accountId: 'alipay'),
        isTrue);
    expect(cnyOf(s, 'alipay'), closeTo(beforeAlipay - 600, 0.001));
    expect(e.raw['pendingSettlement'], false);
    expect('${e.raw['accountId']}', 'alipay');

    final batches = Record(e.raw).arrivalBatches;
    expect(batches.length, 2);
    expect(batches[0]['accountId'], 'hsbc');
    expect(batches[1]['accountId'], 'alipay');

    // 撤销：300 加回汇丰、600 加回支付宝
    expect(s.undoArrival(e.id, 'settlement'), isTrue);
    expect(cnyOf(s, 'hsbc'), closeTo(beforeHsbc, 0.001));
    expect(cnyOf(s, 'alipay'), closeTo(beforeAlipay, 0.001));
    expect(Record(e.raw).arrivalBatches, isEmpty);
  });

  test('报销分批到不同卡：明细逐笔留痕，撤销后清空', () {
    final c = _c();
    final s = c.store!;
    final e = s.addRecord({
      'type': 'expense',
      'amount': 500,
      'currency': 'CNY',
      'catId': 'meal',
      'accountId': 'cmb',
      'date': '2026-12-12T10:00',
      'ledger': s.state.ledger,
    });
    s.setClaim(e.id, 'pending');
    expect(s.settleClaim(e.id, amount: 200, accountId: 'alipay'), isTrue);
    expect(s.settleClaim(e.id, amount: 300, accountId: 'cmb'), isTrue);

    final batches = Record(e.raw).arrivalBatches;
    expect(batches.length, 2);
    expect(batches[0]['accountId'], 'alipay');
    expect(batches[1]['accountId'], 'cmb');
    expect(s.lastArrivalAccountId(e.id), 'cmb');

    expect(s.undoArrival(e.id, 'claim'), isTrue);
    expect(Record(e.raw).arrivalBatches, isEmpty);
  });
}
