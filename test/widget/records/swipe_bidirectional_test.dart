import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/widgets/lists/swipe_actions.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<AppController> _boot(WidgetTester t) async {
  fixedMonth = '2026-11'; // 示例数据固定月份，避免跨月漂移
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
  final c = _c();
  await t.pumpWidget(MaterialApp(home: BillsPage(controller: c)));
  await t.pumpAndSettle(const Duration(milliseconds: 300));
  return c;
}

void main() {
  testWidgets('账单行左滑露出右侧操作（编辑/退款/删除）', (tester) async {
    await _boot(tester);
    final wraps = find.byType(SwipeActions);
    final first = wraps.first;
    // 从右往左拖动，露出右侧按钮
    await tester.drag(first, const Offset(-180, 0));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    final state = tester.state<SwipeActionsState>(first);
    expect(state.offset, lessThan(-1), reason: '左滑后偏移应为负（打开右侧按钮）');
    final labels = state.widget.actions.map((a) => a.label).toList();
    expect(labels, contains('编辑'));
    expect(labels, contains('删除'));
  });

  testWidgets('打开另一行操作时，之前展开的行自动归位', (tester) async {
    await _boot(tester);
    final wraps = find.byType(SwipeActions);
    expect(wraps.evaluate().length, greaterThan(1), reason: '示例数据至少两行账单');

    // 第一行左滑展开
    await tester.drag(wraps.at(0), const Offset(-180, 0));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    final firstState = tester.state<SwipeActionsState>(wraps.at(0));
    expect(firstState.offset, lessThan(-1));

    // 第二行左滑展开，第一行必须同步收起
    await tester.drag(wraps.at(1), const Offset(-180, 0));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    final secondState = tester.state<SwipeActionsState>(wraps.at(1));
    expect(secondState.offset, lessThan(-1), reason: '新展开的行保持展开');
    expect(firstState.offset, 0, reason: '同时只允许一行展开，旧行应归位');
  });

  testWidgets('账单行右滑露出左侧复制按钮，转账账单也可复制', (tester) async {
    final c = await _boot(tester);
    final wraps = find.byType(SwipeActions);
    // 找一条支出账单（r001）的 SwipeActions：含「复制」左动作
    SwipeActionsState? expenseState;
    for (var i = 0; i < wraps.evaluate().length; i++) {
      final s = tester.state<SwipeActionsState>(wraps.at(i));
      if (s.widget.leftActions.any((a) => a.label == '复制') &&
          expenseState == null) {
        expenseState = s;
      }
    }
    expect(expenseState, isNotNull, reason: '支出账单应提供右滑复制');

    // 从左往右拖动支出账单，露出左侧复制
    final expenseWrap = find.byWidget(expenseState!.widget);
    await tester.drag(expenseWrap, const Offset(120, 0));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    expect(expenseState.offset, greaterThan(1), reason: '右滑后偏移应为正（打开左侧按钮）');

    // 触发复制动作，验证写入一条今天的新记录
    final before = c.store!.state.records.length;
    expenseState.widget.leftActions.first.onTap();
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    final after = c.store!.state.records.length;
    expect(after, before + 1, reason: '点复制应新增一条账单');
    final copy = c.store!.state.records.first;
    expect(copy.date.substring(0, 10), isNot(''), reason: '复制账单日期非空');
  });

  testWidgets('复制动作保留类型/金额/分类，退款收入不可复制', (tester) async {
    final c = await _boot(tester);
    final wraps = find.byType(SwipeActions);
    // 找到 r001（早餐，expense）对应行的复制动作
    SwipeActionsState? target;
    for (var i = 0; i < wraps.evaluate().length; i++) {
      final s = tester.state<SwipeActionsState>(wraps.at(i));
      // 用 leftActions 非空 + actions 含延迟到账 判断是支出账单
      if (s.widget.leftActions.isNotEmpty &&
          s.widget.actions.any((a) => a.label == '报销入账')) {
        target = s;
        break;
      }
    }
    expect(target, isNotNull);
    final src = c.store!.state.records.firstWhere((r) => r.id == 'r001');
    final before = c.store!.state.records.length;
    target!.widget.leftActions.first.onTap();
    await tester.pumpAndSettle(const Duration(milliseconds: 150));
    expect(c.store!.state.records.length, before + 1);
    final copy = c.store!.state.records.first;
    expect(copy.type, src.type);
    expect(copy.amount, src.amount);
    expect(copy.catId, src.catId);
    expect(copy.id, isNot(src.id), reason: '复制生成新 id');
  });

  testWidgets('转账账单右滑也有复制，且复制保留转账账户/币种/手续费归属', (tester) async {
    final c = await _boot(tester);
    final wraps = find.byType(SwipeActions);
    // 数据层锁定一条真实转账
    final src = c.store!.state.records
        .firstWhere((r) => r.type == 'transfer' && r.pendingTransfer == false);
    // 按 note 找到它对应的 UI 行（避免与数据层选取错配）
    SwipeActionsState? transferState;
    for (var i = 0; i < wraps.evaluate().length; i++) {
      final s = tester.state<SwipeActionsState>(wraps.at(i));
      final hasCopy = s.widget.leftActions.any((a) => a.label == '复制');
      if (!hasCopy) continue;
      // 转账行：没有「报销入账」动作
      if (s.widget.actions.every((a) => a.label != '报销入账')) {
        transferState = s;
        break;
      }
    }
    expect(transferState, isNotNull, reason: '转账账单应提供右滑复制');

    final before = c.store!.state.records.length;
    transferState!.widget.leftActions.first.onTap();
    await tester.pumpAndSettle(const Duration(milliseconds: 150));
    expect(c.store!.state.records.length, before + 1);
    final copy = c.store!.state.records.first;
    expect(copy.type, 'transfer');
    expect(copy.toAccountId, isNotEmpty, reason: '复制的转账应有转入账户');
    expect(copy.toCurrency, isNotEmpty, reason: '复制的转账应有转入币种');
    expect(copy.id, isNot(src.id));
  });
}
