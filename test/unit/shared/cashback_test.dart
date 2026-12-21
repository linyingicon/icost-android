import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Store _store() => Store(IcostState.fromJson(
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('香港储蓄卡消费返现', () {
    test('汇丰香港储蓄卡按 0.4% 自动计算', () {
      final s = _store();
      final r = s.addRecord({
        'type': 'expense',
        'amount': 250,
        'currency': 'HKD',
        'accountId': 'hsbc',
        'catId': 'food',
        'date': '2026-12-01T10:00',
      });
      expect(r.cashbackBank, 'hsbc');
      expect(r.cashbackRate, 0.004);
      expect(r.cashbackAmount, 1);
      expect(r.raw['cashbackStatus'], 'pending');
    });

    test('中银香港按整数金额的 0.5% 计算', () {
      final s = _store();
      final acc = s.addAccount({
        'name': '中银香港储蓄卡',
        'type': 'fund',
        'currency': 'HKD',
        'balance': 0,
        'region': 'hk',
      });
      final r = s.addRecord({
        'type': 'expense',
        'amount': 100.9,
        'currency': 'HKD',
        'accountId': acc.id,
        'catId': 'food',
        'date': '2026-12-01T10:00',
      });
      expect(r.cashbackBank, 'boc');
      expect(r.cashbackRate, 0.005);
      expect(r.cashbackAmount, 0.5, reason: '按 100 的整数部分计算');
    });

    test('中银人民币消费按 0.8%（含人民币推广加码）', () {
      final s = _store();
      final acc = s.addAccount({
        'name': '中银香港储蓄卡',
        'type': 'fund',
        'currency': 'CNY',
        'balance': 0,
        'region': 'hk',
      });
      final r = s.addRecord({
        'type': 'expense',
        'amount': 100.9,
        'currency': 'CNY',
        'accountId': acc.id,
        'catId': 'food',
        'date': '2026-12-01T10:00',
      });
      expect(r.cashbackBank, 'boc');
      expect(r.cashbackRate, 0.008);
      expect(r.cashbackAmount, 0.8, reason: '100 × 0.8%');
    });

    test('汇丰人民币消费仍按 0.4%', () {
      final s = _store();
      final r = s.addRecord({
        'type': 'expense',
        'amount': 250,
        'currency': 'CNY',
        'accountId': 'hsbc',
        'catId': 'food',
        'date': '2026-12-01T10:00',
      });
      expect(r.cashbackRate, 0.004);
      expect(r.cashbackAmount, 1);
    });

    test('信用卡、转账、内地上岸账户不计算返现', () {
      final s = _store();
      final credit = s.addRecord({
        'type': 'expense',
        'amount': 250,
        'currency': 'HKD',
        'accountId': 'pulse',
        'catId': 'food',
        'date': '2026-12-01T10:00',
      });
      expect(credit.cashbackAmount, 0);
      final transfer = s.addRecord({
        'type': 'transfer',
        'amount': 250,
        'currency': 'HKD',
        'accountId': 'hsbc',
        'toAccountId': 'cmb',
        'date': '2026-12-01T10:00',
      });
      expect(transfer.cashbackAmount, 0);
      final mainland = s.addRecord({
        'type': 'expense',
        'amount': 250,
        'currency': 'CNY',
        'accountId': 'cmb',
        'catId': 'food',
        'date': '2026-12-01T10:00',
      });
      expect(mainland.cashbackAmount, 0);
    });

    test('编辑金额或账户后重新计算 / 清除返现', () {
      final s = _store();
      final r = s.addRecord({
        'type': 'expense',
        'amount': 250,
        'currency': 'HKD',
        'accountId': 'hsbc',
        'catId': 'food',
        'date': '2026-12-01T10:00',
      });
      final edited = s.updateRecord(r.id, {
        'type': 'expense',
        'amount': 500,
        'currency': 'HKD',
        'accountId': 'hsbc',
        'catId': 'food',
        'date': '2026-12-01T10:00',
      })!;
      expect(edited.cashbackAmount, 2);
      final moved = s.updateRecord(r.id, {
        'type': 'expense',
        'amount': 500,
        'currency': 'CNY',
        'accountId': 'cmb',
        'catId': 'food',
        'date': '2026-12-01T10:00',
      })!;
      expect(moved.cashbackAmount, 0);
      expect(moved.raw.containsKey('cashbackRate'), isFalse);
    });
  });
}
