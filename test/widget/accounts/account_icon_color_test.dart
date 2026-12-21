import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/shared/widgets/common.dart';

void main() {
  test('账户类型分色对齐 Web：各类型渐变色唯一且符合语义', () {
    final fund = accountTypeGradient('fund');
    final credit = accountTypeGradient('credit');
    final recharge = accountTypeGradient('recharge');
    final invest = accountTypeGradient('invest');
    final receivable = accountTypeGradient('receivable');
    final payable = accountTypeGradient('payable');

    expect(fund.first, const Color(0xFF5B9BFF), reason: '资金=蓝');
    expect(credit.first, const Color(0xFFFF8F6B), reason: '信用=红橙');
    expect(recharge.first, const Color(0xFFFFC44D), reason: '充值=黄');
    expect(invest.first, const Color(0xFFFFFFFF), reason: '理财=中性白底');
    expect(receivable.first, const Color(0xFFA795FF), reason: '应收=紫');
    expect(payable.first, const Color(0xFFFF87A6), reason: '应付=粉');

    // 未知类型回落资金蓝，保证不崩
    expect(accountTypeGradient('unknown'), fund);
  });

  testWidgets('accountTypeIcon 渲染渐变底（资产页/选择类型页共用同一组件）', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: accountTypeIcon('fund', 'svg:bank', size: 34),
        ),
      ),
    ));
    await tester.pump();

    // 渐变装饰应存在
    final containers = find.byWidgetPredicate((w) =>
        w is Container &&
        w.decoration is BoxDecoration &&
        (w.decoration as BoxDecoration).gradient is LinearGradient);
    expect(containers, findsWidgets, reason: '账户图标应使用类型渐变底');
  });
}
