import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/import_export/presentation/pages/csv_import_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('没有账户时 CSV 仍导入账单并保留为未关联账户', (tester) async {
    final json = jsonDecode(File('assets/sample_state.json').readAsStringSync())
        as Map<String, dynamic>;
    json['accounts'] = <dynamic>[];
    json['records'] = <dynamic>[];
    final controller = AppController()..replaceState(IcostState.fromJson(json));

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: CsvImportPage(controller: controller),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('填入示例'));
    await tester.pump();
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('解析并预览'));
    await tester.pumpAndSettle();

    final importButton = find.widgetWithText(ElevatedButton, '导入 7 笔');
    expect(importButton, findsOneWidget);
    await tester.tap(importButton);
    await tester.pumpAndSettle();

    expect(controller.store!.state.records, isNotEmpty);
    expect(controller.store!.state.records.every((r) => r.accountId.isEmpty),
        isTrue);
    expect(controller.store!.state.accounts, isEmpty);
  });
}
