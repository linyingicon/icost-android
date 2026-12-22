import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 1800);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

/// 按字段标签定位其容器内的 TextField。
Finder _fieldByLabel(String label) {
  final labelFinder = find.text(label);
  expect(labelFinder, findsOneWidget, reason: '找不到字段标签 $label');
  final container =
      find.ancestor(of: labelFinder, matching: find.byType(Container)).first;
  return find.descendant(of: container, matching: find.byType(TextField)).first;
}

Future<void> _enter(WidgetTester t, String label, String text) async {
  await t.enterText(_fieldByLabel(label), text);
  await t.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('信用卡有效期规范化', () {
    test('常见写法归一为 MM/YY', () {
      expect(normalizeCardExpiry('08/28'), '08/28');
      expect(normalizeCardExpiry('0828'), '08/28');
      expect(normalizeCardExpiry('8/28'), '08/28');
      expect(normalizeCardExpiry('08/2028'), '08/28');
      expect(normalizeCardExpiry('12-30'), '12/30');
    });

    test('非法月份或位数返回 null', () {
      expect(normalizeCardExpiry('1328'), isNull);
      expect(normalizeCardExpiry('0028'), isNull);
      expect(normalizeCardExpiry('12345'), isNull);
      expect(normalizeCardExpiry('abc'), isNull);
      expect(normalizeCardExpiry(''), isNull);
    });
  });

  group('信用卡 CVV / 有效期存储', () {
    test('addAccount 写入信用卡两个字段，Account getter 可读', () {
      final c = _c();
      final acc = c.store!.addAccount({
        'name': '招行信用卡 8888',
        'type': 'credit',
        'currency': 'CNY',
        'balance': 0,
        'limit': 20000,
        'cardNo': '6225 0000 0000 8888',
        'cvv': '12a34',
        'cardExpiry': '08/28',
      });
      final saved = c.store!.account(acc.id)!;
      expect(saved.cvv, '1234');
      expect(saved.cardExpiry, '08/28');
      expect(saved.raw['cvv'], '1234');
      expect(saved.raw['cardExpiry'], '08/28');
    });

    test('非信用卡账户不落库 cvv / cardExpiry', () {
      final c = _c();
      final acc = c.store!.addAccount({
        'name': '储蓄卡A',
        'type': 'fund',
        'currency': 'CNY',
        'balance': 100,
        'cvv': '123',
        'cardExpiry': '08/28',
      });
      final saved = c.store!.account(acc.id)!;
      expect(saved.raw.containsKey('cvv'), isFalse);
      expect(saved.raw.containsKey('cardExpiry'), isFalse);
      expect(saved.cvv, '');
      expect(saved.cardExpiry, '');
    });

    test('updateAccount 可单独更新并清洗 CVV 非数字字符', () {
      final c = _c();
      final acc = c.store!.addAccount({
        'name': '旧信用卡',
        'type': 'credit',
        'currency': 'CNY',
        'balance': 0,
      });
      // 旧数据没有这两个字段：getter 安全返回空串
      expect(c.store!.account(acc.id)!.cvv, '');
      expect(c.store!.account(acc.id)!.cardExpiry, '');
      expect(c.store!.updateAccount(acc.id, {'cvv': '9 8-7'}), isTrue);
      expect(c.store!.updateAccount(acc.id, {'cardExpiry': '11/29'}), isTrue);
      final saved = c.store!.account(acc.id)!;
      expect(saved.cvv, '987');
      expect(saved.cardExpiry, '11/29');
    });
  });

  group('信用卡 CVV / 有效期表单', () {
    testWidgets('仅信用卡表单展示两字段，保存时规范化并回传', (tester) async {
      await _size(tester);
      final c = _c();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AccountFormSheet(
            controller: c,
            preset: const {'type': 'fund', 'name': '储蓄卡'},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('卡片有效期'), findsNothing);
      expect(find.text('CVV 安全码'), findsNothing);

      Map<String, dynamic>? saved;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                saved = await Navigator.of(ctx).push<Map<String, dynamic>>(
                  MaterialPageRoute(
                    builder: (_) => Scaffold(
                      body: AccountFormSheet(
                        controller: c,
                        preset: const {'type': 'credit', 'name': '信用卡'},
                        fullPage: true,
                      ),
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('卡片有效期'), findsOneWidget);
      expect(find.text('CVV 安全码'), findsOneWidget);

      // CVV 默认隐藏输入，点眼睛后明文
      final cvvField = _fieldByLabel('CVV 安全码');
      expect(tester.widget<TextField>(cvvField).obscureText, isTrue);
      await tester.tap(find.byTooltip('显示 CVV'));
      await tester.pump();
      expect(tester.widget<TextField>(_fieldByLabel('CVV 安全码')).obscureText,
          isFalse);

      // 非法有效期（13 月）应拦截，不关闭页面
      await _enter(tester, '卡片有效期', '1328');
      await _enter(tester, 'CVV 安全码', '123');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(saved, isNull);
      expect(find.text('卡片有效期'), findsOneWidget);

      // 修正为 8/28 → 规范化为 08/28 并保存成功
      await _enter(tester, '卡片有效期', '8/28');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(saved, isNotNull);
      expect(saved!['cardExpiry'], '08/28');
      expect(saved!['cvv'], '123');
    });

    testWidgets('编辑已有信用卡时回填 CVV 与有效期', (tester) async {
      await _size(tester);
      final c = _c();
      final card = c.store!.addAccount({
        'name': '回填测试信用卡',
        'type': 'credit',
        'currency': 'CNY',
        'balance': 0,
        'limit': 10000,
        'cvv': '456',
        'cardExpiry': '09/29',
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AccountFormSheet(controller: c, account: card),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_fieldByLabel('CVV 安全码')).controller!.text,
          '456');
      expect(
          tester
              .widget<TextField>(_fieldByLabel('卡片有效期'))
              .controller!
              .text,
          '09/29');
    });
  });

  group('账户详情展示', () {
    testWidgets('信用卡详情展示有效期与 CVV；隐藏金额模式遮住 CVV', (tester) async {
      await _size(tester);
      final c = _c();
      final card = c.store!.addAccount({
        'name': '详情信用卡',
        'type': 'credit',
        'currency': 'CNY',
        'balance': -100,
        'limit': 10000,
        'cvv': '321',
        'cardExpiry': '07/27',
      });
      c.store!.state.raw['hideAmounts'] = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AccountDetailPage(controller: c, account: card)),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('有效期 07/27'), findsOneWidget);
      expect(find.textContaining('CVV 321'), findsOneWidget);

      c.store!.state.raw['hideAmounts'] = true;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AccountDetailPage(
            key: const ValueKey('detail-hidden'),
            controller: c,
            account: card,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('CVV ****'), findsOneWidget);
      expect(find.textContaining('CVV 321'), findsNothing);
    });
  });
}
