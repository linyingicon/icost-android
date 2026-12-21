import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/shared/widgets/forms/keypad.dart';

void main() {
  group('Keypad.formatResult', () {
    test('金额四舍五入到两位并去掉多余的 0', () {
      expect(Keypad.formatResult(150), '150');
      expect(Keypad.formatResult(112.04), '112.04');
      expect(Keypad.formatResult(10 / 3), '3.33');
      expect(Keypad.formatResult(0.1 + 0.2), '0.3');
      expect(Keypad.formatResult(1000), '1000');
    });
  });

  group('Keypad.evaluate', () {
    test('先乘除后加减', () {
      expect(Keypad.evaluate('200-87.96'), closeTo(112.04, 1e-9));
      expect(Keypad.evaluate('10+2×3'), closeTo(16, 1e-9));
    });

    test('支持一元负号：负=溢缴款口径', () {
      expect(Keypad.evaluate('-500'), closeTo(-500, 1e-9));
      expect(Keypad.evaluate('-500+200'), closeTo(-300, 1e-9));
      expect(Keypad.evaluate('500×-2'), closeTo(-1000, 1e-9));
      expect(Keypad.evaluate('200+-50'), closeTo(150, 1e-9));
      expect(Keypad.evaluate('200--50'), closeTo(250, 1e-9));
      // 普通减法不受影响
      expect(Keypad.evaluate('500-200'), closeTo(300, 1e-9));
    });

    testWidgets('Keypad 本体不允许负号开头（负号输入仅限信用卡金额弹层）', (tester) async {
      String expression = '';
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(builder: (context, setState) {
            return Keypad(
              expression: expression,
              onChanged: (v) => setState(() => expression = v),
              onDone: () {},
              editing: true,
            );
          }),
        ),
      ));
      // 空表达式按「-」：普通计算器不允许以负号开头，输入被忽略
      await tester.tap(find.text('-'));
      await tester.pump();
      expect(expression, '',
          reason: '负号输入只允许出现在信用卡金额弹层（allowNegative），'
              'Keypad 本体不得放开，避免其它金额场景误输负数');
    });
  });

  testWidgets('按 = 把算式算成结果并替换表达式', (tester) async {
    String? changed;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Keypad(
          expression: '200-87.96',
          onChanged: (v) => changed = v,
          onDone: () {},
          editing: true,
        ),
      ),
    ));

    await tester.tap(find.text('='));
    await tester.pump();
    expect(changed, '112.04');
  });

  testWidgets('尾部还有运算符时按 = 先补齐再求值', (tester) async {
    String? changed;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Keypad(
          expression: '200+',
          onChanged: (v) => changed = v,
          onDone: () {},
          editing: true,
        ),
      ),
    ));

    await tester.tap(find.text('='));
    await tester.pump();
    expect(changed, '200');
  });

  testWidgets('空表达式按 = 不改动', (tester) async {
    var called = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Keypad(
          expression: '',
          onChanged: (_) => called = true,
          onDone: () {},
          editing: true,
        ),
      ),
    ));

    await tester.tap(find.text('='));
    await tester.pump();
    expect(called, isFalse);
  });
}
