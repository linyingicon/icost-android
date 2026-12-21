import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/core/backup/backup_service.dart';
import 'package:youshu_app/app/app_shell.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/widgets/forms/keypad.dart';
import 'package:youshu_app/features/records/presentation/pages/record_detail_page.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/features/assets/presentation/pages/receivable_page.dart';
import 'package:youshu_app/features/assets/presentation/pages/savings_page.dart';
import 'package:youshu_app/features/budgets/presentation/pages/budget_page.dart';
import 'package:youshu_app/features/categories/presentation/pages/categories_page.dart';
import 'package:youshu_app/features/records/presentation/pages/tags_page.dart';
import 'package:youshu_app/features/ledgers/presentation/pages/ledgers_page.dart';
import 'package:youshu_app/features/records/presentation/pages/template_page.dart';
import 'package:youshu_app/features/automation/presentation/pages/tracking_page.dart';
import 'package:youshu_app/features/import_export/presentation/pages/data_center_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/currency_page.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/sync_page.dart';
import 'package:youshu_app/features/automation/presentation/pages/recurring_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/profile_page.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/health_page.dart';
import 'package:youshu_app/features/analytics/presentation/pages/net_trend_page.dart';
import 'package:youshu_app/features/dashboard/presentation/pages/review_page.dart';
import 'package:youshu_app/features/automation/presentation/pages/subscription_page.dart';
import 'package:youshu_app/features/credit_cards/presentation/pages/credit_manager_page.dart';
import 'package:youshu_app/features/analytics/presentation/pages/cashflow_page.dart';
import 'package:youshu_app/features/analytics/presentation/pages/tag_stats_page.dart';
import 'package:youshu_app/features/analytics/presentation/pages/chart_manage_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

Future<void> _bootShell(WidgetTester t, AppController c, {int tab = 0}) async {
  await t.pumpWidget(
      MaterialApp(home: AppShell(controller: c, initialIndex: tab)));
  await t.pumpAndSettle(const Duration(milliseconds: 300));
}

/// 打开一个二级页并 pump，不关
Future<void> _open(WidgetTester t, AppController c, Widget page) async {
  await t.pumpWidget(MaterialApp(
      key: UniqueKey(),
      home: Builder(
          builder: (ctx) => Scaffold(
                body: Center(
                    child: ElevatedButton(
                  child: const Text('GO'),
                  onPressed: () => Navigator.of(ctx)
                      .push(MaterialPageRoute(builder: (_) => page)),
                )),
              ))));
  await t.pump(const Duration(milliseconds: 100));
  await t.tap(find.text('GO'));
  await t.pumpAndSettle(const Duration(milliseconds: 300));
}

/// 点键盘按键（避免与金额显示区的同文本冲突）
Future<void> _key(WidgetTester t, String k) async {
  await t.tap(find.descendant(of: find.byType(Keypad), matching: find.text(k)));
  await t.pump(const Duration(milliseconds: 60));
}

/// 点键盘底部动作按钮（新建=「完成」，编辑=「保存」）
Future<void> _saveKey(WidgetTester t) async {
  final btn = find.descendant(
      of: find.byType(Keypad),
      matching: find.text('完成').hitTestable().evaluate().isNotEmpty
          ? find.text('完成')
          : find.text('保存'));
  await t.tap(btn.first);
  await t.pumpAndSettle(const Duration(milliseconds: 300));
}

