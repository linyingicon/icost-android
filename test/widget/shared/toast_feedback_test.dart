import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/shared/widgets/common.dart';

void main() {
  testWidgets('全局 Toast 默认将错误文案显示为错误图标', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
          builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showAppToast(context, '保存失败，请重试'),
                  child: const Text('show'),
                ),
              )),
    ));
    await tester.tap(find.text('show'));
    await tester.pump();
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsNothing);
  });

  testWidgets('全局 Toast 默认将成功文案显示为成功图标', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
          builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showAppToast(context, '保存成功'),
                  child: const Text('show'),
                ),
              )),
    ));
    await tester.tap(find.text('show'));
    await tester.pump();
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsNothing);
  });

  testWidgets('Toast 显式 ok 参数优先于文案自动判断', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
          builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showAppToast(context, '操作失败', ok: true),
                  child: const Text('show'),
                ),
              )),
    ));
    await tester.tap(find.text('show'));
    await tester.pump();
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
  });
}
