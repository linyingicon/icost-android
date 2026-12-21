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
  group('P6 · 报销 / 退款追踪', () {
    test('报销到账生成关联收入，撤销后不重复', () {
      final s = _store();
      final expense =
          s.currentLedgerRecords().firstWhere((r) => r.type == 'expense');
      final before = s.state.records.length;
      s.setClaim(expense.id, 'done');
      expect(s.state.records.length, before + 1);
      final claim = s.state.records.firstWhere((r) => r.catId == 'claim');
      expect(claim.linkId, expense.id);
      s.setClaim(expense.id, 'pending');
      expect(s.state.records.length, before);
      expect(s.state.records.any((r) => r.catId == 'claim'), isFalse);
    });

    test('pending 追踪不改账目，到账后转正式收入', () {
      final s = _store();
      final expense =
          s.currentLedgerRecords().firstWhere((r) => r.type == 'expense');
      final before = s.state.records.length;
      expect(
          s.setClaimTracking(expense.id,
              expectedAt: '2026-12-01', target: '公司'),
          isTrue);
      expect(s.pendingTrackings().any((r) => r.id == expense.id), isTrue);
      expect(s.state.records.length, before); // pending 不生成收入
      expect(s.completeTracking(expense.id, 'claim'), isTrue);
      expect(s.state.records.length, before + 1);
      expect(s.pendingTrackings().any((r) => r.id == expense.id), isFalse);
    });

    test('报销可指定到账卡片，到账收入落到该卡', () {
      final s = _store();
      final expense =
          s.currentLedgerRecords().firstWhere((r) => r.type == 'expense');
      final target = s.state.accounts
          .firstWhere((a) => a.id != expense.accountId && !a.hidden);
      expect(
          s.setClaimTracking(expense.id,
              expectedAt: '2026-12-20', accountId: target.id),
          isTrue);
      final pending = s.state.records.firstWhere((r) => r.id == expense.id);
      expect(pending.raw['claimAccountId'], target.id);
      s.setClaim(expense.id, 'done');
      final claim = s.state.records
          .firstWhere((r) => r.catId == 'claim' && r.linkId == expense.id);
      expect(claim.accountId, target.id);
      s.setClaim(expense.id, 'pending');
      expect(
          s.state.records
              .firstWhere((r) => r.id == expense.id)
              .raw['claimAccountId'],
          target.id);
    });

    test('删除报销收入时原单退回待报销', () {
      final s = _store();
      final expense =
          s.currentLedgerRecords().firstWhere((r) => r.type == 'expense');
      s.setClaim(expense.id, 'done');
      final claim = s.state.records.firstWhere((r) => r.catId == 'claim');
      s.deleteRecord(claim.id);
      expect(s.state.records.firstWhere((r) => r.id == expense.id).claimStatus,
          'pending');
    });
  });

  group('P6 · 分期还款计划', () {
    test('等额本息：每期相等、末期尾差补平、总利息为正', () {
      final s = _store();
      final p = <String, dynamic>{
        'principal': 12000,
        'periods': 12,
        'annualRate': 12,
        'repayMethod': 'equalPayment',
      };
      final rows = s.buildPeriodicSchedule(p);
      expect(rows.length, 12);
      expect(rows.first.payment, rows[5].payment);
      expect(rows.last.balance, 0);
      expect(s.periodicTotalInterest(p), greaterThan(0));
    });

    test('等额本金：每期本金固定、有息时月供递减', () {
      final s = _store();
      final p = <String, dynamic>{
        'principal': 12000,
        'periods': 12,
        'annualRate': 12,
        'repayMethod': 'equalPrincipal',
      };
      final rows = s.buildPeriodicSchedule(p);
      expect(rows.length, 12);
      expect(rows.first.payment, greaterThan(rows.last.payment));
      // 每期归还本金相同（末期补尾差）
      for (var i = 1; i < rows.length - 1; i++) {
        expect(rows[i].principal, rows[0].principal);
      }
      expect(rows.last.balance, 0);
      expect(rows.first.interest, greaterThan(0));
    });

    test('无利息分期：等额本息每期 = 本金 / 期数', () {
      final s = _store();
      final p = <String, dynamic>{
        'principal': 6000,
        'periods': 12,
        'annualRate': 0
      };
      final rows = s.buildPeriodicSchedule(p);
      expect(rows.first.payment, 500);
      expect(rows.last.balance, 0);
    });

    test('到期日：短月取最后一天，从 startDate 起算', () {
      final s = _store();
      final p = <String, dynamic>{'startDate': '2026-01-31', 'day': 31};
      expect(s.dayKey(s.periodicDueDate(p, 1)), '2026-01-31');
      expect(s.dayKey(s.periodicDueDate(p, 2)), '2026-02-28');
      expect(s.dayKey(s.periodicDueDate(p, 3)), '2026-03-31');
    });

    test('runPeriodic：补记到期的分期，已存在的不重复', () {
      final s = _store();
      final item = s.addPeriodic({
        'name': '测试分期',
        'catId': 'shopping',
        'accountId': 'cmb',
        'amount': 1000,
        'principal': 1000,
        'periods': 3,
        'annualRate': 0,
        'day': 1,
        'startDate': '2026-09-01',
      });
      final before = s.state.records.length;
      final at = DateTime(2026, 11, 28);
      final added = s.runPeriodic(at: at);
      expect(added, 3); // 9/1、10/1、11/1 三期到期
      expect(s.state.records.length, before + 3);
      expect(s.periodicDoneThisMonth('${item['id']}', '2026-11'), 1);
      // 再跑一次不重复
      expect(s.runPeriodic(at: at), 0);
      expect(s.state.records.length, before + 3);
    });
  });

  group('P6 · 固定周期账单', () {
    test('周期匹配：每月 / 每 N 天 / 每周', () {
      final s = _store();
      final monthly = <String, dynamic>{
        'freq': 'month',
        'day': 5,
        'interval': 1,
        'startDate': '2026-01-01'
      };
      expect(s.periodicBillMatches(monthly, DateTime(2026, 11, 5)), isTrue);
      expect(s.periodicBillMatches(monthly, DateTime(2026, 11, 6)), isFalse);
      final every3 = <String, dynamic>{
        'freq': 'day',
        'interval': 3,
        'startDate': '2026-11-01'
      };
      expect(s.periodicBillMatches(every3, DateTime(2026, 11, 1)), isTrue);
      expect(s.periodicBillMatches(every3, DateTime(2026, 11, 4)), isTrue);
      expect(s.periodicBillMatches(every3, DateTime(2026, 11, 5)), isFalse);
    });

    test('到期周期账单自动落账，同日不重复', () {
      final s = _store();
      s.addPeriodicBill({
        'name': '房租',
        'amount': 3000,
        'catId': 'house',
        'accountId': 'cmb',
        'freq': 'month',
        'day': 28,
        'interval': 1,
        'startDate': '2026-01-01',
      });
      final before = s.state.records.length;
      final at = DateTime(2026, 11, 28);
      expect(s.runPeriodic(at: at), 1);
      expect(s.state.records.length, before + 1);
      expect(s.runPeriodic(at: at), 0);
    });
  });

  group('P6 · 存钱计划', () {
    test('存入生成转账，进度随转账增减，删除后回退', () {
      final s = _store();
      final plan = s.addSavingPlan({'name': '旅行基金', 'target': 10000});
      expect((plan['saved'] as num), 0);
      final rec = s.deposit('${plan['id']}', 500, 'cmb');
      expect(rec, isNotNull);
      final p = s.savingList.firstWhere((x) => x['id'] == plan['id']);
      expect(p['saved'], 500);
      expect((p['deposits'] as List).length, 1);
      s.deleteRecord(rec!.id);
      final p2 = s.savingList.firstWhere((x) => x['id'] == plan['id']);
      expect(p2['saved'], 0);
      expect((p2['deposits'] as List).isEmpty, isTrue);
    });

    test('自动存钱：到设定日且本月未存过才扣款', () {
      final s = _store();
      final plan = s.addSavingPlan({'name': '自动存', 'target': 5000});
      plan['auto'] = {
        'enabled': true,
        'amount': 200,
        'day': 10,
        'accountId': 'cmb'
      };
      expect(s.runAutoSaving(at: DateTime(2026, 11, 9)), 0);
      expect(s.runAutoSaving(at: DateTime(2026, 11, 10)), 1);
      expect(s.runAutoSaving(at: DateTime(2026, 11, 15)), 0); // 本月已存
      final p = s.savingList.firstWhere((x) => x['id'] == plan['id']);
      expect(p['saved'], 200);
      expect(p['lastAuto'], '2026-11');
    });
  });

  group('P6 · 搜索', () {
    test('按备注 / 分类 / 账户 / 标签 / 金额匹配', () {
      final s = _store();
      expect(s.searchRecords('早餐').isNotEmpty, isTrue);
      expect(s.searchRecords('支付宝').isNotEmpty, isTrue);
      expect(s.searchRecords('公司').isNotEmpty, isTrue);
      expect(s.searchRecords('___不存在___').isEmpty, isTrue);
      expect(s.searchRecords('早餐', month: '2026-01').isEmpty, isTrue);
    });
  });
}