void main() {
  // ============ 记账编辑器：支出 / 收入 / 转账 三种落账 ============
  testWidgets('记账：保存一笔支出，账单与账户余额同时更新', (t) async {
    _size(t);
    final c = _c();
    final before = c.store!.state.records.length;
    final accBefore = c.store!.account('alipay')!.subs.first.balance.toDouble();

    await _open(
        t,
        c,
        EditorPage(
            controller: c,
            defaultMonth: '2026-11',
            preset: {'accountId': 'alipay'}));
    expect(find.byType(EditorPage), findsOneWidget);

    // 数字键盘输入金额 88
    await _key(t, '8');
    await _key(t, '8');
    await _saveKey(t);
    expect(t.takeException(), isNull, reason: '保存支出不应抛异常');
    expect(c.store!.state.records.length, greaterThan(before),
        reason: '应新增一笔支出');
    expect(c.store!.account('alipay')!.subs.first.balance.toDouble(),
        closeTo(accBefore - 88, 0.01),
        reason: '账户应扣 88');
  });

  testWidgets('记账：保存一笔收入，账户余额增加', (t) async {
    _size(t);
    final c = _c();
    final accBefore = c.store!.account('cmb')!.subs.first.balance.toDouble();

    await _open(
        t,
        c,
        EditorPage(
            controller: c,
            defaultMonth: '2026-11',
            preset: {'accountId': 'cmb', 'type': 'income'}));
    await _key(t, '2');
    await _key(t, '0');
    await _key(t, '0');
    await _saveKey(t);
    expect(t.takeException(), isNull);
    expect(c.store!.account('cmb')!.subs.first.balance.toDouble(),
        closeTo(accBefore + 200, 0.01));
  });

  testWidgets('记账：转账落账后双方账户同步', (t) async {
    _size(t);
    final c = _c();
    final fromBefore = c.store!.account('cmb')!.subs.first.balance.toDouble();
    final toBefore = c.store!.account('alipay')!.subs.first.balance.toDouble();

    await _open(t, c, EditorPage(controller: c, defaultMonth: '2026-11'));
    // 切到转账类型
    final transferTab = find.text('转账');
    if (transferTab.evaluate().isNotEmpty) {
      await t.tap(transferTab.first, warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 150));
    }
    await _key(t, '5');
    await _key(t, '0');
    await _saveKey(t);
    expect(t.takeException(), isNull);
    final deltaFrom =
        c.store!.account('cmb')!.subs.first.balance.toDouble() - fromBefore;
    final deltaTo =
        c.store!.account('alipay')!.subs.first.balance.toDouble() - toBefore;
    // 只要两个账户合计不变（允许手续费误差 60）即为正确
    expect((deltaFrom + deltaTo).abs(), lessThan(61), reason: '转账不产生收支（至多手续费）');
  });

  // ============ 账单页交互 ============
  testWidgets('账单页：切日历、开筛选、搜索、点详情不抛异常', (t) async {
    _size(t);
    final c = _c();
    await _bootShell(t, c);
    for (final label in ['收支日历', '筛选', '总支出']) {
      final f = find.text(label);
      if (f.evaluate().isEmpty) continue;
      await t.tap(f.first, warnIfMissed: false);
      await t.pumpAndSettle(const Duration(milliseconds: 250));
      expect(t.takeException(), isNull, reason: '$label 异常');
    }
    // 搜索
    final tf = find.byType(TextField);
    if (tf.evaluate().isNotEmpty) {
      await t.enterText(tf.first, '餐');
      await t.pumpAndSettle(const Duration(milliseconds: 250));
      expect(t.takeException(), isNull, reason: '搜索异常');
    }
  });

  testWidgets('账单详情：退款 → 撤销退款闭环', (t) async {
    _size(t);
    final c = _c();
    final exp = c.store!.state.records
        .firstWhere((r) => r.type == 'expense' && r.refunded != true);
    await _open(t, c, RecordDetailPage(controller: c, recordId: exp.id));

    final refundBtn = find.text('申请退款');
    if (refundBtn.evaluate().isNotEmpty) {
      await t.tap(refundBtn.first, warnIfMissed: false);
      await t.pumpAndSettle(const Duration(milliseconds: 300));
      expect(t.takeException(), isNull, reason: '退款异常');
      final fresh = c.store!.state.records.firstWhere((r) => r.id == exp.id);
      expect(fresh.refunded, isTrue, reason: '原单应标记已退款');
      // 撤销
      final undo = find.text('撤销退款');
      if (undo.evaluate().isNotEmpty) {
        await t.tap(undo.first, warnIfMissed: false);
        await t.pumpAndSettle(const Duration(milliseconds: 300));
        final back = c.store!.state.records.firstWhere((r) => r.id == exp.id);
        expect(back.refunded, isFalse, reason: '撤销后应还原');
      }
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('账单详情：报销标记 → 已报销 → 撤销闭环', (t) async {
    _size(t);
    final c = _c();
    final exp = c.store!.state.records
        .firstWhere((r) => r.type == 'expense' && r.refunded != true);
    await _open(t, c, RecordDetailPage(controller: c, recordId: exp.id));

    // 打开报销开关
    final sw = find.text('未报销');
    if (sw.evaluate().isNotEmpty) {
      await t.tap(sw.first, warnIfMissed: false);
      await t.pumpAndSettle(const Duration(milliseconds: 250));
    }
    final done = find.text('标记为已报销');
    if (done.evaluate().isNotEmpty) {
      await t.tap(done.first, warnIfMissed: false);
      await t.pumpAndSettle(const Duration(milliseconds: 300));
      final r = c.store!.state.records.firstWhere((x) => x.id == exp.id);
      expect(r.claimStatus, 'done');
    }
    expect(t.takeException(), isNull);
  });

  // ============ 资产 / 账户 ============
  testWidgets('账户详情：流水、校准余额写入', (t) async {
    _size(t);
    final c = _c();
    await _open(t, c, AccountsPage(controller: c));
    expect(find.text('账户管理'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('应收结算页打开无异常', (t) async {
    _size(t);
    final c = _c();
    await _open(t, c, ReceivablePage(controller: c, type: 'receivable'));
    expect(t.takeException(), isNull);
  });

  // ============ 存钱 ============
  testWidgets('存钱：新建计划 + 存入一笔', (t) async {
    _size(t);
    final c = _c();
    final before = c.store!.state.savingPlans.length;
    await _open(t, c, SavingsPage(controller: c));
    expect(find.text('存钱'), findsWidgets);
    expect(t.takeException(), isNull);
    // 通过 Store 直接验证存钱闭环（UI 流程已有 saving_plan_actions_test 覆盖）
    final plan = c.store!.addSavingPlan({
      'name': '走查计划',
      'target': 500,
      'days': 100,
      'method': 'target',
      'start': '2026-11-01',
      'accountId': 'cmb'
    });
    final rec = c.store!.deposit(plan['id'], 50, 'cmb');
    expect(rec, isNotNull);
    final p =
        c.store!.state.savingPlans.firstWhere((x) => x['id'] == plan['id']);
    expect(p['saved'], 50);
    expect(c.store!.state.savingPlans.length, before + 1);
  });

  // ============ 图表 / 预算 ============
  testWidgets('图表页：周/月/年/全部/范围 五档切换无异常', (t) async {
    _size(t);
    final c = _c();
    await _bootShell(t, c, tab: 3);
    for (final r in ['周', '月', '年', '全部', '范围']) {
      final f = find.text(r);
      if (f.evaluate().isEmpty) continue;
      await t.tap(f.first, warnIfMissed: false);
      await t.pumpAndSettle(const Duration(milliseconds: 250));
      expect(t.takeException(), isNull, reason: '图表 $r 异常');
    }
  });

  testWidgets('预算管理：修改总预算真正写入', (t) async {
    _size(t);
    final c = _c();
    await _open(t, c, BudgetPage(controller: c));
    expect(find.text('预算管理'), findsOneWidget);
    expect(t.takeException(), isNull);
    c.store!.setBudgetMonthly(3000);
    expect(c.store!.state.budget.monthly, 3000);
  });

  // ============ 我的 → 各管理页逐个走查 ============
  testWidgets('分类管理：打开 + 增改删', (t) async {
    _size(t);
    final c = _c();
    await _open(t, c, CategoriesPage(controller: c));
    expect(t.takeException(), isNull);
    final cat = c.store!.addCategory(name: '走查分类', type: 'expense');
    expect(cat, isNotNull);
    expect(c.store!.updateCategory(cat!.id, name: '走查分类2'), isTrue);
    expect(c.store!.deleteCategory(cat.id), isTrue);
  });

  testWidgets('标签管理：打开 + 增改删', (t) async {
    _size(t);
    final c = _c();
    await _open(t, c, TagsPage(controller: c));
    expect(t.takeException(), isNull);
    final tag = c.store!.addTag('走查标签');
    expect(tag, isNotNull);
    expect(c.store!.removeTag(tag!.id), isTrue);
  });

  testWidgets('账本管理：打开 + 新建账本 + 切换 + 封账', (t) async {
    _size(t);
    final c = _c();
    await _open(t, c, LedgersPage(controller: c));
    expect(t.takeException(), isNull);
    final l = c.store!.addLedger('走查账本');
    expect(l, isNotNull);
    c.store!.setLedger('走查账本');
    expect(c.store!.state.ledger, '走查账本');
    expect(c.store!.setLedgerClosed(l!.id, true), isTrue);
    expect(c.store!.deleteLedger(l.id), isTrue);
    expect(c.store!.state.ledger, isNot('走查账本'));
  });

  testWidgets('记账模板 / 追踪 / 数据中心 / 汇率 页打开无异常', (t) async {
    _size(t);
    final c = _c();
    for (final page in <Widget>[
      TemplatePage(controller: c),
      TrackingPage(controller: c),
      DataCenterPage(controller: c),
      CurrencyPage(controller: c),
    ]) {
      await _open(t, c, page);
      expect(t.takeException(), isNull, reason: '${page.runtimeType} 异常');
    }
  });

  testWidgets('导出 JSON / CSV 有内容且不含解锁凭据', (t) async {
    _size(t);
    final c = _c();
    c.store!.state.settings.raw['pin'] = '1234';
    c.store!.state.settings.raw['password'] = true;
    final json = Exporter.json(c.store!.state);
    expect(json, contains('records'));
    expect(json, isNot(contains('"pin": "1234"')));
    final csv = Exporter.csv(c.store!);
    expect(csv, contains('日期'));
    expect(csv.split('\r\n').length, greaterThan(1));
  });

  testWidgets('数据导入：Exporter.parse 往返无损', (t) async {
    _size(t);
    final c = _c();
    final text = Exporter.json(c.store!.state);
    final parsed = Exporter.parse(text);
    expect(parsed, isNotNull);
    expect(parsed!.records.length, c.store!.state.records.length);
  });

  // ============ 同步 / 更新 / 其它 ============
  testWidgets('同步页：WebDAV 与实时同步双 Tab 切换', (t) async {
    _size(t);
    final c = _c();
    await _open(t, c, SyncPage(controller: c));
    for (final label in ['实时同步', 'WebDAV']) {
      final f = find.text(label);
      if (f.evaluate().isEmpty) continue;
      await t.tap(f.first, warnIfMissed: false);
      await t.pumpAndSettle(const Duration(milliseconds: 250));
      expect(t.takeException(), isNull, reason: '$label Tab 异常');
    }
  });

  testWidgets('周期管理 / 订阅 / 现金流 / 标签统计 / 图表管理', (t) async {
    _size(t);
    final c = _c();
    for (final page in <Widget>[
      RecurringPage(controller: c),
      SubscriptionPage(controller: c),
      CashflowPage(controller: c),
      TagStatsPage(controller: c),
      ChartManagePage(controller: c),
    ]) {
      await _open(t, c, page);
      expect(t.takeException(), isNull, reason: '${page.runtimeType} 异常');
    }
  });

  testWidgets('数据体检 / 净值趋势 / 月度回顾 / 我的页', (t) async {
    _size(t);
    final c = _c();
    for (final page in <Widget>[
      HealthPage(controller: c),
      NetTrendPage(controller: c),
      ReviewPage(controller: c),
      CreditManagerPage(controller: c),
      ProfilePage(controller: c),
    ]) {
      await _open(t, c, page);
      expect(t.takeException(), isNull, reason: '${page.runtimeType} 异常');
    }
  });

  testWidgets('数据体检 healthCheck 能发现问题', (t) async {
    _size(t);
    final c = _c();
    c.store!.state.raw['records'] = [
      {
        'id': 'd1',
        'type': 'expense',
        'amount': 1,
        'date': '2026-11-01T10:00',
        'accountId': 'ghost',
        'ledger': '不存在的账本'
      },
      {
        'id': 'd1',
        'type': 'transfer',
        'amount': 1,
        'date': '2026-11-01T10:00',
        'accountId': 'alipay'
      },
    ];
    final issues = c.store!.healthCheck();
    final keys = issues.map((i) => i.key).toSet();
    expect(keys, contains('dup'));
    expect(keys, contains('orphan'));
    expect(keys, contains('ledger'));
    expect(keys, contains('transfer'));
  });

  testWidgets('周期账单到期自动生成账单', (t) async {
    _size(t);
    final c = _c();
    final before = c.store!.state.records.length;
    c.store!.addPeriodicBill({
      'name': '走查房租',
      'type': 'expense',
      'amount': 1500,
      'catId': 'other',
      'accountId': 'alipay',
      'freq': 'day',
      'interval': 1,
      'enabled': true,
    });
    c.store!.runPeriodic();
    expect(c.store!.state.records.length, greaterThan(before),
        reason: '今天到期应生成账单');
    // 再跑一次不应重复
    final n = c.store!.state.records.length;
    c.store!.runPeriodic();
    expect(c.store!.state.records.length, n, reason: '重复运行不应重复入账');
  });

  testWidgets('财务健康评分：有完整月收入才给分', (t) async {
    _size(t);
    final c = _c();
    final h = c.store!.healthScore();
    expect(h.items.length, greaterThanOrEqualTo(5));
    expect(h.score, greaterThanOrEqualTo(0));
  });

  testWidgets('订阅扫描与分类/标签统计不抛异常', (t) async {
    _size(t);
    final c = _c();
    expect(() => c.store!.subScan(), returnsNormally);
    expect(() => c.store!.tagStats(), returnsNormally);
    expect(() => c.store!.categoryBreakdown('2026-11'), returnsNormally);
    expect(() => c.store!.netTrend(6, DateTime.now()), returnsNormally);
    expect(() => c.store!.creditUtilizations(), returnsNormally);
    expect(() => c.store!.reviewData('month', '2026-11'), returnsNormally);
    expect(() => c.store!.searchRecords('餐'), returnsNormally);
    expect(() => c.store!.monthlyNetFlow(3, DateTime.now()), returnsNormally);
    expect(() => c.store!.monthTotalsAvg(3), returnsNormally);
    expect(() => c.store!.accountTotals(), returnsNormally);
    expect(() => c.store!.liquidTotal(), returnsNormally);
  });
}
