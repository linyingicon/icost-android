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
}
