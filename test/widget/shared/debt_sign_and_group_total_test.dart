import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/features/assets/presentation/pages/assets_page.dart';
import '../../source_reader.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(390, 900);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

Future<void> _enter(WidgetTester t, String label, String text) async {
  final labelFinder = find.text(label);
  final container =
      find.ancestor(of: labelFinder, matching: find.byType(Container)).first;
  final field =
      find.descendant(of: container, matching: find.byType(TextField)).first;
  await t.enterText(field, text);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('负债账户欠款符号', () {
    testWidgets('拆分保存：港币/人民币欠款存为负数', (tester) async {
      _size(tester);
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
      await tester.pumpAndSettle(const Duration(milliseconds: 200));

      await _enter(tester, '账户名称', '汇丰信用卡');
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

      final split = result!['_splitAccounts'] as List;
      for (final a in split) {
        expect(a['balance'], lessThan(0), reason: '欠款必须存负数');
      }
      final byName = {for (final a in split) a['name']: a};
      expect(byName['汇丰信用卡 人民币']!['balance'], -6900.0);
      expect(byName['汇丰信用卡 港币']!['balance'], -12000.0);
    });

    testWidgets('普通内地信用卡保存：欠款存为负数', (tester) async {
      _size(tester);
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
                                'name': '中信信用卡',
                                'region': 'cn',
                              }))),
                    );
                  },
                  child: const Text('open'),
                )),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));

      await _enter(tester, '账户名称', '中信信用卡');
      await _enter(tester, '当前欠款', '3500');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));

      expect(result, isNotNull);
      expect(result!['balance'], -3500.0, reason: '欠款必须存负数');
    });
  });

  group('欠款符号数据迁移', () {
    test('fixDebtSign：拆分账户正数欠款取负，普通账户不动', () {
      final c = _c();
      final s = c.store!;
      // 拆分账户（正数欠款，模拟旧 bug 数据）
      final split = s.addAccount({
        'name': '汇丰信用卡 港币',
        'type': 'credit',
        'currency': 'HKD',
        'balance': 12000,
        'region': 'hk',
        'splitGroup': 'sg1',
        'subs': [
          {'code': 'HKD', 'balance': 12000}
        ],
      });
      // 普通信用卡正数（真实溢缴款，不应被动）
      const over = 500;
      final normal = s.addAccount({
        'name': '溢缴款测试卡',
        'type': 'credit',
        'currency': 'CNY',
        'balance': over,
        'region': 'cn',
        'subs': [
          {'code': 'CNY', 'balance': over}
        ],
      });

      final changed = s.fixDebtSign();
      expect(changed, isTrue);
      expect(s.account(split.id)!.balance, -12000.0);
      expect(s.accSubs(s.account(split.id)).first.balance, -12000.0);
      expect(s.account(normal.id)!.balance, over, reason: '普通账户（可能溢缴款）不应被改');

      // 幂等：再跑一次不改动
      expect(s.fixDebtSign(), isFalse);
    });
  });

  group('资产页分组合计', () {
    testWidgets('信用卡分组标题显示该类目所有账户欠款合计', (tester) async {
      _size(tester);
      // 信用卡分组在资金账户之后，拉高视口确保懒加载列表把它构建出来
      tester.view.physicalSize = const Size(390, 1600);
      final c = _c();
      final s = c.store!;
      // 清掉示例信用卡，换成两张已知欠款
      s.state.raw['accounts'] = [
        for (final a in s.state.accounts)
          if (a.type != 'credit' && a.type != 'huabei') a.raw,
      ];
      s.addAccount({
        'name': '汇丰 人民币',
        'type': 'credit',
        'currency': 'CNY',
        'balance': -200,
        'region': 'hk',
        'limit': 2000,
        'splitGroup': 'g'
      });
      s.addAccount({
        'name': '汇丰 港币',
        'type': 'credit',
        'currency': 'HKD',
        'balance': -849.8,
        'region': 'hk',
        'limit': 5863.62,
        'splitGroup': 'g'
      });
      await tester.pumpWidget(MaterialApp(home: AssetsPage(controller: c)));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      // 信用账户分组标题应显示两卡折本币后的欠款合计（红色负数）。
      // 港币按汇率折算，故合计不是简单相加，检查「信用账户」标题旁有负值金额即可。
      final texts = tester
          .widgetList<Text>(find.byType(Text))
          .map((w) => w.data)
          .toList();
      final creditIdx = texts.indexOf('信用账户');
      expect(creditIdx, greaterThanOrEqualTo(0));
      final next = texts[creditIdx + 1] ?? '';
      expect(next.startsWith('-¥'), isTrue,
          reason: '信用账户分组标题应显示欠款合计（负数），实际=$next');
    });

    testWidgets('溢缴款信用卡：资产页按正向「溢缴」展示，不再显示双负号红字', (tester) async {
      _size(tester);
      tester.view.physicalSize = const Size(390, 1600);
      final c = _c();
      final s = c.store!;
      // 清掉示例信用卡，换成一张溢缴款卡（底层余额为正）
      s.state.raw['accounts'] = [
        for (final a in s.state.accounts)
          if (a.type != 'credit' && a.type != 'huabei') a.raw,
      ];
      s.addAccount({
        'name': '溢缴款测试卡',
        'type': 'credit',
        'currency': 'CNY',
        'balance': 500,
        'region': 'cn',
        'subs': [
          {'code': 'CNY', 'balance': 500}
        ],
        'limits': {'CNY': 10000}
      });
      await tester.pumpWidget(MaterialApp(home: AssetsPage(controller: c)));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      final texts = tester
          .widgetList<Text>(find.byType(Text))
          .map((w) => w.data ?? '')
          .toList();
      // 账户行与分组合计都应按正向「溢缴 ¥500」展示
      expect(texts.any((t) => t.contains('溢缴') && t.contains('500')), isTrue,
          reason: '溢缴款应显示为正向「溢缴 ¥500」，实际 texts=$texts');
      // fmtMoney(负数) 自带负号，旧实现再拼一个「-」前缀会变成 -¥-500
      expect(texts.any((t) => t.contains('-¥-')), isFalse,
          reason: '不应出现 -¥- 双负号，实际 texts=$texts');
    });

    test('负号输入范围锁定：只有信用卡调整余额的弹层允许 allowNegative', () {
      final dialogSrc =
          File('lib/shared/widgets/dialogs/dialog.dart').readAsStringSync();
      final accSrc = readDartWithParts(
          'lib/features/accounts/presentation/pages/accounts_page.dart');
      // 弹层默认不允许负号
      expect(dialogSrc.contains('this.allowNegative = false'), isTrue,
          reason: '_NumberPadSheet 的 allowNegative 默认必须为 false');
      // 只有信用卡快速调整传 allowNegative: isCredit；其它 appAskNumber 调用不得传 true
      expect(accSrc.contains('allowNegative: isCredit'), isTrue,
          reason: '仅信用卡 _quickAdjust 开启负号口径（负=溢缴款、正=欠款）');
      for (final m in RegExp(r'appAskNumber\((?:[^;])*?allowNegative:\s*(\w+)')
          .allMatches(accSrc)) {
        expect(m.group(1), 'isCredit',
            reason: 'accounts_page 中除信用卡调整外不允许开启 allowNegative');
      }
      // 编辑器/明细页的 Keypad 不传 onKey 时不得放开负号开头输入
      final keypadSrc =
          File('lib/shared/widgets/forms/keypad.dart').readAsStringSync();
      expect(
          keypadSrc
              .contains("if (expression.isEmpty) {\n        if (key == '-')"),
          isFalse,
          reason: 'Keypad 本体不允许负号开头输入，负号仅由金额弹层按 allowNegative 放行');
    });
  });
}
