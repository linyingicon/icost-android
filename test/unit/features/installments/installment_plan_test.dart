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
  TestWidgetsFlutterBinding.ensureInitialized();

  group('分期计划 · 字段与期次', () {
    test('新增分期完整落库并预生成期次', () {
      final s = _store();
      final p = s.addPeriodic({
        'name': '新分期',
        'kind': 'consume',
        'catId': 'shopping',
        'accountId': 'cmb',
        'principal': 1200,
        'periods': 3,
        'annualRate': 0,
        'repayMethod': 'equalPayment',
        'mode': 'cash',
        'currency': 'CNY',
        'ledger': '默认账本',
        'note': '测试备注',
        'tagIds': ['t1'],
        'reimbursable': true,
        'excludeFromStats': true,
        'excludeFromBudget': true,
        'periodUnit': 'month',
        'firstDueDate': '2026-12-05',
      });
      expect(p['mode'], 'cash');
      expect(p['kind'], 'consume');
      expect(p['firstDueDate'], '2026-12-05');
      expect(p['note'], '测试备注');
      expect(p['reimbursable'], true);
      expect(p['excludeFromStats'], true);
      expect(p['excludeFromBudget'], true);
      expect((p['tagIds'] as List).length, 1);
      expect(s.periodicRemainingPrincipal(p), 1200);
      final inst = s.ensureInstallments(p);
      expect(inst.length, 3);
      expect(inst[0]['dueDate'], '2026-12-05');
      expect(inst[1]['dueDate'], '2027-01-05');
      expect('${inst[0]['status']}', 'pending');
    });

    test('现金流模式：还款时才生成支出账单', () {
      final s = _store();
      final p = s.addPeriodic({
        'name': '现金流分期',
        'catId': 'shopping',
        'accountId': 'cmb',
        'principal': 900,
        'periods': 3,
        'annualRate': 0,
        'mode': 'cash',
        'firstDueDate': '2026-12-01',
      });
      final before = s.state.records.length;
      expect(s.runPeriodic(at: DateTime(2026, 12, 2)), 0);
      expect(s.state.records.length, before);
      final rec = s.repayInstallment('${p['id']}', 1);
      expect(rec, isNotNull);
      expect(rec!.type, 'expense');
      expect(s.state.records.length, before + 1);
      expect('${s.ensureInstallments(p)[0]['status']}', 'paid');
    });

    test('权责发生：到期入账到负债账户，还款生成划转', () {
      final s = _store();
      final p = s.addPeriodic({
        'name': '权责分期',
        'kind': 'consume',
        'catId': 'shopping',
        'accountId': 'cmb',
        'liabilityAccountId': 'pulse',
        'principal': 3000,
        'periods': 3,
        'annualRate': 0,
        'mode': 'accrual',
        'firstDueDate': '2026-09-01',
      });
      final before = s.state.records.length;
      expect(s.runPeriodic(at: DateTime(2026, 11, 28)), 3);
      final bills = s.state.records
          .where((r) => '${r.raw['periodicId'] ?? ''}' == '${p['id']}')
          .toList();
      expect(bills.length, 3);
      expect(bills.first.accountId, 'pulse');
      expect(bills.first.raw['installmentBill'], true);
      final inst = s.ensureInstallments(p);
      expect('${inst[0]['status']}', 'pending', reason: '到期入账不等于已还款');

      final rec = s.repayInstallment('${p['id']}', 1);
      expect(rec, isNotNull);
      expect(rec!.type, 'transfer');
      expect(rec.excludeFromStats, true);
      expect(s.state.records.length, before + 4, reason: '3 笔到期入账 + 1 笔还款划转');
      expect('${s.ensureInstallments(p)[0]['status']}', 'paid');
    });

    test('有已还期次只能归档，未还分期可删除', () {
      final s = _store();
      final p = s.addPeriodic({
        'name': '待还分期',
        'catId': 'shopping',
        'accountId': 'cmb',
        'principal': 600,
        'periods': 3,
        'annualRate': 0,
        'mode': 'cash',
        'firstDueDate': '2026-12-01',
      });
      expect(s.deleteInstallment('${p['id']}'), isTrue);
      expect(
          s.state.periodic.any((x) => '${x['id']}' == '${p['id']}'), isFalse);

      final p2 = s.addPeriodic({
        'name': '已还分期',
        'catId': 'shopping',
        'accountId': 'cmb',
        'principal': 600,
        'periods': 3,
        'annualRate': 0,
        'mode': 'cash',
        'firstDueDate': '2026-12-01',
      });
      s.repayInstallment('${p2['id']}', 1);
      expect(s.deleteInstallment('${p2['id']}'), isFalse);
      expect(s.setInstallmentArchived('${p2['id']}', true), isTrue);
      expect(p2['archived'], true);
    });

    test('余数规则：末期补差 / 首期补差', () {
      final s = _store();
      Map<String, dynamic> plan(String rule) => <String, dynamic>{
            'principal': 1000,
            'periods': 3,
            'annualRate': 0,
            'repayMethod': 'equalPayment',
            'remainderRule': rule,
            'startDate': '2026-12-01',
            'firstDueDate': '2026-12-01',
            'day': 1,
          };
      final last = s.buildPeriodicSchedule(plan('last'));
      expect(last[0].payment, 333.33);
      expect(last[2].payment, 333.34);
      final first = s.buildPeriodicSchedule(plan('first'));
      expect(first[0].payment, 333.34);
      expect(first[1].payment, 333.33);
      expect(first[2].payment, 333.33);
      expect(first.fold<num>(0, (sum, r) => sum + r.payment),
          last.fold<num>(0, (sum, r) => sum + r.payment),
          reason: '两种余数规则总还款额应一致');
    });

    test('从指定期数开始生成账单，之前的期次默认已入账', () {
      final s = _store();
      final p = s.addPeriodic({
        'name': '第二期起',
        'catId': 'shopping',
        'accountId': 'cmb',
        'principal': 900,
        'periods': 3,
        'annualRate': 0,
        'mode': 'cash',
        'firstDueDate': '2026-12-01',
        'billStartSeq': 2,
      });
      final inst = s.ensureInstallments(p);
      expect('${inst[0]['status']}', 'posted');
      expect(inst[0]['postedBeforeStart'], true);
      expect('${inst[1]['status']}', 'pending');
      expect(s.periodicRemainingPrincipal(p), 600, reason: '已入账的第一期本金不应计入剩余本金');
      final next = s.nextPendingInstallment(p)!;
      expect(next['seq'], 2);

      // 现金流模式下不会为已入账的第一期生成账单
      expect(s.runPeriodic(at: DateTime(2026, 12, 5)), 0);

      // 改回第一期起，已入账的期次恢复为待还
      s.updatePeriodic('${p['id']}', {'billStartSeq': 1});
      expect('${inst[0]['status']}', 'pending');
      expect(inst[0]['postedBeforeStart'], false);
    });

    test('消费分期从第 N 期开始入账，之前的期次按已还款处理', () {
      final s = _store();
      final p = s.addPeriodic({
        'name': '消费分期从第三期',
        'kind': 'consume',
        'catId': 'shopping',
        'accountId': 'cmb',
        'principal': 900,
        'periods': 3,
        'annualRate': 0,
        'mode': 'cash',
        'firstDueDate': '2026-12-01',
        'billStartSeq': 3,
      });
      final inst = s.ensureInstallments(p);
      expect('${inst[0]['status']}', 'paid');
      expect('${inst[1]['status']}', 'paid');
      expect(inst[0]['paidBeforeStart'], true);
      expect('${inst[2]['status']}', 'pending');
      expect(s.periodicPaidCount(p), 2);
      expect(s.periodicRemainingPrincipal(p), 300, reason: '已还期次的本金不应计入剩余本金');

      // 改回第一期起，之前标记已还的期次恢复为待还
      s.updatePeriodic('${p['id']}', {'billStartSeq': 1});
      expect('${inst[0]['status']}', 'pending');
      expect(inst[0]['paidBeforeStart'], false);
      expect(s.periodicPaidCount(p), 0);
    });

    test('删除分期生成的入账账单 / 还款划转后，期次可重新生成', () {
      final s = _store();
      final p = s.addPeriodic({
        'name': '可编辑分期',
        'kind': 'consume',
        'catId': 'shopping',
        'accountId': 'cmb',
        'liabilityAccountId': 'pulse',
        'principal': 3000,
        'periods': 3,
        'annualRate': 0,
        'mode': 'accrual',
        'firstDueDate': '2026-09-01',
      });
      s.runPeriodic(at: DateTime(2026, 11, 28));
      final billId = '${s.ensureInstallments(p)[0]['billRecordId']}';
      expect(billId.isNotEmpty, true);
      expect(s.deleteRecord(billId), isTrue);
      expect('${s.ensureInstallments(p)[0]['billRecordId'] ?? ''}', '',
          reason: '删除到期入账账单后应清掉期次关联');

      final rec = s.repayInstallment('${p['id']}', 1)!;
      expect(rec.type, 'transfer');
      expect('${s.ensureInstallments(p)[0]['status']}', 'paid');
      expect(s.deleteRecord(rec.id), isTrue);
      final back = s.ensureInstallments(p)[0];
      expect('${back['status']}', 'pending', reason: '删除还款划转后应回到待还');
      expect('${back['recordId'] ?? ''}', '');
      expect(s.repayInstallment('${p['id']}', 1), isNotNull,
          reason: '回退后可以重新还款');
    });

    test('账单分期：不再逐期自动入账，还款从储蓄卡转入信用卡', () {
      final s = _store();
      final p = s.addPeriodic({
        'name': '账单分期',
        'kind': 'bill',
        'accountId': 'pulse',
        'liabilityAccountId': 'pulse',
        'repayAccountId': 'hsbc',
        'currency': 'HKD',
        'principal': 3000,
        'periods': 3,
        'annualRate': 0,
        'mode': 'accrual',
        'firstDueDate': '2026-11-01',
      });
      // 到期不生成消费：欠款已在信用卡余额里
      final before = s.state.records.length;
      expect(s.runPeriodic(at: DateTime(2026, 11, 28)), 0);
      expect(s.state.records.length, before);

      final cardBefore = s.account('pulse')!.balance;
      final rec = s.repayInstallment('${p['id']}', 1);
      expect(rec, isNotNull);
      expect(rec!.type, 'transfer');
      expect(rec.accountId, 'hsbc', reason: '从还款账户转出');
      expect(rec.toAccountId, 'pulse', reason: '转入信用卡冲抵欠款');
      expect(rec.excludeFromStats, true);
      // 卡内欠款减少本期本金（3000/3=1000），额度相应释放
      expect(s.account('pulse')!.balance - cardBefore, closeTo(1000, 0.01));
      expect('${s.ensureInstallments(p)[0]['status']}', 'paid');
    });

    test('账单分期未选还款账户时不可还款', () {
      final s = _store();
      final p = s.addPeriodic({
        'name': '无还款账户',
        'kind': 'bill',
        'accountId': 'pulse',
        'liabilityAccountId': 'pulse',
        'principal': 3000,
        'periods': 3,
        'annualRate': 0,
        'mode': 'accrual',
        'firstDueDate': '2026-11-01',
      });
      expect(s.repayInstallment('${p['id']}', 1), isNull);
      expect('${s.ensureInstallments(p)[0]['status']}', 'pending');
    });

    test('未传 mode 的旧计划仍按到期自动记账', () {
      final s = _store();
      final p = s.addPeriodic({
        'name': '旧版分期',
        'catId': 'shopping',
        'accountId': 'cmb',
        'amount': 1000,
        'principal': 1000,
        'periods': 3,
        'annualRate': 0,
        'day': 1,
        'startDate': '2026-09-01',
      });
      expect(p.containsKey('mode'), isFalse);
      expect(s.runPeriodic(at: DateTime(2026, 11, 28)), 3);
    });
  });
}
