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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('报销登记到账时可指定另一个账户，并支持分批', () {
    final c = _c();
    final s = c.store!;
    final e = s.addRecord({
      'type': 'expense',
      'amount': 500,
      'currency': 'CNY',
      'catId': 'meal',
      'accountId': 'cmb',
      'date': '2026-12-04T10:00',
    });
    s.setClaim(e.id, 'pending');
    final beforeAli = s.account('alipay')!.balance;

    // 先到支付宝 200，再到招商 300
    expect(s.settleClaim(e.id, amount: 200, accountId: 'alipay'), isTrue);
    expect(s.account('alipay')!.balance, closeTo(beforeAli + 200, 0.001));
    expect('${e.raw['claimAccountId']}', 'alipay');
    expect(e.raw['claimStatus'], 'pending');

    expect(s.settleClaim(e.id, amount: 300, accountId: 'cmb'), isTrue);
    expect(e.raw['claimStatus'], 'done');
    expect(e.raw['claimArrivedAmount'], closeTo(500, 0.001));
    expect('${e.raw['claimAccountId']}', 'cmb');
  });

  test('退款登记到账时可指定另一个账户', () {
    final c = _c();
    final s = c.store!;
    final e = s.addRecord({
      'type': 'expense',
      'amount': 300,
      'currency': 'CNY',
      'catId': 'meal',
      'accountId': 'cmb',
      'date': '2026-12-04T10:00',
    });
    final beforeAli = s.account('alipay')!.balance;

    final refund = s.settleRefund(e.id, amount: 100, accountId: 'alipay');
    expect(refund, isNotNull);
    expect(s.account('alipay')!.balance, closeTo(beforeAli + 100, 0.001));
    expect(e.raw['refundArrivedAmount'], closeTo(100, 0.001));
  });
}
