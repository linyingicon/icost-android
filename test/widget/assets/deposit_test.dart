import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';

Store _store() => Store(IcostState.fromJson({
      'version': 1,
      'accounts': <dynamic>[],
      'categories': <dynamic>[],
      'records': <dynamic>[],
    }));

void main() {
  group('充值卡押金', () {
    test('Account.deposit 读取 raw，缺省为 0', () {
      expect(Account({'deposit': 50}).deposit, 50);
      expect(Account({'balance': 100}).deposit, 0);
    });

    test('押金计入总资产，不从 accountTotals 扣除', () {
      final s = _store();
      s.addAccount({
        'id': 'octopus',
        'name': '八达通',
        'type': 'recharge',
        'balance': 150,
        'deposit': 50,
      });
      // 卡内余额 150（含 50 押金）全额计入资产，退卡可退。
      expect(s.accountTotals().assets, 150);
    });

    test('非充值账户不受押金字段影响', () {
      final s = _store();
      s.addAccount({
        'id': 'alipay',
        'name': '支付宝',
        'type': 'fund',
        'balance': 1000,
        'deposit': 999, // 即使脏数据带了 deposit，也不影响普通账户口径
      });
      expect(s.accountTotals().assets, 1000);
    });
  });

  group('充值表单押金字段', () {
    Future<void> _size(WidgetTester t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1.0;
      addTearDown(() => t.view.reset());
    }

    AppController _controller() {
      final c = AppController();
      c.replaceState(IcostState.fromJson({
        'version': 1,
        'accounts': <dynamic>[],
        'categories': <dynamic>[],
        'records': <dynamic>[],
      }));
      return c;
    }

    testWidgets('充值账户显示押金输入项，其它类型不显示', (tester) async {
      await _size(tester);
      final c = _controller();

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AccountFormSheet(
              controller: c,
              preset: {'type': 'recharge', 'name': '八达通', 'icon': 'svg:bus'}),
        ),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(find.text('押金'), findsOneWidget, reason: '充值账户应显示押金输入项');
      expect(find.textContaining('不计入可消费金额'), findsOneWidget);
    });

    testWidgets('资金账户不显示押金输入项', (tester) async {
      await _size(tester);
      final c = _controller();

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AccountFormSheet(
              controller: c,
              preset: {'type': 'fund', 'name': '储蓄卡', 'icon': 'svg:card'}),
        ),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(find.text('押金'), findsNothing, reason: '非充值账户不应显示押金输入项');
    });
  });
}
