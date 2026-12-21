import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/automation/presentation/pages/recurring_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<AppController> _openAdd(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() => tester.view.reset());
  final c = _c();
  await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: RecurringPage(controller: c))));
  await tester.pumpAndSettle(const Duration(milliseconds: 200));
  await tester.tap(find.byIcon(Icons.add).first);
  await tester.pumpAndSettle(const Duration(milliseconds: 300));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('本金为空点保存时给出明确提示而不是静默失败', (tester) async {
    await _openAdd(tester);
    // 只填名称，不填本金
    await tester.enterText(find.byType(TextField).at(0), '测试分期');
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('创建分期'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('请输入大于 0 的本金'), findsOneWidget,
        reason: '本金无效时应提示用户，而不是静默关闭页面');
  });

  testWidgets('本金有效点保存后给出成功提示并写入分期', (tester) async {
    final c = await _openAdd(tester);
    await tester.enterText(find.byType(TextField).at(0), '成功分期');
    await tester.enterText(find.byType(TextField).at(1), '9000');
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('创建分期'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final items =
        c.store!.state.periodic.where((p) => '${p['name']}' == '成功分期').toList();
    expect(items.length, 1, reason: '有效输入应写入一条分期');
    expect(find.textContaining('已添加'), findsWidgets, reason: '保存后应提示用户新增成功');
  });
}
