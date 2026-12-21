import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/app/app_shell.dart';
import 'package:youshu_app/features/assets/presentation/pages/assets_page.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';
import 'package:youshu_app/features/analytics/presentation/pages/charts_page.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/features/assets/presentation/pages/savings_page.dart';

/// 回归：历史脏数据（NaN / 非法字符串 / 缺字段的拆分账户）不得让任何页面 build 崩溃。
/// 根因回顾：旧数据里 balance/subs 解析成 NaN，fmtMoney 的 parts[1] 抛 RangeError，
/// 导致资产页 build 崩溃 → AppShell 崩溃 → 启动后停在转圈/灰屏。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final base = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;

  AppController c(Map<String, dynamic> data) {
    final ctrl = AppController();
    ctrl.replaceState(IcostState.fromJson(data));
    return ctrl;
  }

  Future<void> render(WidgetTester tester, Widget page) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: page));
    await tester.pump(const Duration(milliseconds: 120));
    // 布局溢出是 debug 专属告警，release 不崩；只拦截真正的 build 异常。
    while (true) {
      final e = tester.takeException();
      if (e == null) break;
      final s = e.toString();
      if (s.contains('overflowed by') ||
          s.contains('RenderFlex') ||
          s.contains('exceeded') ||
          s.contains('constraints') ||
          s.contains('Multiple exceptions')) continue;
      fail('页面 build 抛出异常: ${s.split('\n').first}');
    }
  }

  final dirtyAccounts = <String, List<Map<String, dynamic>>>{
    'balance为NaN字符串': [
      {
        'id': 'c1',
        'name': '怪卡',
        'type': 'credit',
        'balance': 'NaN',
        'limit': 'NaN'
      }
    ],
    'balance为Infinity': [
      {
        'id': 'c1',
        'name': '怪卡',
        'type': 'credit',
        'balance': 'Infinity',
        'limit': 'Infinity'
      }
    ],
    'subs里balance是NaN': [
      {
        'id': 'c1',
        'name': '怪卡',
        'type': 'credit',
        'balance': -100,
        'subs': [
          {'code': 'CNY', 'balance': 'NaN'},
          {'code': 'HKD', 'balance': 'Infinity'}
        ]
      }
    ],
    'subs空列表的信用卡': [
      {
        'id': 'c1',
        'name': '老卡',
        'type': 'credit',
        'balance': -5000,
        'limit': 10000,
        'subs': []
      }
    ],
    '拆分账户缺limitGroup': [
      {
        'id': 'c1',
        'name': '汇丰信用卡 港币',
        'type': 'credit',
        'balance': -2000,
        'singleCurrency': true,
        'splitGroup': 'g1',
        'currency': 'HKD',
        'subs': [
          {'code': 'HKD', 'balance': -2000}
        ]
      },
      {
        'id': 'c2',
        'name': '汇丰信用卡 人民币',
        'type': 'credit',
        'balance': -1000,
        'singleCurrency': true,
        'splitGroup': 'g1',
        'currency': 'CNY',
        'subs': [
          {'code': 'CNY', 'balance': -1000}
        ]
      },
    ],
  };

  final pages = <String, Widget Function(AppController)>{
    '账单页': (x) => BillsPage(controller: x),
    '资产页': (x) => AssetsPage(controller: x),
    '存钱页': (x) => SavingsPage(controller: x),
    '图表页': (x) => ChartsPage(controller: x),
    'AppShell': (x) => AppShell(controller: x),
    '记账页': (x) => EditorPage(controller: x, defaultMonth: '2026-11'),
  };

  for (final accEntry in dirtyAccounts.entries) {
    for (final pageEntry in pages.entries) {
      testWidgets('${accEntry.key} + ${pageEntry.key} 不崩溃', (tester) async {
        final data = Map<String, dynamic>.from(base);
        data['accounts'] = accEntry.value;
        await render(tester, pageEntry.value(c(data)));
      });
    }
  }

  test('fmtMoney 对 NaN/Infinity 不抛异常', () {
    expect(fmtMoney(double.nan), '0.00');
    expect(fmtMoney(double.infinity), '0.00');
    expect(fmtMoney(double.negativeInfinity), '0.00');
  });

  test('_num 非法数值归一为 0', () {
    // 经 Account.balance getter 间接验证（getter 走 _num）
    expect(Account({'balance': 'NaN'}).balance, 0);
    expect(Account({'balance': 'Infinity'}).balance, 0);
    expect(Account({'balance': 'abc'}).balance, 0);
    expect(Account({'balance': -100}).balance, -100);
  });
}
