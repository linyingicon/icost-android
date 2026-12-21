import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/investments/data/stock.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/investments/presentation/pages/stock_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

/// 基金账户不请求行情，测试里用它验证加仓 / 减仓的份额、成本与现金变化
AppController _fundController() {
  final c = _c();
  final acc = c.store!.addAccount({
    'name': '基金账户',
    'type': 'invest',
    'icon': 'svg:fund',
    'balance': 10000,
    'currency': 'CNY',
  });
  acc.raw['stockCash'] = 10000;
  acc.raw['holdings'] = [
    {
      'id': 'h1',
      'code': '000001',
      'name': '测试基金',
      'market': 'cn',
      'shares': 100,
      'cost': 1.0,
      'price': 1.2,
      'currency': 'CNY',
    },
  ];
  c.commit();
  return c;
}

void main() {
  testWidgets('基金持仓可以加仓：份额增加、成本按加权平均、现金扣减', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());
    final c = _fundController();
    final acc = c.store!.state.accounts.firstWhere((a) => a.name == '基金账户');
    await tester
        .pumpWidget(MaterialApp(home: StockPage(controller: c, account: acc)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.text('测试基金'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.text('加仓'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 第一个输入框是成交价格，第二个是加仓数量
    await tester.enterText(find.byType(TextField).at(0), '1.5');
    await tester.enterText(find.byType(TextField).at(1), '20');
    await tester.pump();
    await tester.tap(find.text('确认加仓'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final h = stockHoldings(acc).first;
    expect(h.shares, 120);
    // (100 * 1.0 + 20 * 1.5) / 120 = 1.083333...，基金内部成本保留六位
    expect(h.cost, closeTo(1.083333, 0.00001));
    expect(stockCash(acc), 10000 - 30);
  });

  testWidgets('基金持仓可以减仓：份额减少、现金增加、清空后移除持仓', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());
    final c = _fundController();
    final acc = c.store!.state.accounts.firstWhere((a) => a.name == '基金账户');
    await tester
        .pumpWidget(MaterialApp(home: StockPage(controller: c, account: acc)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 减 50 份
    await tester.tap(find.text('测试基金'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.text('减仓'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField).at(0), '1.6');
    await tester.enterText(find.byType(TextField).at(1), '50');
    await tester.pump();
    await tester.tap(find.text('确认减仓'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    var h = stockHoldings(acc).first;
    expect(h.shares, 50);
    expect(stockCash(acc), 10000 + 80);

    // 再全部减完：按 P2 需求 G4「清仓保留历史交易」，
    // 持仓不删除，而是 shares=0 + closed 标记，累计已实现盈亏。
    await tester.tap(find.text('测试基金'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.text('减仓'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField).at(0), '1.6');
    await tester.enterText(find.byType(TextField).at(1), '50');
    await tester.pump();
    await tester.tap(find.text('确认减仓'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final closedH = stockHoldings(acc).first;
    expect(closedH.shares, 0, reason: '清仓后份额归零');
    expect(closedH.raw['closed'], true, reason: 'P2 G4：清仓保留历史，标记 closed');
    expect(closedH.raw['closedAt'], isNotNull, reason: '记录清仓日期');
    // 两次各卖 50 份 @1.6，成本 1.083333…：每次已实现 ≈ 25.833，累计 ≈ 51.67
    expect(closedH.raw['realizedPnl'], isA<num>());
    expect((closedH.raw['realizedPnl'] as num).toDouble(), greaterThan(0),
        reason: 'P2 G2：卖出累计已实现盈亏');
    expect(stockCash(acc), 10000 + 160);
  });
}
