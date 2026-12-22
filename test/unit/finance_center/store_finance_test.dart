import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/finance_center/data/home_widget_bridge.dart';
import 'package:youshu_app/features/finance_center/domain/debt_service.dart';
import 'package:youshu_app/features/finance_center/domain/savings_goal_service.dart';
import 'package:youshu_app/features/finance_center/domain/subscription_service.dart';

Store _sampleStore() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController()..replaceState(IcostState.fromJson(d));
  return c.store!;
}

Map<String, dynamic> _minimalRaw() => <String, dynamic>{
      'version': 1,
      'ledger': '默认账本',
      'records': <dynamic>[],
      'accounts': <dynamic>[
        <String, dynamic>{
          'id': 'a1',
          'name': '储蓄卡',
          'type': 'fund',
          'currency': 'CNY',
          'balance': 10000,
          'subs': <dynamic>[
            <String, dynamic>{'code': 'CNY', 'balance': 10000}
          ],
        },
        <String, dynamic>{
          'id': 'card1',
          'name': '信用卡',
          'type': 'credit',
          'currency': 'CNY',
          'balance': -1500,
          'subs': <dynamic>[
            <String, dynamic>{'code': 'CNY', 'balance': 0}
          ],
        },
      ],
      'categories': <dynamic>[
        <String, dynamic>{'id': 'food', 'name': '餐饮', 'type': 'expense'},
        <String, dynamic>{'id': 'salary', 'name': '工资', 'type': 'income'},
        <String, dynamic>{'id': 'other', 'name': '其他', 'type': 'expense'},
      ],
      'ledgers': <dynamic>[
        <String, dynamic>{'id': 'default', 'name': '默认账本'},
      ],
      'settings': <String, dynamic>{
        'baseCurrency': 'CNY',
        'rates': <String, dynamic>{'USD': 7.0, 'HKD': 0.9},
      },
    };

