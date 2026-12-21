import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 1200);
  t.view.devicePixelRatio = 1.0;
  await t.pump();
  addTearDown(() => t.view.reset());
}

/// 点日期标签的可点击区，再在弹窗点具体日数字
Future<void> _pickDay(WidgetTester t, String label, int day) async {
  final tapArea = find
      .ancestor(of: find.text(label), matching: find.byType(GestureDetector))
      .first;
  await t.tap(tapArea);
  await t.pumpAndSettle(const Duration(milliseconds: 200));
  // 竖排列表较长，先滚动到目标日期再点
  await t.ensureVisible(find.text('$day'));
  await t.pumpAndSettle(const Duration(milliseconds: 100));
  await t.tap(find.text('$day'));
  await t.pumpAndSettle(const Duration(milliseconds: 200));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('账单日/还款日点选', () {
    testWidgets('信用卡表单不再有手输日期框，日期显示为「选择」且可点开 1–31 竖排列表', (tester) async {
      await _size(tester);
      final c = _c();
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
        body: AccountFormSheet(controller: c, preset: {
          'type': 'credit',
          'name': '汇丰信用卡',
          'icon': 'svg:card',
          'region': 'hk',
        }),
      )));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      // 未设置时显示「选择」（账单日、还款日各一处）
      expect(find.text('选择'), findsNWidgets(2));
      // 点账单日，弹出 1–31 竖排列表
      final billTap = find
          .ancestor(
              of: find.text('账单日'), matching: find.byType(GestureDetector))
          .first;
      await tester.tap(billTap);
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      expect(find.text('账单日（1–31 日）'), findsOneWidget);
      // 列表按竖排提供 1–31 日与「不设置」
      expect(find.text('1'), findsOneWidget);
      expect(find.text('不设置'), findsOneWidget);
      await tester.ensureVisible(find.text('31'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('31'), findsOneWidget);
      // 选 7 日
      await tester.ensureVisible(find.text('7'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('7'));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      expect(find.text('7 日'), findsOneWidget);
    });

    testWidgets('点选的账单日/还款日保存到返回结果', (tester) async {
      await _size(tester);
      final c = _c();
      Map<String, dynamic>? result;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
        body: Builder(
            builder: (ctx) => ElevatedButton(
                  onPressed: () async {
                    result = await Navigator.of(ctx).push<Map<String, dynamic>>(
                      MaterialPageRoute(
                          builder: (_) => Scaffold(
                                  body: AccountFormSheet(
                                controller: c,
                                preset: {
                                  'type': 'credit',
                                  'name': '中信信用卡',
                                  'region': 'cn'
                                },
                              ))),
                    );
                  },
                  child: const Text('open'),
                )),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      await _pickDay(tester, '账单日', 9);
      await _pickDay(tester, '还款日期', 27);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));

      expect(result, isNotNull);
      expect(result!['billDay'], 9);
      expect(result!['dueDay'], 27);
    });
  });

  group('拆分账户同组删除', () {
    test('同组账户一起删除：删一个，组内全部删除', () {
      final c = _c();
      final s = c.store!;
      final before = s.state.accounts.length;
      const g = 'sg_test_group';
      final cny = s.addAccount({
        'name': '汇丰信用卡 人民币',
        'type': 'credit',
        'currency': 'CNY',
        'balance': 0,
        'region': 'hk',
        'multiCur': false,
        'singleCurrency': true,
        'splitGroup': g,
        'limit': 20000,
      });
      final hkd = s.addAccount({
        'name': '汇丰信用卡 港币',
        'type': 'credit',
        'currency': 'HKD',
        'balance': 0,
        'region': 'hk',
        'multiCur': false,
        'singleCurrency': true,
        'splitGroup': g,
        'limit': 30000,
      });
      expect(s.state.accounts.length, before + 2);
      // splitGroupOf 返回两个
      expect(s.splitGroupOf(cny.id).length, 2);

      final err = s.deleteAccount(cny.id);
      expect(err, isNull);
      // 两个都被删除
      expect(s.state.accounts.length, before);
      expect(s.account(cny.id), isNull);
      expect(s.account(hkd.id), isNull);
    });

    test('无 splitGroup 的账户：删除只删自身，不影响其它账户', () {
      final c = _c();
      final s = c.store!;
      final a = s.addAccount({
        'name': '独立测试卡',
        'type': 'fund',
        'currency': 'CNY',
        'balance': 0,
        'region': 'cn',
      });
      final otherId = s.state.accounts.firstWhere((x) => x.id != a.id).id;
      final before = s.state.accounts.length;
      final err = s.deleteAccount(a.id);
      expect(err, isNull);
      expect(s.state.accounts.length, before - 1);
      expect(s.account(a.id), isNull);
      expect(s.account(otherId), isNotNull, reason: '其它账户不受影响');
    });

    test('同组账户有余额：确认后整组一起删除（余额随账户移除）', () {
      final c = _c();
      final s = c.store!;
      const g = 'sg_balance_group';
      final cny = s.addAccount({
        'name': '招行信用卡 人民币',
        'type': 'credit',
        'currency': 'CNY',
        'balance': 0,
        'region': 'hk',
        'splitGroup': g,
        'limit': 10000,
      });
      final hkd = s.addAccount({
        'name': '招行信用卡 港币',
        'type': 'credit',
        'currency': 'HKD',
        'balance': 500,
        'region': 'hk',
        'splitGroup': g,
        'limit': 10000,
      });
      final before = s.state.accounts.length;
      // 同组任一账户有余额不再阻止删除
      final err = s.deleteAccount(cny.id, keepRecords: true);
      expect(err, isNull);
      expect(s.state.accounts.length, before - 2);
      expect(s.account(cny.id), isNull);
      expect(s.account(hkd.id), isNull);
    });
  });
}
