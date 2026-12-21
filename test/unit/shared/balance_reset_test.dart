import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

IcostState _state() => IcostState.fromJson({
      'ledger': '默认账本',
      'accounts': <Map<String, dynamic>>[
        {
          'id': 'a1',
          'name': '零钱',
          'type': 'fund',
          'currency': 'CNY',
          'balance': -50.0,
        },
        {
          'id': 'a2',
          'name': '工资卡',
          'type': 'fund',
          'currency': 'CNY',
          'balance': 0.0,
        }
      ],
      'records': <Map<String, dynamic>>[],
      'settings': {},
      'categories': [
        {
          'id': 'c1',
          'name': '餐饮',
          'type': 'expense',
          'icon': '',
          'color': '#000000'
        }
      ],
      'tags': [],
      'ledgers': [
        {'id': 'l1', 'name': '默认账本'}
      ],
    });

void main() {
  test('删掉最后一笔账单后账户余额归零', () {
    final store = Store(_state());
    final r = store.addRecord({
      'type': 'expense',
      'amount': 100,
      'accountId': 'a1',
      'catId': 'c1',
      'date': '2026-11-30T10:00:00',
    });
    expect(store.account('a1')!.balance.toDouble(), closeTo(-150, 1e-9));

    store.deleteRecord(r.id);
    expect(store.account('a1')!.balance.toDouble(), closeTo(0, 1e-9));
  });

  test('账单还有剩余时余额保持原值', () {
    final store = Store(_state());
    final a = store.addRecord({
      'type': 'expense',
      'amount': 100,
      'accountId': 'a1',
      'catId': 'c1',
      'date': '2026-11-30T10:00:00',
    });
    store.addRecord({
      'type': 'income',
      'amount': 30,
      'accountId': 'a1',
      'catId': 'c1',
      'date': '2026-11-30T11:00:00',
    });
    store.deleteRecord(a.id);
    expect(store.account('a1')!.balance.toDouble(), closeTo(-20, 1e-9));
  });

  test('账单改到别的账户后，旧账户余额归零', () {
    final store = Store(_state());
    final r = store.addRecord({
      'type': 'expense',
      'amount': 100,
      'accountId': 'a1',
      'catId': 'c1',
      'date': '2026-11-30T10:00:00',
    });
    store.updateRecord(r.id, {
      'type': 'expense',
      'amount': 100,
      'accountId': 'a2',
      'catId': 'c1',
    });
    expect(store.account('a1')!.balance.toDouble(), closeTo(0, 1e-9));
    expect(store.account('a2')!.balance.toDouble(), closeTo(-100, 1e-9));
  });

  test('账户创建账单承载初始余额，且不计收支', () {
    final store = Store(_state());
    final acc = store.addAccount(
        {'name': '新卡', 'type': 'fund', 'balance': 500, 'openingRecord': true});
    expect(store.account(acc.id)!.balance.toDouble(), closeTo(500, 1e-9));
    final rec = store.state.records.firstWhere((r) => r.note == '账户创建');
    expect(rec.type, 'income');
    expect(rec.amount.toDouble(), closeTo(500, 1e-9));
    expect(
        store.summary(store.statRecords(store.currentLedgerRecords())).income,
        closeTo(0, 1e-9));
    store.deleteRecord(rec.id);
    expect(store.account(acc.id)!.balance.toDouble(), closeTo(0, 1e-9));
  });

  test('负债账户的初始欠款记为账户创建支出', () {
    final store = Store(_state());
    final acc = store.addAccount({
      'name': '信用卡',
      'type': 'credit',
      'balance': -2000,
      'openingRecord': true
    });
    expect(store.account(acc.id)!.balance.toDouble(), closeTo(-2000, 1e-9));
    final rec = store.state.records.firstWhere((r) => r.note == '账户创建');
    expect(rec.type, 'expense');
    expect(rec.amount.toDouble(), closeTo(2000, 1e-9));
    expect(
        store.summary(store.statRecords(store.currentLedgerRecords())).expense,
        closeTo(0, 1e-9));
  });

  test('账单删除后余额归零，删除不可恢复', () {
    final store = Store(_state());
    final r = store.addRecord({
      'type': 'expense',
      'amount': 100,
      'accountId': 'a1',
      'catId': 'c1',
      'date': '2026-11-30T10:00:00',
    });
    store.deleteRecord(r.id);
    expect(store.state.records.any((x) => x.id == r.id), isFalse);
    expect(store.account('a1')!.balance.toDouble(), closeTo(0, 1e-9));
  });

  test('初始金额为 0 也生成账户创建记录', () {
    final store = Store(_state());
    store.addAccount(
        {'name': '空账户', 'type': 'fund', 'balance': 0, 'openingRecord': true});
    final rec = store.state.records.where((r) => r.note == '账户创建').toList();
    expect(rec.length, 1);
    expect(rec.first.amount.toDouble(), 0);
  });

  test('银行卡号保存时去掉空格', () {
    final store = Store(_state());
    final acc = store.addAccount({
      'name': '招行',
      'type': 'fund',
      'balance': 0,
      'cardNo': ' 6222 0000  1111 2222 \n',
      'openingRecord': true,
    });
    expect('${acc.raw['cardNo']}', '6222000011112222');
  });

  test('分期 / 周期账单照常计入收支和预算', () {
    final store = Store(_state());
    final acc = store.addAccount(
        {'name': '现金', 'type': 'fund', 'balance': 1000, 'openingRecord': true});
    final p = store.addPeriodicBill({
      'name': '房租',
      'amount': 100,
      'type': 'expense',
      'accountId': acc.id,
      'catId': 'c1',
      'freq': 'month',
      'day': 1,
    });
    final rec = store.runPeriodicBillNow('${p['id']}')!;
    expect(rec.excludeFromStats, isFalse);
    expect(rec.excludeFromBudget, isFalse);
    // 记一笔里手动记的账单同样默认计入
    final manual = store.addRecord({
      'type': 'expense',
      'amount': 50,
      'accountId': acc.id,
      'catId': 'c1',
      'date': '2026-11-30T10:00:00',
      'excludeFromStats': false,
      'excludeFromBudget': false,
    });
    expect(manual.excludeFromStats, isFalse);
    // 系统账单仍然不计入
    final adjust = store.addBalanceAdjustment(acc, 'CNY', 600)!;
    expect(adjust.excludeFromStats, isTrue);
    expect(adjust.excludeFromBudget, isTrue);
  });

  test('改账户信息时改余额，只记一条余额调整', () {
    final store = Store(_state());
    final acc = store.addAccount({'name': '钱包', 'type': 'fund', 'balance': 0});
    store.applyBalanceTargets(acc, {'CNY': 300});
    expect(store.account(acc.id)!.balance.toDouble(), closeTo(300, 1e-9));
    final rec = store.state.records.firstWhere((r) => r.note == '余额调整');
    expect(rec.amount.toDouble(), closeTo(300, 1e-9));
    expect(
        store.summary(store.statRecords(store.currentLedgerRecords())).income,
        closeTo(0, 1e-9));
  });

  test('老数据的余额调整 / 账户创建补标记后不计收支和预算', () {
    final store = Store(_state());
    // 模拟早期版本留下的两条系统账单：没有 exclude 标记
    (store.state.raw['records'] as List).addAll(<Map<String, dynamic>>[
      {
        'id': 'old_adjust',
        'type': 'expense',
        'amount': 300.0,
        'currency': 'CNY',
        'catId': '',
        'accountId': 'a1',
        'note': '余额调整',
        'date': '2026-11-30T10:00:00',
        'ledger': '默认账本',
      },
      {
        'id': 'old_open',
        'type': 'income',
        'amount': 500.0,
        'currency': 'CNY',
        'catId': '',
        'accountId': 'a2',
        'note': '账户创建',
        'date': '2026-11-30T09:00:00',
        'ledger': '默认账本',
      },
    ]);
    // 老数据会被计入收支/预算
    final before =
        store.summary(store.statRecords(store.currentLedgerRecords()));
    expect(before.expense, greaterThan(0));

    expect(store.normalizeSystemRecordFlags(), isTrue);
    final recs = store.currentLedgerRecords();
    expect(store.summary(store.statRecords(recs)).expense, closeTo(0, 1e-9));
    expect(store.summary(store.statRecords(recs)).income, closeTo(0, 1e-9));
    // 预算口径同样排除
    expect(store.budgetSpendRecords(recs), isEmpty);
    // 再跑一次不重复修改
    expect(store.normalizeSystemRecordFlags(), isFalse);
  });
}
