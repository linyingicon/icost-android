import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

/// 与 _dueHint 相同的口径，用于测试期动态算期望值
String _expectedDueHint(int dd) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final dimNow = DateTime(now.year, now.month + 1, 0).day;
  var target = DateTime(now.year, now.month, dd > dimNow ? dimNow : dd);
  if (target.isBefore(today)) {
    final next = DateTime(now.year, now.month + 1, 1);
    final dimNext = DateTime(next.year, next.month + 1, 0).day;
    target = DateTime(next.year, next.month, dd > dimNext ? dimNext : dd);
  }
  final days = target.difference(today).inDays;
  return days == 0 ? '今天还款' : '$days 天后还款';
}

/// 与 _accAmountLabel 相同的口径，用于测试期算期望值
String _expectedAmount(Account a) {
  final sub = a.subs.first;
  final amt = '${currencySymbol(sub.code)}${fmtMoney(sub.balance.abs())}';
  if (a.type == 'credit') {
    return sub.balance < 0 ? '欠款: $amt' : '金额: $amt';
  }
  return '余额: $amt';
}

void main() {
  testWidgets('记账页账户行：名称在上、左下资产类型（信用卡带还款天数）、右侧余额', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());
    final c = _c();
    final s = c.store!;
    await tester.pumpWidget(
        MaterialApp(home: EditorPage(controller: c, defaultMonth: nowMonth())));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    // 默认不选账户：点「选择账户」打开选择弹层
    await tester.tap(find.text('选择账户').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 名称行：弹层里各一个（页面 chip 此时显示「选择账户」）
    expect(find.text('支付宝'), findsOneWidget);
    expect(find.text('汇丰 Pulse 信用卡'), findsOneWidget);

    // 类型行：4 个资金账户=储蓄卡、2 个信用卡=信用卡（新的单行副标题为「类型 · 还款提示」）
    expect(find.text('储蓄卡'), findsNWidgets(4));
    expect(find.textContaining('信用卡 ·'), findsNWidgets(2));

    // 信用卡还款天数（类型右侧）
    final pulse = s.account('pulse')!;
    final cncbi = s.account('cncbi')!;
    expect(find.textContaining(_expectedDueHint(pulse.dueDay.toInt())),
        findsOneWidget);
    expect(find.textContaining(_expectedDueHint(cncbi.dueDay.toInt())),
        findsOneWidget);

    // 右侧金额：资金账户「余额:」、信用卡负欠款「欠款:」
    expect(find.text(_expectedAmount(pulse)), findsOneWidget);
    expect(find.text(_expectedAmount(cncbi)), findsOneWidget);
    final alipay = s.account('alipay')!;
    expect(find.text(_expectedAmount(alipay)), findsOneWidget);

    // 点弹层里的支付宝行仍能正常选择账户
    await tester.tap(find.text('支付宝').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('支付宝'), findsOneWidget); // 选择后 chip 显示账户名
  });

  testWidgets('支出 / 收入不显示理财账户，转账仍可选', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());
    final c = _c();
    c.store!.addAccount({
      'name': '我的基金',
      'type': 'invest',
      'balance': 1000,
    });
    c.commit();
    await tester.pumpWidget(
        MaterialApp(home: EditorPage(controller: c, defaultMonth: nowMonth())));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 支出：账户选择里没有理财账户
    await tester.tap(find.text('选择账户').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('我的基金'), findsNothing);
    await tester.tapAt(const Offset(10, 10)); // 点遮罩关闭
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 转账：仍然可以选择理财账户作为转出账户
    await tester.tap(find.text('转账'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.text('转出账户'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('我的基金'), findsOneWidget);
  });

  testWidgets('编辑没有账本字段的旧账单：账户仍然可以选', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());
    final c = _c();
    final s = c.store!;
    // 模拟旧数据：账单未写 ledger 字段，账户归属当前账本
    for (final a in s.state.accounts) {
      a.raw['ledger'] = '默认账本';
    }
    final legacy = Record(<String, dynamic>{
      'id': 'legacy',
      'type': 'expense',
      'amount': 20,
      'currency': 'CNY',
      'catId': s.state.categories.first.id,
      'accountId': 'alipay',
      'note': '旧账单',
      'date': '2026-11-20T10:00',
    });
    await tester.pumpWidget(MaterialApp(
        home: EditorPage(
            controller: c, defaultMonth: nowMonth(), record: legacy)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 点账户 chip 打开选择器：不能因为账本字段为空而一个账户都没有
    await tester.tap(find.text('支付宝').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('汇丰 Pulse 信用卡'), findsOneWidget,
        reason: '账本字段为空时应按当前账本匹配账户');
  });
}
