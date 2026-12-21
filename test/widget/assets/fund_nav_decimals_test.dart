import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/investments/data/stock.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/widgets/forms/keypad.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _key(WidgetTester t, String k) async {
  await t.tap(find.descendant(of: find.byType(Keypad), matching: find.text(k)));
  await t.pump(const Duration(milliseconds: 40));
}

Future<void> _done(WidgetTester t) async {
  final btn = find.text('保存').hitTestable();
  await t.tap(btn.first);
  await t.pumpAndSettle(const Duration(milliseconds: 200));
}

void main() {
  testWidgets('数字键盘 decimals=4 时保留四位小数（基金净值），decimals=2 仍保留两位', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    double? result;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
            builder: (context) => ElevatedButton(
                  onPressed: () async {
                    result = await appAskNumber(
                      context,
                      title: '买入净值',
                      initial: 0,
                      decimals: 4,
                    );
                  },
                  child: const Text('open'),
                )),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.byType(Keypad), findsOneWidget);

    // 输入 2.2913：默认框内是 0，直接输入数字会替换掉 0
    await _key(tester, '2');
    await _key(tester, '.');
    await _key(tester, '2');
    await _key(tester, '9');
    await _key(tester, '1');
    await _key(tester, '3');
    await _done(tester);

    expect(result, closeTo(2.2913, 0.00001),
        reason: 'decimals=4 应保留四位小数，不应被砍成 2.29');
  });

  test('基金加权买入成本按四位保留，不被 round2 砍成两位', () {
    final c = _c();
    // 复用示例账户，改造成基金持仓（避免依赖特定 addAccount API）
    final acc = c.store!.state.accounts.first;
    acc.raw['type'] = 'invest';
    acc.raw['icon'] = 'svg:fund';
    acc.raw['stockCash'] = 0;
    // 100 份 @ 2.2913，最新净值 2.1329（四位）
    acc.raw['holdings'] = [
      {
        'id': 'h1',
        'code': '016452',
        'name': '京东金融',
        'market': 'cn',
        'shares': 100,
        'cost': 2.2913,
        'price': 2.1329,
        'currency': 'CNY',
      },
    ];
    c.commit();
    final h = stockHoldings(acc).first;
    expect(h.cost, closeTo(2.2913, 0.00001), reason: '初始买入净值应保留四位');
    expect(h.price, closeTo(2.1329, 0.00001), reason: '最新净值应保留四位');

    // 接口拉取净值写回也应保留四位
    applyFundNavs(acc, {
      'h1': const FundNavQuote(
          nav: 2.1307, prevNav: 2.1329, navDate: '2026-12-05'),
    });
    expect(stockHoldings(acc).first.price, closeTo(2.1307, 0.00001),
        reason: '接口净值写回应保留四位，不被截断');
  });
}
