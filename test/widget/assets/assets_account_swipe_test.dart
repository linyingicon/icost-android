import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/assets/presentation/pages/assets_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/widgets/lists/swipe_actions.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void _size(WidgetTester t) {
  // 资产页 children 走 Sliver 懒加载，加大视口让所有分组同时构建，
  // 避免滚动到中部后顶部分组被回收导致分组断言不稳定。
  t.view.physicalSize = const Size(390, 2600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  testWidgets('资金账户行支持左滑，露出编辑/隐藏/删除三个操作', (tester) async {
    _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AssetsPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 资产页账户行现在是 SwipeActions
    final first = find.byType(SwipeActions).first;
    expect(first, findsOneWidget, reason: '资金账户行应使用 SwipeActions');

    await tester.drag(first, const Offset(-180, 0));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));

    final state = tester.state<SwipeActionsState>(first);
    expect(state.offset, lessThan(-1), reason: '账户行应左滑打开');

    // 左滑后露出三个操作按钮
    expect(find.text('编辑'), findsWidgets);
    expect(find.text('隐藏'), findsWidgets);
    expect(find.text('删除'), findsWidgets);
  });

  testWidgets('账户行内容层有不透明背景，静止时编辑/删除按钮不会透出压住金额', (tester) async {
    _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AssetsPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 所有账户行的 SwipeActions 都必须声明不透明背景色，
    // 否则底层滑动按钮会透过透明内容层显示，与金额文字重叠（用户反馈的「图标重叠」）。
    for (final sa
        in tester.widgetList<SwipeActions>(find.byType(SwipeActions))) {
      expect(sa.backgroundColor, isNotNull,
          reason: '账户行内容层必须设置不透明背景，避免滑动按钮透出与金额重叠');
      expect(sa.backgroundColor!.alpha, 255, reason: '背景色必须完全不透明');
    }
  });

  testWidgets('信用卡行左滑多一个还款按钮，点击进入还款流程', (tester) async {
    _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AssetsPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final rowTxt = find.text('汇丰 Pulse 信用卡');
    await tester.scrollUntilVisible(rowTxt, 260,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    final row =
        find.ancestor(of: rowTxt.first, matching: find.byType(SwipeActions));
    expect(row, findsOneWidget, reason: '信用卡行应使用 SwipeActions');
    await tester.drag(row, const Offset(-260, 0));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));

    final repayBtn = find.descendant(of: row, matching: find.text('还款'));
    expect(repayBtn, findsOneWidget, reason: '信用卡左滑应有还款按钮');

    await tester.tap(repayBtn);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    // 多币种香港卡先选还款币种
    expect(find.text('用哪个币种还款'), findsOneWidget);
  });

  testWidgets('资金账户左滑没有还款按钮', (tester) async {
    _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AssetsPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final rowTxt = find.text('招商银行').first;
    final row = find.ancestor(of: rowTxt, matching: find.byType(SwipeActions));
    await tester.drag(row, const Offset(-180, 0));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    expect(find.descendant(of: row, matching: find.text('还款')), findsNothing);
  });

  testWidgets('资金账户左滑「隐藏」真实生效：账户从资产页消失并写入 hidden', (tester) async {
    _size(tester);
    final c = _c();
    final store = c.store!;
    // 取第一个可见资金账户（招商银行）
    final targetId = 'cmb';
    expect(store.state.accounts.firstWhere((a) => a.id == targetId).hidden,
        isFalse);

    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AssetsPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 找到「招商银行」所在行的 SwipeActions 并左滑
    final rowTxt = find.text('招商银行').first;
    final row = find.ancestor(
      of: rowTxt,
      matching: find.byType(SwipeActions),
    );
    expect(row, findsOneWidget, reason: '招商银行账户行应可左滑');
    await tester.drag(row, const Offset(-180, 0));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));

    // 点「隐藏」按钮：限定在招商银行那一行的 SwipeActions 内
    final hideBtn = find.descendant(
      of: row,
      matching: find.text('隐藏'),
    );
    expect(hideBtn, findsOneWidget, reason: '目标行应有一个隐藏按钮');
    await tester.tap(hideBtn);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    // 确认对话框里点「隐藏」
    final confirm = find.widgetWithText(TextButton, '隐藏');
    expect(confirm, findsOneWidget, reason: '点隐藏应弹出确认框');
    await tester.tap(confirm);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final acc = store.state.accounts.firstWhere((a) => a.id == targetId);
    expect(acc.hidden, isTrue, reason: '左滑隐藏后账户应写入 hidden=true');
    // 资产页不再显示该账户
    expect(find.text('招商银行'), findsNothing, reason: '隐藏后账户应从资产页消失');
  });

  testWidgets('理财账户单独成组，不再并入资金账户', (tester) async {
    _size(tester);
    final c = _c();
    c.store!.addAccount(<String, dynamic>{
      'name': '我的基金',
      'type': 'invest',
      'icon': 'svg:fund',
      'balance': 1000,
      'currency': 'CNY',
    });
    c.commit();
    expect(c.store!.state.accounts.any((a) => a.name == '我的基金'), isTrue);
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AssetsPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    // 理财分组在页面下方，先滚动到新账户再断言分组结构
    await tester.scrollUntilVisible(find.text('我的基金'), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    // 分组标题（13 号），与账户行副标题（10.5 号）区分
    final investTitle = find.byWidgetPredicate(
        (w) => w is Text && w.data == '理财账户' && w.style?.fontSize == 13);
    final cashTitle = find.byWidgetPredicate(
        (w) => w is Text && w.data == '资金账户' && w.style?.fontSize == 13);
    expect(cashTitle, findsOneWidget);
    expect(investTitle, findsOneWidget, reason: '理财账户应是独立分组');
    expect(tester.getTopLeft(investTitle).dy,
        greaterThan(tester.getTopLeft(cashTitle).dy),
        reason: '理财账户分组排在资金账户之后');
    expect(find.text('我的基金'), findsOneWidget);
  });

  testWidgets('五个类别各自独立成组：充值账户不再并入资金账户', (tester) async {
    _size(tester);
    final c = _c();
    c.store!.addAccount(<String, dynamic>{
      'name': '微信零钱',
      'type': 'recharge',
      'balance': 520,
      'currency': 'CNY',
    });
    c.store!.addAccount(<String, dynamic>{
      'name': '我的基金',
      'type': 'invest',
      'balance': 1000,
      'currency': 'CNY',
    });
    c.commit();
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AssetsPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.scrollUntilVisible(find.text('微信零钱'), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    // 分组标题（13 号），与账户行副标题（10.5 号）区分
    Finder title(String t) => find.byWidgetPredicate(
        (w) => w is Text && w.data == t && w.style?.fontSize == 13);
    // 顺序与命名与「选择账户类型」的五个大类一致
    final order = ['资金账户', '信用账户', '充值账户', '理财账户', '积分账户'];
    double? prev;
    for (final t in order) {
      expect(title(t), findsOneWidget, reason: '$t 应是独立分组');
      final dy = tester.getTopLeft(title(t)).dy;
      if (prev != null) {
        expect(dy, greaterThan(prev), reason: '$t 应排在上一组之后');
      }
      prev = dy;
    }
    expect(find.text('微信零钱'), findsOneWidget, reason: '充值账户应在自己的分组内');
    expect(find.text('我的基金'), findsOneWidget);
  });

  testWidgets('外币账户行按账户币种显示金额，并标注折合本币', (tester) async {
    _size(tester);
    final c = _c();
    final hsbc = c.store!.account('hsbc')!;
    final own = c.store!.accTotalIn(hsbc);
    final base = c.store!.accTotalBase(hsbc);
    expect((own - base).abs(), greaterThan(0.01), reason: '样例应存在汇率差');

    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AssetsPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 主金额用港币展示（账户自身币种）
    expect(
        find.text('${symbolOf(hsbc.currency)}${fmtMoney(own)}'), findsWidgets);
    // 折合本币用小字标注，便于和净资产/分组合计对照
    expect(find.text('≈ ${symbolOf(c.store!.baseCurrency())}${fmtMoney(base)}'),
        findsWidgets);
  });
}
