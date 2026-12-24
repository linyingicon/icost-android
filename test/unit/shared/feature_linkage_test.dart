import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/core/backup/backup_service.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

/// 功能与功能之间的衔接回归：
/// 一个数据被删除 / 合并时，依赖它的其它功能必须跟着联动，
/// 否则会出现「账单凭空消失」「到账后钱没进任何账户」这类错账。
Store _store() => Store(IcostState.fromJson(
    jsonDecode(File('assets/sample_state.json').readAsStringSync())
        as Map<String, dynamic>));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('删除数据的引用联动', () {
    test('删账户：到账账户引用一并摘掉，到账金额仍进记账账户', () {
      final s = _store();
      s.state.raw['records'] = [];
      final acc = s.addAccount({
        'id': 'tmp_arrival',
        'name': '临时到账卡',
        'type': 'fund',
        'currency': 'CNY',
        'balance': 0,
      });
      final before = s.account('cmb')!.balance;
      final rec = s.addRecord({
        'type': 'expense',
        'amount': 100,
        'currency': 'CNY',
        'accountId': 'cmb',
        'catId': 'food',
        'date': '2026-12-07T10:00',
        'pendingSettlement': true,
        'settlementExpectedAt': '2026-12-09',
        'settlementAccountId': acc.id,
      });
      // 支出延迟到账记账即扣原卡，不等到账
      expect(s.account('cmb')!.balance, closeTo(before - 100, 0.001));

      expect(s.deleteAccount(acc.id, keepRecords: true), isNull);
      expect(rec.raw.containsKey('settlementAccountId'), isFalse,
          reason: '到账账户被删后引用必须摘掉，留着会让 accountId 写成已删 id');

      expect(s.confirmSettlementArrival(rec.id), isTrue);
      expect(s.account('cmb')!.balance, closeTo(before - 100, 0.001),
          reason: '到账只确认不重复扣；原卡已扣的 100 不应因删账户而丢失');
    });

    test('删账户：报销到账卡引用一并摘掉', () {
      final s = _store();
      s.state.raw['records'] = [];
      final acc = s.addAccount({
        'id': 'tmp_claim',
        'name': '临时报销卡',
        'type': 'fund',
        'currency': 'CNY',
        'balance': 0,
      });
      final rec = s.addRecord({
        'type': 'expense',
        'amount': 60,
        'currency': 'CNY',
        'accountId': 'cmb',
        'catId': 'food',
        'date': '2026-12-07T10:00',
        'claimStatus': 'pending',
        'claimExpectedAt': '2026-12-10',
        'claimAccountId': acc.id,
      });
      expect(s.deleteAccount(acc.id, keepRecords: true), isNull);
      expect(rec.raw.containsKey('claimAccountId'), isFalse);
    });

    test('删账本：分期计划的账本归属一起迁移，自动生成的账单不会失踪', () {
      final s = _store();
      final led = s.addLedger('搬家账本')!;
      final plan = <String, dynamic>{
        'id': 'pl_link',
        'name': '测试分期',
        'ledger': led.name,
        'enabled': true,
      };
      (s.state.raw['periodic'] as List).add(plan);

      expect(s.deleteLedger(led.id), isTrue);
      expect(plan['ledger'], isNot(led.name),
          reason: '分期计划还指向已删账本时，生成的账单在任何账本都查不到');
      expect(plan['ledger'], s.state.ledgers.first.name);
    });

    test('改账本名：分期计划的账本归属跟着改', () {
      final s = _store();
      final led = s.addLedger('旧账本名')!;
      final plan = <String, dynamic>{
        'id': 'pl_rename',
        'name': '测试分期',
        'ledger': led.name,
      };
      (s.state.raw['periodic'] as List).add(plan);
      final bills = <String, dynamic>{
        'id': 'pb_rename',
        'name': '测试周期',
        'ledger': led.name,
      };
      (s.state.raw['periodicBills'] as List).add(bills);

      s.renameLedger(led.id, '新账本名');
      expect(plan['ledger'], '新账本名');
      expect(bills['ledger'], '新账本名');
    });

    test('删分类：分类预算条目一起清掉，不留死数据', () {
      final s = _store();
      expect(s.state.categoryBudget.containsKey('food'), isTrue);

      expect(s.deleteCategory('food'), isTrue);
      expect(s.state.categoryBudget.containsKey('food'), isFalse,
          reason: '留着悬空预算，将来建回同 id 分类会复活一笔没人设过的预算');
    });

    test('删存钱计划：存入流水上的计划引用一并摘掉', () {
      final s = _store();
      final plans = s.state.raw['savingPlans'] as List;
      final planId = '${(plans.first as Map)['id']}';
      (s.state.raw['records'] as List).add(<String, dynamic>{
        'id': 'r_plan_link',
        'type': 'transfer',
        'amount': 50,
        'currency': 'CNY',
        'accountId': 'cmb',
        'toAccountId': 'saving',
        'date': '2026-12-07T10:00',
        'savingPlanId': planId,
      });

      expect(s.removePlan(planId), isTrue);
      final left = s.state.raw['records']
          .where((e) => e is Map && e['savingPlanId'] == planId)
          .length;
      expect(left, 0, reason: '流水保留（钱确实转过），但计划引用不能悬空');
      expect(s.state.records.any((r) => r.id == 'r_plan_link'), isTrue);
    });
  });

  group('数据健康修复兜底', () {
    test('repairBasics 清掉悬空的到账引用 / 账本归属 / 分类预算', () {
      final s = _store();
      final recs = s.state.raw['records'] as List;
      recs.add(<String, dynamic>{
        'id': 'r_dangling',
        'type': 'expense',
        'amount': 10,
        'currency': 'CNY',
        'accountId': 'cmb',
        'catId': 'food',
        'date': '2026-12-07T10:00',
        'settlementAccountId': 'acc_does_not_exist',
        'claimAccountId': 'acc_does_not_exist',
      });
      final plan = <String, dynamic>{
        'id': 'pl_dangling',
        'name': '悬空账本分期',
        'ledger': '已删除的账本',
      };
      (s.state.raw['periodic'] as List).add(plan);
      final cb = s.state.raw['categoryBudget'];
      if (cb is Map) cb['ghost_cat'] = 100;

      s.repairBasics();

      final fixed = s.state.records.firstWhere((r) => r.id == 'r_dangling').raw;
      expect(fixed.containsKey('settlementAccountId'), isFalse,
          reason: '必须移除字段而非置空，空字符串同样查不到账户');
      expect(fixed.containsKey('claimAccountId'), isFalse);
      expect(plan['ledger'], s.state.ledger);
      expect(s.state.categoryBudget.containsKey('ghost_cat'), isFalse);
    });
  });

  group('周期账单与账本口径', () {
    test('周期账单生成的账单落在规则所属账本，不跟随当前账本', () {
      final s = _store();
      s.setLedger('默认账本');
      final p = s.addPeriodicBill({
        'name': '房租',
        'amount': 2000,
        'type': 'expense',
        'accountId': 'cmb',
        'catId': 'food',
        'freq': 'day',
        'interval': 1,
        'day': 1,
      });
      expect(p['ledger'], '默认账本');

      // 切到别的账本再执行：账单仍应记在规则所属账本
      s.setLedger('旅行账本');
      final rec = s.runPeriodicBillNow('${p['id']}');
      expect(rec, isNotNull);
      expect(rec!.ledger, '默认账本', reason: '周期账单原先没有账本概念，切账本执行会记串账本');
    });
  });

  group('跨设备合并导入', () {
    Map<String, dynamic> st(List<Map<String, dynamic>> records,
            {Map<String, dynamic>? extra}) =>
        {
          'records': records,
          'accounts': <dynamic>[],
          'categories': <dynamic>[],
          'tags': <dynamic>[],
          ...?extra,
        };

    test('同一天两笔同额同备注不会被当成重复吞掉', () {
      final cur = st([
        {
          'id': 'a',
          'date': '2026-12-07T12:00',
          'type': 'expense',
          'amount': 15,
          'note': '午餐',
        },
      ]);
      final inc = st([
        {
          'id': 'b',
          'date': '2026-12-07T18:30',
          'type': 'expense',
          'amount': 15,
          'note': '午餐',
        },
      ]);
      final r = Exporter.merge(cur, inc);
      expect(r.$1, 1, reason: '指纹只到天会把第二笔午餐误判为重复');
      expect((r.$3['records'] as List).length, 2);
    });

    test('完全相同的记录仍判重跳过', () {
      final cur = st([
        {
          'id': 'a',
          'date': '2026-12-07T12:00',
          'type': 'expense',
          'amount': 15,
          'note': '午餐',
        },
      ]);
      final inc = st([
        {
          'id': 'b',
          'date': '2026-12-07T12:00',
          'type': 'expense',
          'amount': 15,
          'note': '午餐',
        },
      ]);
      final r = Exporter.merge(cur, inc);
      expect(r.$1, 0);
      expect(r.$2, 1);
      expect((r.$3['records'] as List).length, 1);
    });

    test('AA 分摊分组随合并一起带过来', () {
      final cur = st([
        {'id': 'a', 'date': '2026-12-07T12:00', 'type': 'expense', 'amount': 1},
      ], extra: {
        'aaBills': <dynamic>[],
      });
      final inc = st([
        {'id': 'b', 'date': '2026-12-08T12:00', 'type': 'expense', 'amount': 2},
      ], extra: {
        'aaBills': [
          {'id': 'aa1', 'ownerRecordId': 'b'}
        ],
      });
      final r = Exporter.merge(cur, inc);
      expect((r.$3['aaBills'] as List).length, 1,
          reason: '漏合 aaBills 会让 AA 页空白、删账单找不到分组');
    });

    test('从属账单指向被判重的主单时，重映射到本机同内容记录', () {
      final cur = st([
        {
          'id': 'local_main',
          'date': '2026-12-07T12:00',
          'type': 'expense',
          'amount': 100,
          'note': '晚餐',
        },
      ]);
      final inc = st([
        {
          'id': 'remote_main',
          'date': '2026-12-07T12:00',
          'type': 'expense',
          'amount': 100,
          'note': '晚餐',
        },
        {
          'id': 'remote_fee',
          'date': '2026-12-07T12:01',
          'type': 'expense',
          'amount': 5,
          'note': '手续费',
          'companionOf': 'remote_main',
        },
      ]);
      final r = Exporter.merge(cur, inc);
      final fee = (r.$3['records'] as List)
          .firstWhere((e) => e['id'] == 'remote_fee') as Map;
      expect(fee['companionOf'], 'local_main',
          reason: '主单被判重跳过后，从属账单不能指向一个不存在的 id');
    });

    test('从属账单的主单彻底不存在时摘掉引用，退化成普通账单', () {
      final cur = st([
        {'id': 'a', 'date': '2026-12-07T12:00', 'type': 'expense', 'amount': 1},
      ]);
      final inc = st([
        {
          'id': 'orphan_fee',
          'date': '2026-12-08T12:00',
          'type': 'expense',
          'amount': 5,
          'note': '手续费',
          'companionOf': 'never_existed',
        },
      ]);
      final r = Exporter.merge(cur, inc);
      final fee = (r.$3['records'] as List)
          .firstWhere((e) => e['id'] == 'orphan_fee') as Map;
      expect(fee.containsKey('companionOf'), isFalse);
    });

    test('分类预算合并时本机优先，只补本机没有的', () {
      final cur = st([
        {'id': 'a', 'date': '2026-12-07T12:00', 'type': 'expense', 'amount': 1},
      ], extra: {
        'categoryBudget': {'food': 3000},
        'budget': {'monthly': 5000},
      });
      final inc = st([
        {'id': 'b', 'date': '2026-12-08T12:00', 'type': 'expense', 'amount': 2},
      ], extra: {
        'categoryBudget': {'food': 9999, 'shopping': 2000},
        'budget': {'monthly': 1},
      });
      final r = Exporter.merge(cur, inc);
      final cb = (r.$3['categoryBudget'] as Map);
      expect(cb['food'], 3000, reason: '本机设的预算不该被另一台设备覆盖');
      expect(cb['shopping'], 2000, reason: '本机没有的分类预算要补进来');
      expect((r.$3['budget'] as Map)['monthly'], 5000,
          reason: '月度总预算只有一个值，保留本机');
    });
  });
}
