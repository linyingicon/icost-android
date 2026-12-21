import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/features/records/presentation/widgets/record_face.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  fixedMonth = '2026-11';

  // ---- 任务54：账单界面消费积分统一为整数分口径 ----
  testWidgets('账单界面消费积分显示整数分，与账单详情总积分口径一致', (t) async {
    t.view.physicalSize = const Size(800, 1400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(() => t.view.reset());
    final c = _c();
    final s = c.store!;
    // 精确积分 295.6，整数分应为 295
    (s.state.raw['records'] as List).insert(0, {
      'id': 'rc_bill_unify',
      'type': 'expense',
      'amount': 5899,
      'currency': 'HKD',
      'catId': 'food',
      'accountId': 'hsbc',
      'note': '积分口径统一测试',
      'date': '2026-11-10T12:00',
      'rcPoints': 295.6,
      'rcPostPoints': 295,
      'rcRate': 2.4,
      'rcSubCurrency': 'HKD',
      'tagIds': <String>[],
      'ledger': s.state.ledger,
    });
    c.commit();

    await t.pumpWidget(MaterialApp(home: BillsPage(controller: c)));
    await t.pumpAndSettle(const Duration(milliseconds: 300));

    // 显示整数分 295，不能出现精确小数 295.60
    expect(find.textContaining('积分 +295 分'), findsOneWidget,
        reason: '账单界面应显示整数分，与账单详情「总积分」一致');
    expect(find.textContaining('295.60'), findsNothing,
        reason: '账单界面不能再显示精确小数积分');
  });

  // ---- 任务55：储蓄卡转信用卡统一显示为还款 ----
  test('储蓄卡→信用卡的转账 recordFace 显示为还款，信用卡互转仍为转账', () {
    final c = _c();
    final s = c.store!;

    // 储蓄卡(alipay, fund) → 信用卡(pulse, credit) = 还款
    final repay = Record.fromJson({
      'id': 'repay_unify',
      'type': 'transfer',
      'amount': 1000,
      'currency': 'HKD',
      'accountId': 'alipay',
      'toAccountId': 'pulse',
      'note': '',
      'date': '2026-11-10T12:00',
      'ledger': s.state.ledger,
    });
    expect(recordFace(s, repay).name, '还款');

    // 信用卡(pulse) → 储蓄卡(alipay)：溢缴款转出，不算还款
    final withdraw = Record.fromJson({
      'id': 'card_withdraw',
      'type': 'transfer',
      'amount': 500,
      'currency': 'HKD',
      'accountId': 'pulse',
      'toAccountId': 'alipay',
      'note': '',
      'date': '2026-11-11T12:00',
      'ledger': s.state.ledger,
    });
    expect(recordFace(s, withdraw).name, '转账');

    // 信用卡(pulse) → 信用卡(cncbi)：卡间互转，不算还款
    final card2card = Record.fromJson({
      'id': 'card2card',
      'type': 'transfer',
      'amount': 500,
      'currency': 'HKD',
      'accountId': 'pulse',
      'toAccountId': 'cncbi',
      'note': '',
      'date': '2026-11-12T12:00',
      'ledger': s.state.ledger,
    });
    expect(recordFace(s, card2card).name, '转账');
  });

  testWidgets('账单界面储蓄卡→信用卡转账显示还款而非转账', (t) async {
    t.view.physicalSize = const Size(800, 1400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(() => t.view.reset());
    final c = _c();
    final s = c.store!;
    (s.state.raw['records'] as List).insert(0, {
      'id': 'repay_bill_unify',
      'type': 'transfer',
      'amount': 1000,
      'currency': 'HKD',
      'accountId': 'alipay',
      'toAccountId': 'pulse',
      'note': '', // note 为空，标题走 face.name
      'date': '2026-11-10T12:00',
      'tagIds': <String>[],
      'ledger': s.state.ledger,
    });
    c.commit();

    await t.pumpWidget(MaterialApp(home: BillsPage(controller: c)));
    await t.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('还款'), findsWidgets, reason: '账单界面储蓄卡→信用卡应显示还款');
    // 筛选条本身含「转账」筛选项（13 号字），不能据此判定记录的 face。
    // 只需保证账单明细标题（16 号字）不把这笔还款显示成「转账」。
    final detailTitles = t
        .widgetList<Text>(find.text('转账'))
        .where((w) => (w.style?.fontSize ?? 0) >= 15);
    expect(detailTitles, isEmpty, reason: '储蓄卡→信用卡的明细标题不应显示转账（应显示还款）');
  });
}
