import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/reminders/presentation/pages/todo_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('待办完成和删除操作提供明确的辅助功能标签', (tester) async {
    // Flutter 3.50 的 testWidgets 默认 semanticsEnabled=true，框架会自动
    // ensureSemantics 并在结束时释放句柄；不要再手动创建，否则会重复。
    final json = jsonDecode(File('assets/sample_state.json').readAsStringSync())
        as Map<String, dynamic>;
    json['todos'] = [
      {'id': 'todo_accessibility', 'title': '测试待办', 'done': false},
    ];
    final controller = AppController()..replaceState(IcostState.fromJson(json));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: TodoPage(controller: controller),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final completeControl = find.bySemanticsLabel('标记为已完成：测试待办');
    expect(completeControl, findsOneWidget);
    expect(tester.getRect(completeControl).width, greaterThanOrEqualTo(40));
    expect(tester.getRect(completeControl).height, greaterThanOrEqualTo(40));
    expect(find.byTooltip('删除待办：测试待办'), findsOneWidget);
    final deleteButton = tester.widget<IconButton>(
      find.ancestor(
        of: find.byTooltip('删除待办：测试待办'),
        matching: find.byType(IconButton),
      ),
    );
    expect(deleteButton.constraints!.minWidth, greaterThanOrEqualTo(40));
    expect(deleteButton.constraints!.minHeight, greaterThanOrEqualTo(40));
  });
}