Store _minimalStore() {
  final c = AppController()..replaceState(IcostState.fromJson(_minimalRaw()));
  return c.store!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('储蓄目标（StoreFinance.savingPlans 扩展）', () {
    test('新建 / 记录存入 / 完成比例 / 建议月存 / 暂停 / 完成 / 删除', () {
      final store = _minimalStore();
      final now = DateTime(2026, 12, 21);
      final goal = store.addSavingsGoal({
        'name': '旅行基金',
        'target': 12000,
        'deadline': '2027-12-21',
        'note': '明年出国',
      });
      final id = goal['id'] as String;
      expect(SavingsGoalService.list(store).length, 1);

      final rec = store.addSavingsGoalRecord(id,
          amountCents: 300000, note: '第一笔', at: now);
      expect(rec, isNotNull);
      final v = SavingsGoalService.byId(store, id)!;
      expect(v.saved, 3000);
      expect(v.remaining, 9000);
      expect(v.progress, closeTo(0.25, 1e-6));
      expect(v.records.length, 1);
      // 剩余 9000 / 12 个月 = 750/月
      final monthly = SavingsGoalService.suggestedMonthlyCents(v, now: now);
      expect(monthly, closeTo(75000, 500));

      expect(
          SavingsGoalService.overall(SavingsGoalService.list(store)).savedCents,
          300000);

      expect(store.setSavingsGoalStatus(id, 'paused'), isTrue);
      expect(SavingsGoalService.byId(store, id)!.paused, isTrue);
      expect(store.setSavingsGoalStatus(id, 'completed'), isTrue);
      expect(SavingsGoalService.byId(store, id)!.completed, isTrue);
      // 已完成目标仍可按 id 查到（历史记录保留），但不计入「进行中」汇总
      expect(SavingsGoalService.byId(store, id)!.completed, isTrue);
      expect(
          SavingsGoalService.overall(SavingsGoalService.list(store)).savedCents,
          0);

      expect(store.deleteSavingsGoal(id), isTrue);
      expect(SavingsGoalService.list(store), isEmpty);
      expect(store.deleteSavingsGoal(id), isFalse);
    });

    test('非法输入（金额为 0 / 不存在目标）不写入', () {
      final store = _minimalStore();
      final goal = store.addSavingsGoal({'name': 'A', 'target': 100});
      expect(store.addSavingsGoalRecord(goal['id'] as String, amountCents: 0),
          isNull);
      expect(store.addSavingsGoalRecord('nope', amountCents: 100), isNull);
      expect(store.updateSavingsGoal('nope', {'name': 'x'}), isFalse);
    });
  });

  group('订阅管理', () {
    test('新增 → 扣款记一笔真实支出；同一周期重复扣款被幂等拦截', () {
      final store = _minimalStore();
      final today = DateTime(2026, 12, 21);
      final sub = store.addSubscription({
        'name': '视频会员',
        'amountCents': 2500,
        'cycle': 'month',
        'accountId': 'a1',
        'catId': 'food',
        'nextDate': '2026-12-21',
        'autoPost': false,
      });
      final id = sub['id'] as String;
      final views = SubscriptionService.list(store);
      expect(views.length, 1);
      expect(views.first.monthlyAverageCents, 2500);
      expect(
          SubscriptionService.summary(SubscriptionService.list(store))
              .yearlyCents,
          30000);

      final before = store.records.length;
      final r1 = store.chargeSubscription(id, at: today);
      expect(r1, isNotNull);
      expect(r1!.type, 'expense');
      expect(r1.amount, 25.0);
      expect(store.records.length, before + 1);
      expect(store.subscriptionRecords.length, 1);
      expect(store.subscriptionChargedFor(id, '2026-12-21'), isTrue);
      // 下一期日期已推进一个月
      final v = SubscriptionService.list(store).first;
      expect(v.raw['nextDate'], '2027-01-21');

      // 同一扣款周期（2026-12-21）即使把 nextDate 改回去也不会重复记账
      store.updateSubscription(id, {'nextDate': '2026-12-21'});
      final dup = store.chargeSubscription(id, at: today);
      expect(dup, isNull);
      expect(store.records.length, before + 1);
      expect(store.subscriptionRecords.length, 1);
      // 未到期前运行批处理不会扣款
      expect(store.runDueSubscriptions(at: today), 0);
    });

    test('年付月均成本正确；停用后不再自动扣款；到期自动记账只扣一次', () {
      final store = _minimalStore();
      final yearly = store.addSubscription({
        'name': '云存储年付',
        'amountCents': 9900,
        'cycle': 'year',
        'accountId': 'a1',
        'nextDate': '2026-12-20',
        'autoPost': true,
      });
      final paused = store.addSubscription({
        'name': '已停用',
        'amountCents': 1500,
        'cycle': 'month',
        'nextDate': '2026-12-20',
        'autoPost': true,
        'status': 'paused',
      });
      final v = SubscriptionService.list(store)
          .firstWhere((e) => e.id == yearly['id']);
      expect(v.monthlyAverageCents, 825); // 9900 / 12
      expect(SubscriptionService.list(store)
          .firstWhere((e) => e.id == paused['id'])
          .paused, isTrue);

      final n = store.runDueSubscriptions(at: DateTime(2026, 12, 21));
      expect(n, 1);
      expect(store.records.length, 1);
      expect(store.records.first.note, contains('云存储年付'));
      // 再跑一次不重复记
      expect(store.runDueSubscriptions(at: DateTime(2026, 12, 21)), 0);
      expect(store.records.length, 1);
    });

    test('取消订阅保留历史记录', () {
      final store = _minimalStore();
      final sub = store.addSubscription({'name': 'S', 'amountCents': 1000});
      final id = sub['id'] as String;
      expect(store.updateSubscription(id, {'status': 'cancelled'}), isTrue);
      expect(
          SubscriptionService.list(store, includeCancelled: false), isEmpty);
      expect(SubscriptionService.list(store).length, 1);
      expect(store.chargeSubscription(id), isNull);
    });
  });

  group('债务管理中心', () {
    test('等额本息：还款计划总额 = 本金 + 利息；提前还款节省利息', () {
      final store = _minimalStore();
      final debt = store.addDebtAccount({
        'name': '车贷',
        'type': 'loan',
        'principalCents': 12000000, // 12 万
        'annualRatePct': 4.8,
        'termMonths': 24,
        'method': 'equal_installment',
        'firstDueDate': '2026-07-01',
        'paymentDay': 1,
      });
      final view = DebtService.summary(store);
      expect(view.standaloneDebt, 120000.0);
      expect(view.activeCount, 1);

      final rows = DebtService.fullSchedule(debt);
      expect(rows.length, 24);
      final sumPayment = rows.fold<int>(0, (s, r) => s + r.paymentCents);
      final sumInterest = rows.fold<int>(0, (s, r) => s + r.interestCents);
      final sumPrincipal = rows.fold<int>(0, (s, r) => s + r.principalCents);
      expect(sumPrincipal, 12000000);
      expect(sumPayment, 12000000 + sumInterest);
      expect(sumInterest, greaterThan(0));
      expect(rows.last.remainingCents, 0);

      final sim = DebtService.simulatePrepay(debt, 5000000, 'shorten',
          now: DateTime(2026, 12, 21));
      expect(sim.extraCents, 5000000);
      expect(sim.savedInterestCents, greaterThan(0));
      expect(sim.newMonths, lessThan(sim.baselineMonths));
      final sim2 = DebtService.simulatePrepay(debt, 5000000, 'reduce',
          now: DateTime(2026, 12, 21));
      expect(sim2.newInterestCents, lessThan(sim2.baselineInterestCents));
      expect(sim2.newMonths, sim2.baselineMonths);
    });

    test('登记还款减少剩余本金；结清后不再计入独立债务；重复计入口径去重', () {
      final store = _minimalStore();
      final debt = store.addDebtAccount({
        'name': '朋友借款',
        'type': 'borrow',
        'principalCents': 100000, // 1000 元
        'annualRatePct': 0,
        'termMonths': 2,
        'method': 'equal_principal',
        'firstDueDate': '2026-12-01',
      });
      final id = debt['id'] as String;
      final entry = store.recordDebtRepayment(id,
          principalCents: 40000, interestCents: 0, at: DateTime(2026, 12, 21));
      expect(entry, isNotNull);
      expect(store.debtAccountRaw(id)!['remainingCents'], 60000);
      expect(store.standaloneDebtCents(), 60000);

      store.recordDebtRepayment(id, principalCents: 999999);
      expect(store.debtAccountRaw(id)!['remainingCents'], 0);
      expect(store.debtAccountRaw(id)!['status'], 'settled');
      expect(store.standaloneDebtCents(), 0);

      // 账户层面负债（信用卡 -1500）已由 accountTotals 计入；债务中心再登记一笔
      // 关联该负债账户的债务只作明细，不重复计入总负债
      final linked = store.addDebtAccount({
        'name': '信用卡分期明细',
        'type': 'loan',
        'principalCents': 150000,
        'termMonths': 12,
        'linkedAccountId': 'card1',
      });
      expect(linked['id'], isNotNull);
      final sum = DebtService.summary(store, now: DateTime(2026, 12, 21));
      expect(sum.standaloneDebt, 0);
      // 总负债 = 账户负债 + 独立债务，关联账户的债务不重复计入
      expect(sum.totalDebt, sum.accountDebts);
      expect(
          DebtService.linkedToAccountLiability(
              store, store.debtAccountRaw(linked['id'] as String)!),
          isTrue);
    });
  });

  group('多币种管理', () {
    test('自定义币种增删；改汇率写历史；历史原币金额不被汇率变化修改', () {
      final store = _minimalStore();
      expect(store.addCustomCurrency(
          code: 'SGD', name: '新加坡元', symbol: 'S\$', rate: 5.4), isTrue);
      expect(store.rateOf('SGD'), 5.4);
      expect(store.baseCurrency(), 'CNY');
      expect(store.removeCustomCurrency('SGD'), isTrue);
      expect(store.customCurrencies.any((e) => e['code'] == 'SGD'), isFalse);
      expect(store.state.settings.rates.containsKey('SGD'), isFalse);
      expect(store.removeCustomCurrency('SGD'), isFalse);
      expect(store.addCustomCurrency(code: 'CNY', name: '人民币'), isFalse);

      final rec = store.addRecord(<String, dynamic>{
        'type': 'expense',
        'amount': 100.0,
        'currency': 'USD',
        'catId': 'food',
        'accountId': 'a1',
        'note': '美元消费',
        'date': '2026-12-01T10:00',
      });
      // 记账时写入当时汇率快照（1 USD = 7 CNY）
      expect(rec.currency, 'USD');
      expect(rec.amount, 100.0);
      expect(rec.raw['fxRate'], 7.0);
      expect(rec.raw['fxBaseCurrency'], 'CNY');
      expect(rec.raw['fxBaseAmount'], 700.0);

      // 修改汇率 → 历史原币金额与快照不变
      store.setRateWithHistory('USD', 7.3);
      expect(store.rateOf('USD'), 7.3);
      expect(rec.amount, 100.0);
      expect(rec.raw['fxRate'], 7.0);
      expect(rec.raw['fxBaseAmount'], 700.0);
      final hist = store.exchangeRates.where((e) => e['code'] == 'USD').toList();
      expect(hist.length, 1);
      expect((hist.first['rate'] as num).toDouble(), 7.3);
    });
  });

  group('凭证 / 健康分 / 报告 / 异常 / 预测 / 导入批次', () {
    test('凭证：新增 / 按账单查询 / 修改 / 删除', () {
      final store = _minimalStore();
      final r = store.addRecord(<String, dynamic>{
        'type': 'expense',
        'amount': 88.0,
        'catId': 'food',
        'accountId': 'a1',
        'note': '聚餐',
        'date': '2026-12-20T19:00',
      });
      final a = store.addAttachment({
        'recordId': r.id,
        'kind': 'invoice',
        'title': '餐饮发票',
        'amountCents': 8800,
        'invoiceNo': 'INV-001',
        'imagePath': '/tmp/a.jpg',
      });
      expect(store.transactionAttachments.length, 1);
      expect(store.attachmentsOfRecord(r.id).length, 1);
      expect(store.updateAttachment(a['id'] as String, {'title': '餐饮发票（改）'}),
          isTrue);
      expect(store.transactionAttachments.first['title'], '餐饮发票（改）');
      expect(store.removeAttachment(a['id'] as String), isTrue);
      expect(store.transactionAttachments, isEmpty);
      expect(store.removeAttachment('nope'), isFalse);
    });

    test('健康分历史：同月覆盖，不重复堆积', () {
      final store = _minimalStore();
      store.recordHealthScore('2026-11', 70, {'balance': 60, 'saving': 80});
      store.recordHealthScore('2026-11', 72, {'balance': 62, 'saving': 80});
      store.recordHealthScore('2026-11', 72, {'balance': 62, 'saving': 80});
      store.recordHealthScore('2026-12', 75, {'balance': 65, 'saving': 82});
      expect(store.healthScoreHistory.length, 2);
      expect(store.healthScoreHistory.first['month'], '2026-11');
      expect(store.healthScoreHistory.first['score'], 72);
      expect(store.healthScoreHistory.last['score'], 75);
    });

    test('财务报告：同 kind + period 覆盖保存；可删除', () {
      final store = _minimalStore();
      final r1 = store.saveFinancialReport(
          {'kind': 'monthly', 'period': '2026-12', 'title': 'A', 'markdown': '#1'});
      store.saveFinancialReport(
          {'kind': 'monthly', 'period': '2026-12', 'title': 'B', 'markdown': '#2'});
      store.saveFinancialReport(
          {'kind': 'monthly', 'period': '2026-11', 'title': 'C'});
      expect(store.financialReports.length, 2);
      final cur = store.financialReports
          .firstWhere((e) => e['period'] == '2026-12');
      expect(cur['title'], 'B');
      expect(cur['id'], isNot(r1['id']));
      expect(store.removeFinancialReport(cur['id'] as String), isTrue);
      expect(store.financialReports.length, 1);
      expect(store.removeFinancialReport('nope'), isFalse);
    });

    test('异常标记与阈值配置；预测快照最多保留 30 条', () {
      final store = _minimalStore();
      expect(store.anomalyConfig['largeAmountYuan'], 1000);
      store.setAnomalyConfig('largeAmountYuan', 2000);
      expect(store.anomalyConfig['largeAmountYuan'], 2000);
      store.markAnomaly('k1', 'normal');
      expect(store.anomalyMarkOf('k1'), 'normal');
      store.clearAnomalyMark('k1');
      expect(store.anomalyMarkOf('k1'), isNull);

      for (var i = 0; i < 35; i++) {
        store.recordCashflowForecast({'days': 30, 'minBalance': i.toDouble()});
      }
      expect(store.cashflowForecasts.length, 30);
      expect(store.cashflowForecasts.first['minBalance'], 34.0);
    });

    test('导入批次记录与撤销标记', () {
      final store = _minimalStore();
      final b = store.addImportBatch(
          {'source': 'csv', 'format': '通用 CSV', 'count': 2, 'recordIds': ['r1', 'r2']});
      expect(store.importBatches.length, 1);
      expect(store.markImportBatchUndone(b['id'] as String), isTrue);
      expect(store.importBatches.first['undone'], isTrue);
      expect(store.markImportBatchUndone('nope'), isFalse);
    });
  });

  group('家庭共享账本', () {
    test('成员 / 角色 / 权限：viewer 只读、私人账本未授权不可见、私人账户不可访问', () {
      final store = _sampleStore();
      final owner = store.addHouseholdMember({'name': '我', 'role': 'owner'});
      final viewer = store.addHouseholdMember({'name': '访客', 'role': 'viewer'});
      final member = store.addHouseholdMember({'name': '配偶', 'role': 'member'});
      expect(store.householdEnabled, isTrue);
      expect(store.householdMembers.length, 3);
      expect(owner['role'], 'owner');

      // 当前身份默认第一位（owner）
      expect(store.activeMemberId, owner['id']);
      expect(store.canAccessLedger('默认账本'), isTrue);

      // 私人账本：未授权成员看不到其中记录
      store.setLedgerSharing('默认账本',
          scope: 'private', ownerMemberId: owner['id'] as String);
      store.setActiveMember(member['id'] as String);
      expect(store.canAccessLedger('默认账本'), isFalse);
      expect(
          store.currentLedgerRecords().where((r) => r.ledger == '默认账本'),
          isEmpty);
      // 私人账本对所有者仍可见
      store.setActiveMember(owner['id'] as String);
      expect(store.canAccessLedger('默认账本'), isTrue);

      // 共享账本 viewer 可看不可写
      store.setLedgerSharing('默认账本', scope: 'shared');
      store.setActiveMember(viewer['id'] as String);
      expect(store.canAccessLedger('默认账本'), isTrue);
      expect(store.canEditLedger('默认账本'), isFalse);
      expect(store.activeMemberRole, 'viewer');
      store.setActiveMember(owner['id'] as String);
      expect(store.canEditLedger('默认账本'), isTrue);
    });

    test('多人编辑冲突：版本不一致不覆盖，写冲突表，裁决后可恢复', () {
      final store = _sampleStore();
      final owner = store.addHouseholdMember({'name': '我', 'role': 'owner'});
      final other = store.addHouseholdMember({'name': '配偶', 'role': 'member'});
      final r = store.addRecord(<String, dynamic>{
        'type': 'expense',
        'amount': 50.0,
        'catId': 'food',
        'accountId': 'alipay',
        'note': '晚餐',
        'date': '2026-12-20T19:00',
      });
      // 第一次编辑写入版本戳
      final first = store.editRecordVersioned(
          r.id, {'amount': 60.0, 'note': '晚餐（我改）'},
          memberId: owner['id'] as String);
      expect(first, isNotNull);
      final v1 = store.records.firstWhere((e) => e.id == r.id).raw['hhUpdatedAt'];
      expect(v1, isNotNull);

      // 另一位成员用旧版本号提交 → 冲突，不覆盖当前数据
      final stale = store.editRecordVersioned(
          r.id, {'amount': 99.0, 'note': '晚餐（对方旧版本改）'},
          baseUpdatedAt: 'stale-version', memberId: other['id'] as String);
      expect(stale, isNull);
      final cur = store.records.firstWhere((e) => e.id == r.id);
      expect(cur.amount, 60.0);
      expect(store.householdConflicts.length, 1);
      final cid = store.householdConflicts.first['id'] as String;

      // 选择保留本机：冲突标记为已解决
      expect(store.resolveHouseholdConflict(cid, 'local'), isTrue);
      expect(store.householdConflicts.first['resolved'], isTrue);
      expect(store.records.firstWhere((e) => e.id == r.id).amount, 60.0);
    });
  });

  group('桌面小组件快照（HomeWidgetBridge）', () {
    test('默认隐私遮罩：不传输真实金额，只传 **** 文案', () {
      final store = _minimalStore();
      store.addRecord(<String, dynamic>{
        'type': 'expense',
        'amount': 35.0,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'a1',
        'note': '午餐',
        'date': '2026-12-21T12:00',
      });
      final snap =
          HomeWidgetBridge.buildSnapshot(store, now: DateTime(2026, 12, 21));
      expect(snap['privacy'], isTrue);
      expect(snap['todayExpense'], isNull);
      expect(snap['monthExpense'], isNull);
      expect(snap['balance'], isNull);
      expect(snap['todayExpenseText'], '****');
      expect(snap['monthExpenseText'], '****');
      expect(snap['balanceText'], '****');
    });

    test('显式关闭遮罩才输出真实金额；hideAmounts 全局开关优先于小组件开关', () {
      final store = _minimalStore();
      store.addRecord(<String, dynamic>{
        'type': 'expense',
        'amount': 35.0,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'a1',
        'note': '午餐',
        'date': '2026-12-21T12:00',
      });
      store.state.settings.raw['widgetPrivacy'] = false;
      expect(HomeWidgetBridge.privacyEnabled(store), isFalse);
      final snap =
          HomeWidgetBridge.buildSnapshot(store, now: DateTime(2026, 12, 21));
      expect(snap['todayExpense'], 35.0);
      expect(snap['monthExpense'], 35.0);
      expect(snap['todayExpenseText'].toString().contains('35.00'), isTrue);

      // 全局「隐藏金额」开启时仍强制遮罩
      store.state.raw['hideAmounts'] = true;
      expect(HomeWidgetBridge.privacyEnabled(store), isTrue);
      final masked =
          HomeWidgetBridge.buildSnapshot(store, now: DateTime(2026, 12, 21));
      expect(masked['todayExpense'], isNull);
      expect(masked['todayExpenseText'], '****');
    });
  });
}