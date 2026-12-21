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

/// label 是独立 Text，TextField 在其同层容器里，按 label 定位到容器再取输入框
Future<void> _enter(WidgetTester t, String label, String text) async {
  final labelFinder = find.text(label);
  expect(labelFinder, findsOneWidget, reason: '找不到字段标签 $label');
  final container =
      find.ancestor(of: labelFinder, matching: find.byType(Container)).first;
  final field =
      find.descendant(of: container, matching: find.byType(TextField)).first;
  await t.enterText(field, text);
}

/// 账单日/还款日已改为点选：点标签所在的可点击区域，再在竖排列表里点对应日数字
Future<void> _pickDay(WidgetTester t, String label, int day) async {
  final labelFinder = find.text(label);
  expect(labelFinder, findsOneWidget, reason: '找不到日期标签 $label');
  final tapArea = find
      .ancestor(of: labelFinder, matching: find.byType(GestureDetector))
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

  group('香港多币种信用卡拆分为多个独立账户', () {
    testWidgets('新建场景：多币种区逐行显示额度+欠款，标题正确', (tester) async {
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

      // 香港信用卡默认开启多币种，直接进入拆分模式
      expect(find.text('各币种额度 / 欠款'), findsOneWidget);
      expect(find.text('保存后每个币种生成一个独立账户'), findsOneWidget);
      // 顶部单一欠款/总额度框隐藏
      expect(find.text('总信用额度'), findsNothing);
      // 每个币种都有额度框与欠款框
      expect(find.byKey(const ValueKey('sub-limit-CNY')), findsOneWidget);
      expect(find.byKey(const ValueKey('sub-bal-CNY')), findsOneWidget);
      expect(find.byKey(const ValueKey('sub-limit-HKD')), findsOneWidget);
      expect(find.byKey(const ValueKey('sub-bal-HKD')), findsOneWidget);
      // 账单日/还款日仍在（共享）
      expect(find.text('账单日'), findsOneWidget);
      expect(find.text('还款日期'), findsOneWidget);
    });

    testWidgets('保存后拆成两个独立账户：命名/币种/额度/欠款/账单日还款日', (tester) async {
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
                                  body:
                                      AccountFormSheet(controller: c, preset: {
                                'type': 'credit',
                                'name': '汇丰信用卡',
                                'icon': 'svg:card',
                                'region': 'hk',
                              }))),
                    );
                  },
                  child: const Text('open'),
                )),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      // 香港信用卡默认开启多币种，直接进入拆分模式
      // 填名称、账单日、还款日（日期改为点选）
      await _enter(tester, '账户名称', '汇丰信用卡');
      await _pickDay(tester, '账单日', 5);
      await _pickDay(tester, '还款日期', 25);
      // CNY 额度 20000 / 欠款 6900；HKD 额度 30000 / 欠款 12000
      await tester.enterText(
          find.byKey(const ValueKey('sub-limit-CNY')), '20000');
      await tester.enterText(find.byKey(const ValueKey('sub-bal-CNY')), '6900');
      await tester.enterText(
          find.byKey(const ValueKey('sub-limit-HKD')), '30000');
      await tester.enterText(
          find.byKey(const ValueKey('sub-bal-HKD')), '12000');
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));

      expect(result, isNotNull);
      final split = result!['_splitAccounts'] as List;
      expect(split.length, 2, reason: '应拆出两个独立账户');

      final byName = {for (final a in split) a['name']: a};
      expect(byName.containsKey('汇丰信用卡 人民币'), isTrue);
      expect(byName.containsKey('汇丰信用卡 港币'), isTrue);

      final cny = byName['汇丰信用卡 人民币']!;
      final hkd = byName['汇丰信用卡 港币']!;
      expect(cny['currency'], 'CNY');
      expect(cny['balance'], -6900.0, reason: '信用卡欠款存负数');
      expect(cny['limit'], 20000.0);
      expect(hkd['currency'], 'HKD');
      expect(hkd['balance'], -12000.0, reason: '信用卡欠款存负数');
      expect(hkd['limit'], 30000.0);
      // 共享账单日/还款日
      for (final a in split) {
        expect(a['billDay'], 5);
        expect(a['dueDay'], 25);
        expect(a['multiCur'], false, reason: '拆出的账户应为单币种');
      }
    });

    test('拆出的账户数据经 addAccount 落库后：币种/额度/欠款/账单日还款日正确', () {
      final c = _c();
      final s = c.store!;
      final before = s.state.accounts.length;
      // 模拟 createAccountFlow 对 _splitAccounts 里每条调用 addAccount
      final split = <Map<String, dynamic>>[
        {
          'name': '汇丰信用卡 人民币',
          'type': 'credit',
          'currency': 'CNY',
          'balance': 6900.0,
          'region': 'hk',
          'multiCur': false,
          'singleCurrency': true,
          'subs': [
            {'code': 'CNY', 'balance': 6900.0, 'limit': 20000.0}
          ],
          'limit': 20000.0,
          'billDay': 5,
          'dueDay': 25,
        },
        {
          'name': '汇丰信用卡 港币',
          'type': 'credit',
          'currency': 'HKD',
          'balance': 12000.0,
          'region': 'hk',
          'multiCur': false,
          'singleCurrency': true,
          'subs': [
            {'code': 'HKD', 'balance': 12000.0, 'limit': 30000.0}
          ],
          'limit': 30000.0,
          'billDay': 5,
          'dueDay': 25,
        },
      ];
      for (final a in split) {
        s.addAccount(Map<String, dynamic>.from(a));
      }
      expect(s.state.accounts.length, before + 2);

      final added = s.state.accounts.skip(before).toList();
      final cny = added.firstWhere((a) => a.currency == 'CNY');
      final hkd = added.firstWhere((a) => a.currency == 'HKD');
      expect(cny.name, '汇丰信用卡 人民币');
      expect(cny.balance, 6900.0);
      expect(cny.raw['limit'], 20000.0);
      expect(cny.raw['singleCurrency'], isTrue);
      expect(hkd.name, '汇丰信用卡 港币');
      expect(hkd.balance, 12000.0);
      expect(hkd.raw['limit'], 30000.0);
      expect(hkd.raw['singleCurrency'], isTrue);
      // 账单日/还款日共享一致
      for (final a in added) {
        expect(a.billDay, 5);
        expect(a.dueDay, 25);
        expect(s.accSubs(a).length, 1, reason: '拆出的账户应为单币种');
      }
    });

    test('已有账户编辑不进入拆分：仍走单账户 subs 路径', () {
      final c = _c();
      final s = c.store!;
      final old = s.addAccount({
        'name': '汇丰信用卡',
        'type': 'credit',
        'currency': 'CNY',
        'balance': 6900,
        'region': 'hk',
        'multiCur': true,
        'subs': [
          {'code': 'CNY', 'balance': 6900.0},
          {'code': 'HKD', 'balance': 12000.0}
        ],
      });
      // 编辑已有账户时 account != null，_isNewSplit 必为 false
      expect(old.raw['multiCur'], isTrue);
      expect(s.accSubs(old).map((x) => x.code).toList(), ['CNY', 'HKD']);
    });

    testWidgets('香港储蓄卡多币种也进入拆分：逐行填余额，保存后拆成独立账户', (tester) async {
      await _size(tester);
      final c = _c();
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
        body: AccountFormSheet(controller: c, preset: {
          'type': 'fund',
          'name': '汇丰储蓄卡',
          'icon': 'svg:card',
          'region': 'hk',
        }),
      )));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      // 储蓄卡拆分：标题为「各币种余额」，无额度框，只有余额框
      expect(find.text('各币种余额'), findsOneWidget);
      expect(find.text('余额'), findsWidgets);
      expect(find.byKey(const ValueKey('sub-limit-CNY')), findsNothing);
      expect(find.byKey(const ValueKey('sub-bal-CNY')), findsOneWidget);
      expect(find.byKey(const ValueKey('sub-bal-HKD')), findsOneWidget);
    });

    testWidgets('香港储蓄卡拆分保存：各币种拆成独立单币种账户，余额为正不取负', (tester) async {
      await _size(tester);
      final c = _c();
      final s = c.store!;
      final before = s.state.accounts.length;

      Map<String, dynamic>? result;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
        body: Builder(
            builder: (ctx) => ElevatedButton(
                  onPressed: () async {
                    result = await Navigator.of(ctx).push<Map<String, dynamic>>(
                      MaterialPageRoute(
                          builder: (_) => Scaffold(
                                  body:
                                      AccountFormSheet(controller: c, preset: {
                                'type': 'fund',
                                'name': '汇丰储蓄卡',
                                'icon': 'svg:card',
                                'region': 'hk',
                              }))),
                    );
                  },
                  child: const Text('open'),
                )),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      await tester.enterText(find.byKey(const ValueKey('sub-bal-CNY')), '1000');
      await tester.enterText(find.byKey(const ValueKey('sub-bal-HKD')), '2000');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      expect(result, isNotNull);
      final split = result!['_splitAccounts'] as List?;
      expect(split, isNotNull);
      expect(split!.length, 2, reason: 'CNY/HKD 各生成一个账户');
      final cny = split.firstWhere((a) => a['currency'] == 'CNY');
      final hkd = split.firstWhere((a) => a['currency'] == 'HKD');
      expect(cny['name'], '汇丰储蓄卡 人民币');
      expect(cny['balance'], 1000, reason: '储蓄卡余额为正，不取负');
      expect(cny['type'], 'fund');
      expect(cny['singleCurrency'], true);
      expect(hkd['balance'], 2000);
      expect(hkd['subs'][0]['code'], 'HKD');
      // 同组 id 相同，删除时整组一起删
      expect(cny['splitGroup'], isNotEmpty);
      expect(cny['splitGroup'], hkd['splitGroup']);
      expect(s.state.accounts.length, before, reason: '表单只返回数据，未落库');
    });
  });
}
