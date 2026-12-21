import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';

Store _store() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  return Store(IcostState.fromJson(d));
}

AppController _controller() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Account _receivable(Store s) => s.addAccount({
      'name': 'AA 待收',
      'type': 'receivable',
      'currency': 'CNY',
      'balance': 0,
    });

Map<String, dynamic> _payload(Store s, String payerId, String recId,
        {int people = 3,
        String mode = 'even',
        List<double>? shares,
        String note = '聚餐'}) =>
    {
      'type': 'expense',
      'amount': 300,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': payerId,
      'note': note,
      'date': '2026-12-03T12:00',
      'fee': 6,
      'discount': 30,
      'aa': {
        'people': people,
        'names': ['小王', '小李'],
        'mode': mode,
        if (shares != null) 'shares': shares,
        'receivableAccountId': recId,
      },
    };

void main() {
  test('3 人均分：主账单 100、费 2、优惠 10、代付 184，账户净扣 276', () {
    final s = _store();
    final payer = s.account('alipay')!;
    final before = s.accTotalIn(payer, s.accMain(payer));
    final recAcc = _receivable(s);

    final rec = s.addRecord(_payload(s, payer.id, recAcc.id));

    expect(rec.amount, 100);
    expect(rec.fee, 2);
    expect(rec.discount, 10);

    final extras =
        s.state.records.where((r) => r.companionOf == rec.id).toList();
    expect(extras.length, 2);
    final feeRec = extras.firstWhere((e) => e.note == '手续费');
    final discountRec = extras.firstWhere((e) => e.note == '优惠');
    expect(feeRec.type, 'expense');
    expect(feeRec.amount, 2);
    expect(discountRec.type, 'income');
    expect(discountRec.amount, 10);

    final bill = s.aaOf(rec)!;
    expect(bill['total'], 276);
    expect(bill['people'], 3);
    expect(s.aaUnpaid(bill), 184);

    final transfer =
        s.state.records.firstWhere((r) => r.raw['aaTransfer'] == true);
    expect(transfer.type, 'transfer');
    expect(transfer.amount, 184);
    expect(transfer.excludeFromStats, true);
    expect(transfer.excludeFromBudget, true);

    // 垫付账户净扣 = 100 + 2 − 10 + 184 = 276
    expect(s.accTotalIn(payer, s.accMain(payer)), closeTo(before - 276, 0.01));
    // 应收账户 +184
    expect(s.accTotalIn(recAcc, s.accMain(recAcc)), closeTo(184, 0.01));

    // 我的净支出 = 100 + 2 − 10 = 92（支出 102、优惠收入 10）
    final group = s.state.records
        .where((r) => r.id == rec.id || r.companionOf == rec.id)
        .toList();
    final sum = s.summary(group);
    expect(sum.expense, 102);
    expect(sum.income, 10);
    expect(sum.balance, -92);
  });

  test('自定义本金份额 100/150/50，费折仍人均', () {
    final s = _store();
    final payer = s.account('alipay')!;
    final recAcc = _receivable(s);
    final rec = s.addRecord(_payload(s, payer.id, recAcc.id,
        mode: 'custom', shares: [100, 150, 50]));

    expect(rec.amount, 100);
    final bill = s.aaOf(rec)!;
    final parts = bill['participants'] as List;
    expect(parts[0]['share'], 142); // 150 + 2 − 10
    expect(parts[1]['share'], 42); // 50 + 2 − 10
    expect(s.aaUnpaid(bill), 184);
    expect(bill['myShare'], 92);
  });

  test('部分收款、收齐结清、删除收款回退已收', () {
    final s = _store();
    final payer = s.account('alipay')!;
    final recAcc = _receivable(s);
    final rec = s.addRecord(_payload(s, payer.id, recAcc.id));
    final bill = s.aaOf(rec)!;
    final aaId = '${bill['id']}';

    final t1 = s.payAa(aaId, 0, 50, payer.id)!;
    expect(bill['participants'][0]['paid'], 50);
    expect(s.aaUnpaid(bill), 134);
    expect(s.accTotalIn(recAcc, s.accMain(recAcc)), closeTo(134, 0.01));
    expect(s.aaReceivableDone(recAcc), false);

    // 超出剩余部分自动截断到 92
    s.payAa(aaId, 0, 999, payer.id);
    expect(bill['participants'][0]['paid'], 92);
    expect(bill['status'], 'open');

    s.payAa(aaId, 1, 92, payer.id);
    expect(s.aaUnpaid(bill), 0);
    expect(bill['status'], 'settled');
    expect(s.accTotalIn(recAcc, s.accMain(recAcc)), closeTo(0, 0.01));
    // 收齐后「AA 待收」记录结束，不再出现在应收列表
    expect(s.aaReceivableDone(recAcc), true);

    // 收款转账不计收支
    expect(t1.excludeFromStats, true);
    expect(t1.excludeFromBudget, true);

    // 删除一笔收款：已收回退 50，状态回到未结清
    expect(s.deleteRecord(t1.id), true);
    expect(bill['participants'][0]['paid'], 42);
    expect(bill['status'], 'open');
    expect(s.aaReceivableDone(recAcc), false);
  });

  test('编辑 AA 整组重建且主账单 ID 不变', () {
    final s = _store();
    final payer = s.account('alipay')!;
    final recAcc = _receivable(s);
    final rec = s.addRecord(_payload(s, payer.id, recAcc.id));
    final oldBillId = '${s.aaOf(rec)!['id']}';

    final payload = _payload(s, payer.id, recAcc.id, people: 2, note: '改 2 人')
      ..['aaForm'] = true;
    payload['aa'] = {
      'people': 2,
      'names': ['小王'],
      'mode': 'even',
      'receivableAccountId': recAcc.id,
    };
    final upd = s.updateRecord(rec.id, payload)!;

    expect(upd.id, rec.id);
    expect(upd.amount, 150);
    expect(s.state.records.where((r) => r.companionOf == rec.id).length, 2);
    expect(s.state.records.where((r) => r.raw['aaTransfer'] == true).length, 1);
    final bill = s.aaOf(upd)!;
    expect(bill['ownerRecordId'], rec.id);
    expect(bill['id'] != oldBillId, true);
    expect(bill['people'], 2);
    expect(s.aaUnpaid(bill), 138); // 150 + 3 − 15
  });

  test('删除 AA 整组：余额还原、元数据清理、删除不可恢复', () {
    final s = _store();
    final payer = s.account('alipay')!;
    final before = s.accTotalIn(payer, s.accMain(payer));
    final recAcc = _receivable(s);
    final rec = s.addRecord(_payload(s, payer.id, recAcc.id));
    final aaId = '${s.aaOf(rec)!['id']}';

    expect(s.deleteRecord(rec.id), true);
    expect(s.aaBill(aaId), isNull);
    expect(s.state.records.any((r) => r.raw['aaId'] == aaId), false);
    expect(s.accTotalIn(payer, s.accMain(payer)), closeTo(before, 0.01));
    expect(s.accTotalIn(recAcc, s.accMain(recAcc)), closeTo(0, 0.01));
  });

  testWidgets('记账页 AA 入口：设置后保存生成 AA 账单', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _controller();
    final s = c.store!;
    final payer = s.account('alipay')!;
    s.addAccount({
      'name': 'AA 待收',
      'type': 'receivable',
      'currency': 'CNY',
      'balance': 0,
    });

    await tester.pumpWidget(MaterialApp(
      home: EditorPage(
        controller: c,
        defaultMonth: '2026-12',
        preset: {'accountId': payer.id, 'amount': 300, 'catId': 'food'},
      ),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.text('AA'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('AA 账单'), findsOneWidget);

    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('AA 2人'), findsOneWidget);

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final bill = s.aaBills.first;
    expect(bill['people'], 2);
    expect(bill['participants'][0]['share'], 150);
    final main = s.state.records
        .firstWhere((r) => '${r.raw['aaId']}' == '${bill['id']}');
    expect(main.amount, 150);
  });

  testWidgets('AA 弹层：自定义份额可输入、汇总实时更新、确定可关闭', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _controller();
    final s = c.store!;
    final payer = s.account('alipay')!;
    // 清掉示例数据里的应收账户，验证「无应收账户时自动创建」
    (s.state.raw['accounts'] as List)
        .removeWhere((e) => e is Map && '${e['type']}' == 'receivable');

    await tester.pumpWidget(MaterialApp(
      home: EditorPage(
        controller: c,
        defaultMonth: '2026-12',
        preset: {'accountId': payer.id, 'amount': 300, 'catId': 'food'},
      ),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.text('AA'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 切到自定义：应自动预填均分结果，我 150、好友 150
    await tester.tap(find.text('自定义份额'));
    await tester.pumpAndSettle();
    final otherShare = find.byKey(const ValueKey('aa_share_1'));
    expect(otherShare, findsOneWidget);
    expect(find.text('150.00'), findsWidgets);

    // 把好友份额改成 200：我的份额自动变 100，汇总实时更新
    await tester.enterText(otherShare, '200');
    await tester.pumpAndSettle();
    expect(find.text('¥100.00'), findsWidgets);
    expect(find.text('¥200.00'), findsWidgets);

    // 没有应收账户时，确定会自动创建
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('AA 2人'), findsOneWidget);
    final recAcc = s.state.accounts.firstWhere((a) => a.type == 'receivable');
    expect(recAcc.name, 'AA 待收');

    // 完成保存后应落账
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    final bill = s.aaBills.last;
    expect(bill['receivableAccountId'], recAcc.id);
    expect(s.state.records.any((r) => r.raw['aaTransfer'] == true), true);
  });
}
