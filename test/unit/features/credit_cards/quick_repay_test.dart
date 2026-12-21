import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/credit_cards/presentation/widgets/quick_repay.dart';

Store _store() => Store(IcostState.fromJson(
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>));

void main() {
  test('内地信用卡只能用内地储蓄卡还款', () {
    final s = _store();
    (s.state.raw['accounts'] as List).add(<String, dynamic>{
      'id': 'ccb',
      'name': '建设银行信用卡',
      'type': 'credit',
      'currency': 'CNY',
      'balance': -1000,
      'subs': [
        {'code': 'CNY', 'balance': -1000}
      ],
    });
    final ids = repayAccountCandidates(s, s.account('ccb')!, 'CNY')
        .map((a) => a.id)
        .toList();
    expect(ids, containsAll(['cmb', 'alipay']));
    expect(ids, isNot(contains('hsbc')), reason: '香港储蓄卡不能还内地信用卡');
    expect(ids, isNot(contains('pulse')), reason: '信用卡不能给信用卡还款');
    expect(ids, isNot(contains('hiddenacc')), reason: '隐藏账户不参与');
  });

  test('香港信用卡只能用香港对应币种的储蓄卡还款', () {
    final s = _store();
    final card = s.account('pulse')!;
    expect(repayAccountCandidates(s, card, 'HKD').map((a) => a.id), ['hsbc']);
    expect(repayAccountCandidates(s, card, 'CNY').map((a) => a.id), ['hsbc'],
        reason: '香港卡有人民币账户时可用香港人民币储蓄卡');
    expect(repayAccountCandidates(s, card, 'USD'), isEmpty,
        reason: '没有香港美元储蓄卡');
  });
}
