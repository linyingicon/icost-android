import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';

AppController _c() {
  fixedMonth = '2026-11'; // 示例数据固定在 2026-11，避免跨月漂移
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  // ============ P0：编辑带关联收入的账单不丢数据 ============
  test('P0：改关联支出为收入类型，原单更新且不覆盖其他账单', () {
    final c = _c();
    final s = c.store!;
    final exp = s.addRecord({
      'type': 'expense',
      'amount': 100,
      'catId': 'other',
      'accountId': 'alipay',
      'note': 'P0原单',
      'date': '2026-11-20T10:00',
    });
    final income = s.refundRecord(exp.id)!;
    expect(s.state.records.where((r) => r.linkId == exp.id).length, 1);

    final before = s.state.records.length;
    final other =
        s.state.records.firstWhere((r) => r.id != exp.id && r.id != income.id);
    final otherNote = other.note;

    // 编辑原单并改成收入 → 级联删关联收入后下标已变化
    final next = s.updateRecord(exp.id, {
      'type': 'income',
      'amount': 100,
      'catId': 'salary',
      'accountId': 'alipay',
      'note': 'P0改收入',
      'date': '2026-11-20T10:00',
    });
    expect(next, isNotNull);
    // 关联收入被级联删除，总数 -1
    expect(s.state.records.length, before - 1);
    // 原单确实更新
    final updated = s.state.records.firstWhere((r) => r.id == exp.id);
    expect(updated.type, 'income');
    expect(updated.note, 'P0改收入');
    // 其他账单未被错误覆盖
    final otherNow = s.state.records.firstWhere((r) => r.id == other.id);
    expect(otherNow.note, otherNote);
    expect(s.state.records.any((r) => r.id == income.id), isFalse);
  });

  test('P0：删除关联收入的路径不破坏记录列表', () {
    final c = _c();
    final s = c.store!;
    final exp = s.addRecord({
      'type': 'expense',
      'amount': 50,
      'catId': 'other',
      'accountId': 'alipay',
      'note': 'P0b原单',
      'date': '2026-11-21T10:00',
    });
    s.refundRecord(exp.id);
    final ids = s.state.records.map((r) => r.id).toSet();
    // 改金额（仍为支出）→ 关联收入金额同步
    final next = s.updateRecord(exp.id, {
      'type': 'expense',
      'amount': 80,
      'catId': 'other',
      'accountId': 'alipay',
      'note': 'P0b原单',
      'date': '2026-11-21T10:00',
    });
    expect(next, isNotNull);
    // ID 集合不变（没有错删）
    expect(s.state.records.map((r) => r.id).toSet(), ids);
    final linked = s.state.records.firstWhere((r) => r.linkId == exp.id);
    expect(linked.amount, 80, reason: '关联退款收入金额应跟随原单');
  });

  // ============ P1：编辑存钱关联转账，进度与明细同步 ============
  test('P1：编辑存入转账金额，saved 与 deposits 同步更新', () {
    final c = _c();
    final s = c.store!;
    final plan = s.addSavingPlan({
      'name': 'P1计划',
      'target': 1000,
      'days': 100,
      'method': 'target',
      'start': '2026-11-01',
      'accountId': 'cmb'
    });
    final rec = s.deposit(plan['id'], 100, 'cmb')!;
    expect(
        s.state.savingPlans.firstWhere((p) => p['id'] == plan['id'])['saved'],
        100);

    final next = s.updateRecord(rec.id, {
      'type': 'transfer',
      'amount': 200,
      'accountId': 'cmb',
      'toAccountId': 'saving',
      'note': '存入 · P1计划',
      'date': rec.date,
    });
    expect(next, isNotNull);
    final p = s.state.savingPlans.firstWhere((x) => x['id'] == plan['id']);
    expect(p['saved'], 200, reason: 'saved 应跟随编辑后的金额');
    final dep = (p['deposits'] as List).first as Map;
    expect(dep['amount'], 200, reason: 'deposits 明细金额应同步');
  });

  test('P1：存入转账改成普通支出，解除关联并回退进度', () {
    final c = _c();
    final s = c.store!;
    final plan = s.addSavingPlan({
      'name': 'P1b计划',
      'target': 1000,
      'days': 100,
      'method': 'target',
      'start': '2026-11-01',
      'accountId': 'cmb'
    });
    final rec = s.deposit(plan['id'], 100, 'cmb')!;
    expect(
        s.state.savingPlans.firstWhere((p) => p['id'] == plan['id'])['saved'],
        100);

    final next = s.updateRecord(rec.id, {
      'type': 'expense',
      'amount': 100,
      'catId': 'other',
      'accountId': 'cmb',
      'note': '改成消费',
      'date': rec.date,
    });
    expect(next, isNotNull);
    expect(next!.raw['savingPlanId'], isNull, reason: '非转账应解除存钱关联');
    final p = s.state.savingPlans.firstWhere((x) => x['id'] == plan['id']);
    expect(p['saved'], 0, reason: '进度应回退');
    expect((p['deposits'] as List), isEmpty, reason: 'deposits 明细应移除');
  });

  test('P1：删除存入转账回退进度并移除明细', () {
    final c = _c();
    final s = c.store!;
    final plan = s.addSavingPlan({
      'name': 'P1c计划',
      'target': 1000,
      'days': 100,
      'method': 'target',
      'start': '2026-11-01',
      'accountId': 'cmb'
    });
    final rec = s.deposit(plan['id'], 100, 'cmb')!;
    expect(s.deleteRecord(rec.id), isTrue);
    final p = s.state.savingPlans.firstWhere((x) => x['id'] == plan['id']);
    expect(p['saved'], 0);
    expect((p['deposits'] as List), isEmpty);
  });

  // ============ 多币种显示口径 ============
  testWidgets('账单行：外币账单显示原币金额 + 原币符号', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1.0;
    addTearDown(() => t.view.reset());
    final c = _c();
    // 注入一笔 USD 账单（假设汇率 7.2）
    c.store!.state.settings.raw['rates'] = {'USD': 7.2};
    c.store!.addRecord({
      'type': 'expense',
      'amount': 10.0,
      'currency': 'USD',
      'catId': 'other',
      'accountId': 'alipay',
      'note': '外币测试',
      'date': '2026-11-25T10:00',
    });
    await t.pumpWidget(MaterialApp(home: BillsPage(controller: c)));
    await t.pumpAndSettle(const Duration(milliseconds: 300));
    expect(t.takeException(), isNull);
    // 原币 10.00 配 $ 符号，而不是折合后的 72.00 配 $
    expect(find.textContaining(r'$10.00'), findsWidgets, reason: '应显示原币金额');
    expect(find.textContaining(r'$72.00'), findsNothing,
        reason: '不应把折合金额配原币符号');
    // 副行显示折合金额（本位币 ¥）
    expect(find.textContaining('折合'), findsWidgets);
  });

  testWidgets('账户流水：外币记录按账户币种换算并配对符号', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1.0;
    addTearDown(() => t.view.reset());
    final c = _c();
    c.store!.state.settings.raw['rates'] = {'USD': 7.2};
    // USD 账户中记一笔 USD 收入
    c.store!.addAccount({
      'name': 'USD钱包',
      'balance': 0,
      'type': 'fund',
      'currency': 'USD',
      'multiCur': true,
      'subs': [
        {'code': 'USD', 'balance': 0},
      ]
    });
    final usdAcc = c.store!.state.accounts.firstWhere((a) => a.name == 'USD钱包');
    c.store!.addRecord({
      'type': 'income',
      'amount': 10.0,
      'currency': 'USD',
      'catId': 'salary',
      'accountId': usdAcc.id,
      'note': '美元收入',
      'date': '2026-11-25T10:00',
    });
    await t.pumpWidget(
        MaterialApp(home: AccountDetailPage(controller: c, account: usdAcc)));
    await t.pumpAndSettle(const Duration(milliseconds: 300));
    expect(t.takeException(), isNull);
    // 账户流水行应显示 +$10.00（账户币种 USD）
    expect(find.textContaining(r'+$10.00'), findsWidgets,
        reason: '流水应显示账户币种金额与符号');
  });
}
