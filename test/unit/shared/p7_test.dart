import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Store _store() => Store(IcostState.fromJson(
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>));

void main() {
  group('P7 · 编辑账单（updateRecord）', () {
    test('改金额后账户余额与统计按新值重算，不残留旧值', () {
      final s = _store();
      final r = s.currentLedgerRecords().firstWhere((x) => x.type == 'expense');
      final acc = s.account(r.accountId)!;
      final balBefore = acc.balance;
      final oldAmount = r.amount;

      final updated = s.updateRecord(r.id, {
        'type': 'expense',
        'amount': oldAmount + 100,
        'accountId': r.accountId,
        'catId': r.catId,
        'currency': r.currency,
      });

      expect(updated, isNotNull);
      expect(updated!.amount, oldAmount + 100);
      // 支出增加 100，余额应减少 100（旧记录已回退）
      expect(s.account(r.accountId)!.balance, balBefore - 100);
    });

    test('改账户后旧账户回退、新账户扣款', () {
      final s = _store();
      final r = s.currentLedgerRecords().firstWhere((x) => x.type == 'expense');
      final accounts = s.state.accounts
          .where((a) => !a.hidden && a.id != r.accountId && a.type == 'fund')
          .toList();
      if (accounts.isEmpty) return; // fixture 没有第二个储蓄账户时跳过
      final oldAcc = s.account(r.accountId)!;
      final newAcc = accounts.first;
      final oldBal = oldAcc.balance;
      final newBal = newAcc.balance;
      final amt = r.amount;

      s.updateRecord(r.id, {
        'type': 'expense',
        'amount': amt,
        'accountId': newAcc.id,
        'catId': r.catId,
        'currency': r.currency,
      });

      expect(s.account(oldAcc.id)!.balance, oldBal + amt);
      expect(s.account(newAcc.id)!.balance, newBal - amt);
    });

    test('手续费 / 优惠 / 标签 / 统计预算开关 / 账本 / 币种都能写入并保留', () {
      final s = _store();
      final r = s.currentLedgerRecords().firstWhere((x) => x.type == 'expense');
      final tagId = s.state.tags.first.id;
      final ledgerId = s.state.ledgers.first.id;

      final updated = s.updateRecord(r.id, {
        'type': 'expense',
        'amount': r.amount,
        'accountId': r.accountId,
        'catId': r.catId,
        'currency': 'USD',
        'fee': 3.5,
        'discount': 2,
        'tagIds': [tagId],
        'excludeFromStats': true,
        'excludeFromBudget': true,
        'ledger': ledgerId,
        'note': '编辑测试',
      })!;

      expect(updated.fee, 3.5);
      expect(updated.discount, 2);
      expect(updated.tagIds, contains(tagId));
      expect(updated.excludeFromStats, isTrue);
      expect(updated.excludeFromBudget, isTrue);
      expect(updated.ledger, ledgerId);
      expect(updated.currency, 'USD');
      expect(updated.note, '编辑测试');
      // 统计口径应排除
      expect(s.statRecords(s.currentLedgerRecords()).any((x) => x.id == r.id),
          isFalse);
    });

    test('编辑转账：重算到账金额并更新转入账户', () {
      final s = _store();
      final accs = s.state.accounts
          .where((a) => !a.hidden && a.type == 'fund' && a.subs.isNotEmpty)
          .toList();
      if (accs.length < 2) return;
      final from = accs[0];
      final to = accs[1];
      final t = s.addRecord({
        'type': 'transfer',
        'amount': 100,
        'currency': from.currency,
        'accountId': from.id,
        'toAccountId': to.id,
        'toCurrency': to.currency,
        'catId': 'transfer',
      });

      final updated = s.updateRecord(t.id, {
        'type': 'transfer',
        'amount': 200,
        'currency': from.currency,
        'accountId': from.id,
        'toAccountId': to.id,
        'toCurrency': to.currency,
        'catId': 'transfer',
        'fee': 2,
      })!;

      expect(updated.amount, 200);
      expect(updated.fee, 2);
      expect(updated.toAccountId, to.id);
      // 不含手续费口径：净额 = 200 - 2 = 198（源币种），再按汇率折算到账币种
      final expectedTo = s.convert(198, from.currency, to.currency);
      expect(updated.raw['toAmount'], closeTo(expectedTo, 0.01));
    });

    test('编辑原单金额后，关联报销收入金额同步', () {
      final s = _store();
      final expense =
          s.currentLedgerRecords().firstWhere((r) => r.type == 'expense');
      s.setClaim(expense.id, 'done');
      final claim = s.state.records.firstWhere((r) => r.catId == 'claim');

      s.updateRecord(expense.id, {
        'type': 'expense',
        'amount': 999,
        'accountId': expense.accountId,
        'catId': expense.catId,
        'currency': expense.currency,
      });

      final claimAfter = s.state.records.firstWhere((r) => r.id == claim.id);
      expect(claimAfter.amount, 999);
    });

    test('编辑不存在的 id 返回 null 且不改动账目', () {
      final s = _store();
      final before = s.state.records.length;
      expect(s.updateRecord('not-exist', {'amount': 1}), isNull);
      expect(s.state.records.length, before);
    });
  });

  group('P7 · 追踪汇总数据', () {
    test('pendingTrackings 只返回待到账支出，取消后从列表移除', () {
      final s = _store();
      final e1 = s
          .currentLedgerRecords()
          .where((r) => r.type == 'expense')
          .toList()[0];
      final e2 = s
          .currentLedgerRecords()
          .where((r) => r.type == 'expense')
          .toList()[1];
      s.setClaimTracking(e1.id, expectedAt: '2026-12-01');
      s.setRefundTracking(e2.id, expectedAt: '2026-11-20');

      final pending = s.pendingTrackings();
      expect(pending.length, 2);
      // 按预计到账日期升序：11-20 的退款在前
      expect(pending.first.id, e2.id);
      expect(pending.last.id, e1.id);

      s.cancelTracking(e1.id, 'claim');
      expect(s.pendingTrackings().any((r) => r.id == e1.id), isFalse);
    });

    test('清空全部追踪只取消标记，不删除原账单', () {
      final s = _store();
      final e = s.currentLedgerRecords().firstWhere((r) => r.type == 'expense');
      final before = s.state.records.length;
      s.setClaimTracking(e.id);
      expect(s.pendingTrackings().length, 1);
      s.cancelTracking(e.id, 'claim');
      expect(s.state.records.length, before);
      expect(s.state.records.any((r) => r.id == e.id), isTrue);
      expect(s.pendingTrackings().isEmpty, isTrue);
    });
  });
}
