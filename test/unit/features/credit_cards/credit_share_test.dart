import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/features/credit_cards/domain/entities/credit_share.dart';
import 'package:youshu_app/data/models/models.dart';

Account _card(
  String id,
  String name, {
  String typeName = '',
  num limit = 0,
  num billDay = 0,
  num dueDay = 0,
  String group = '',
  String type = 'credit',
  Map<String, num>? limits,
}) =>
    Account({
      'id': id,
      'name': name,
      'type': type,
      'typeName': typeName,
      'limit': limit,
      'limits': limits,
      'billDay': billDay,
      'dueDay': dueDay,
      'limitGroup': group,
      'balance': 0,
    });

void main() {
  group('bankNameFromPreset', () {
    test('优先取 label', () {
      expect(bankNameFromPreset({'label': '中信银行', 'name': '中信银行信用卡'}), '中信银行');
    });
    test('无 label 时从 name 去掉卡种后缀', () {
      expect(bankNameFromPreset({'name': '中信银行信用卡'}), '中信银行');
      expect(bankNameFromPreset({'name': '招商银行储蓄卡'}), '招商银行');
    });
    test('空 preset', () {
      expect(bankNameFromPreset(null), '');
      expect(bankNameFromPreset({}), '');
    });
  });

  group('同银行信用卡查找', () {
    final cards = [
      _card('a1', '中信银行信用卡 6666',
          billDay: 5, dueDay: 25, limit: 50000, group: '中信共享'),
      _card('a2', '招商银行信用卡', billDay: 10, dueDay: 28, limit: 30000),
      _card('a3', '中信银行信用卡 8888', billDay: 8, dueDay: 26, limit: 20000),
      _card('a4', '中信银行储蓄卡', type: 'fund'), // 储蓄卡不算
    ];

    test('找到同银行第一张信用卡', () {
      final hit = findSameBankCreditCard(cards, '中信银行');
      expect(hit, isNotNull);
      expect(hit!.id, 'a1');
    });

    test('储蓄卡不算信用卡', () {
      final only = findSameBankCreditCard([cards[3]], '中信银行');
      expect(only, isNull);
    });

    test('编辑时可排除自己', () {
      final hit = findSameBankCreditCard(cards, '中信银行', excludeId: 'a1');
      expect(hit, isNotNull);
      expect(hit!.id, 'a3');
    });

    test('无同名银行返回 null', () {
      expect(findSameBankCreditCard(cards, '浦发银行'), isNull);
    });

    test('typeName 含银行名也能匹配', () {
      final c = _card('b1', '我的卡', typeName: '中信银行信用卡');
      expect(isSameBank(c, '中信银行'), isTrue);
    });
  });

  group('共享组名与信息带出', () {
    final cards = [
      _card('a1', '中信银行信用卡 6666',
          billDay: 5, dueDay: 25, group: '中信共享', limit: 50000),
      _card('a2', '中信银行信用卡 8888', billDay: 8, dueDay: 26, limit: 20000),
    ];

    test('复用同银行已有卡的组名', () {
      expect(shareGroupFor(cards, '中信银行'), '中信共享');
    });

    test('同银行都没有组名时用银行名', () {
      final fresh = [
        _card('c1', '中信银行信用卡', billDay: 5, dueDay: 25, limit: 50000)
      ];
      expect(shareGroupFor(fresh, '中信银行'), '中信银行');
    });

    test('带出额度/账单日/还款日', () {
      final info = CreditShareInfo.fromCard(cards[0], '中信共享');
      expect(info.group, '中信共享');
      expect(info.limit, 50000);
      expect(info.billDay, 5);
      expect(info.dueDay, 25);
    });

    test('额度在 limits 按币种存储时也能带出', () {
      final c = _card('d1', '中信银行信用卡',
          limits: {'CNY': 80000}, billDay: 9, dueDay: 27);
      final info = CreditShareInfo.fromCard(c, '中信银行');
      expect(info.limit, 80000);
      expect(info.billDay, 9);
      expect(info.dueDay, 27);
    });
  });

  group('共享保存后并入同银行已有卡', () {
    final accounts = [
      _card('old1', '中信银行信用卡 6666'),
      _card('old2', '中信银行信用卡 7777'),
      _card('other', '招商银行信用卡'),
      _card('debit', '中信银行储蓄卡', type: 'fund'),
      _card('new', '中信银行信用卡 8888'),
    ];

    test('返回需要并入组的同银行信用卡 id（排除新卡、排除储蓄卡和别行）', () {
      final ids = accountsToRegroup(accounts, '中信银行', 'new');
      expect(ids, containsAll(['old1', 'old2']));
      expect(ids, isNot(contains('new')));
      expect(ids, isNot(contains('other')));
      expect(ids, isNot(contains('debit')));
    });

    test('银行名为空时不联动', () {
      expect(accountsToRegroup(accounts, '', 'new'), isEmpty);
    });
  });
}
