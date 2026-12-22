import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/assets/presentation/pages/assets_page.dart';

AppController _controller() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  d['records'] = [];
  d['accounts'] = [
    {
      'id': 'fund1',
      'name': '招商银行储蓄卡 (8821)',
      'type': 'fund',
      'currency': 'CNY',
      'balance': 125000.5,
    },
    {
      'id': 'c1',
      'name': '建设银行信用卡 (3748)',
      'type': 'credit',
      'currency': 'CNY',
      'balance': -3161.04,
      'limit': 16000,
      'dueDay': 16,
      'billDay': 5,
    },
    {
      'id': 'c2',
      'name': '交通银行信用卡 (2862)',
      'type': 'credit',
      'currency': 'CNY',
      'balance': -7965.08,
      'limit': 8000,
      'dueDay': 23,
      'billDay': 10,
    },
    {
      'id': 'c3',
      'name': '中信银行(国际)信用卡 人民币 (0095)',
      'type': 'credit',
      'currency': 'CNY',
      'balance': 0,
      'limit': 5000,
      'dueDay': 18,
      'billDay': 8,
    },
  ];
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  testWidgets('资产页账户行：长名单行 + 尾号进副标题、零欠款中性灰、已用占比无溢出',
      (tester) async {
    _size(tester);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: AssetsPage(controller: _controller()))),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 名称主体只留账户名，尾号放到副标题，不再有灰底尾号标签
    expect(find.text('建设银行信用卡'), findsOneWidget);
    expect(find.text('中信银行(国际)信用卡 人民币'), findsOneWidget);
    expect(find.text('招商银行储蓄卡'), findsOneWidget);
    expect(find.text('0095'), findsNothing);
    expect(find.textContaining('尾号 0095'), findsOneWidget);
    expect(find.textContaining('尾号 3748'), findsOneWidget);
    expect(find.textContaining('尾号 8821'), findsOneWidget);

    // 零欠款不再渲染成红色 -¥0.00
    expect(find.text('-¥0.00'), findsNothing);
    expect(find.text('¥0.00'), findsWidgets);

    // 额度使用率独立展示，且不在副标题重复「信用卡 · 」
    expect(find.textContaining('已用 20%'), findsOneWidget);
    expect(find.textContaining('已用 100%'), findsOneWidget);
    expect(find.textContaining('信用卡 · '), findsNothing);

    expect(tester.takeException(), isNull,
        reason: '390px 宽度下账户行不应出现布局溢出');
  });

  testWidgets('信用账户：副标题精简且未出账完整可见，进度条并入同排',
      (tester) async {
    _size(tester);
    final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
        as Map<String, dynamic>;
    final today = DateTime.now();
    final dateKey =
        '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    d['records'] = [
      {
        'id': 'r_unbilled',
        'type': 'expense',
        'amount': 25206.67,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'c4',
        'note': '账单日后消费',
        'date': '${dateKey}T10:00',
        'ledger': '默认账本',
      },
    ];
    d['accounts'] = [
      {
        'id': 'c1',
        'name': '建设银行信用卡 (3748)',
        'type': 'credit',
        'currency': 'CNY',
        'balance': -3161.04,
        'limit': 16000,
        'dueDay': 16,
        'billDay': 5,
      },
      {
        'id': 'c4',
        'name': '浙商银行信用卡 (9059)',
        'type': 'credit',
        'currency': 'CNY',
        'balance': -25206.67,
        'limit': 42000,
        'dueDay': 16,
        'billDay': 5,
      },
    ];
    final c = AppController();
    c.replaceState(IcostState.fromJson(d));

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: AssetsPage(controller: c))),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 精简文案：不再出现「本期应还 / 本期已还清 / N 天后还款」
    expect(find.textContaining('本期应还'), findsNothing);
    expect(find.textContaining('本期已还清'), findsNothing);
    expect(find.textContaining('天后还款'), findsNothing);
    expect(find.textContaining('应还 ¥3,161.04'), findsOneWidget);

    // 已还清但有未出账时，副标题完整展示未出账金额，最多两行不省略；
    // 短进度条并入副标题同一排。
    final unbilled = find.textContaining('尾号 9059 · 未出账 ¥25,206.67');
    expect(unbilled, findsOneWidget);
    expect(tester.widget<Text>(unbilled).maxLines, 2);
    expect(find.byType(LinearProgressIndicator), findsWidgets);

    expect(tester.takeException(), isNull,
        reason: '390px 宽度下账户行不应出现布局溢出');
  });
}
