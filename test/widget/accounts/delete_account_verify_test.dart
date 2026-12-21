import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import '../../source_reader.dart';

/// 「账户和账单一起删除」的随机验证码二次确认：
/// 系统生成 4 位码让用户照着输入，输对才返回 true；仅删账户不触发。
void main() {
  test('randomVerifyCode 生成 4 位数字', () {
    final code = randomVerifyCode();
    expect(code.length, 4);
    expect(int.tryParse(code), isNotNull);
    final n = int.parse(code);
    expect(n, inInclusiveRange(1000, 9999));
    for (var i = 0; i < 50; i++) {
      final c = int.parse(randomVerifyCode());
      expect(c, inInclusiveRange(1000, 9999));
    }
  });

  // 用可变容器承接 async 回调结果：tap 打开后 dialog 异步返回，需 pump 完再读。
  final result = ValueNotifier<bool?>(null);

  Future<void> openVerify(WidgetTester tester, {required String code}) async {
    result.value = null;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result.value =
                  await appVerifyCode(context, message: '删除后不可恢复', code: code);
            },
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
  }

  testWidgets('输入正确验证码返回 true', (tester) async {
    await openVerify(tester, code: '4826');
    expect(find.text('4826'), findsOneWidget, reason: '应展示随机码供用户输入');
    await tester.enterText(find.byType(TextField), '4826');
    await tester.tap(find.widgetWithText(TextButton, '确认删除'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(result.value, isTrue);
  });

  testWidgets('验证码错误：提示且不关闭，改对后确认成功', (tester) async {
    await openVerify(tester, code: '9137');
    await tester.enterText(find.byType(TextField), '1111');
    await tester.tap(find.widgetWithText(TextButton, '确认删除'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('验证码不正确，请重新输入'), findsOneWidget);
    expect(result.value, isNull, reason: '输错时不应关闭，也不应返回成功');

    await tester.enterText(find.byType(TextField), '9137');
    await tester.tap(find.widgetWithText(TextButton, '确认删除'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(result.value, isTrue);
  });

  testWidgets('点取消返回 false', (tester) async {
    await openVerify(tester, code: '2048');
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(result.value, isFalse);
  });

  test('只有「账户和账单一起删除」才触发验证码，仅删账户不触发', () {
    final src = readDartWithParts(
        'lib/features/accounts/presentation/pages/accounts_page.dart');
    expect(src, contains('if (withRecords)'), reason: '验证码只在连带删除时触发');
    final pos = src.indexOf('if (withRecords)');
    final seg = src.substring(pos, pos + 350);
    expect(seg, contains('appVerifyCode'), reason: '连带删除分支应调用验证码确认');
    expect(seg, contains('if (!verified) return false'));
  });
}
