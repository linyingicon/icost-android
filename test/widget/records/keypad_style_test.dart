import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/widgets/forms/keypad.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

Container _keyContainer(WidgetTester tester, String label) =>
    tester.widget<Container>(
      find
          .ancestor(
            of: find.text(label),
            matching: find.byType(Container),
          )
          .first,
    );

void main() {
  testWidgets('计算器按键使用连续圆角、运算符高亮与渐变等号', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(builder: (context, setState) {
          var expr = '200+';
          return Keypad(
            expression: expr,
            onChanged: (v) => setState(() => expr = v),
            onDone: () {},
            editing: true,
          );
        }),
      ),
    ));

    final digit = _keyContainer(tester, '5').decoration as ShapeDecoration;
    expect(digit.shape, isA<RoundedSuperellipseBorder>());
    expect((digit.shape as RoundedSuperellipseBorder).borderRadius,
        BorderRadius.circular(16));

    // 最近按下的运算符加深，其余运算符保持淡底。
    final activeOp = _keyContainer(tester, '+').decoration as ShapeDecoration;
    expect(activeOp.color, pal.orange.withValues(alpha: 0.22));
    final idleOp = _keyContainer(tester, '×').decoration as ShapeDecoration;
    expect(idleOp.color, pal.orange.withValues(alpha: 0.10));

    final equals = _keyContainer(tester, '=').decoration as ShapeDecoration;
    expect(equals.gradient, isA<LinearGradient>());
  });

  testWidgets('数字输入弹层显示实时算式预览并可清屏', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    double? result;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
            builder: (context) => ElevatedButton(
                  onPressed: () async {
                    result = await appAskNumber(context, title: '金额');
                  },
                  child: const Text('open'),
                )),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    for (final key in ['2', '0', '0', '+', '5', '0']) {
      await tester.tap(find.descendant(
        of: find.byType(Keypad),
        matching: find.text(key),
      ));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('= 250'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.cancel_outlined));
    await tester.pump();
    expect(find.text('= 250'), findsNothing);

    await tester.tap(find.text('保存').hitTestable().first);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(result, 0);
  });
}
