import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  testWidgets('记汇丰信用卡消费触发积分提示后，保存仍会关闭页面（不再误以为保存不了）', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _c();
    final s = c.store!;
    final before = s.state.records.length;

    await tester.pumpWidget(MaterialApp(
      home: Builder(
          builder: (ctx) => ElevatedButton(
                onPressed: () => Navigator.of(ctx).push(MaterialPageRoute(
                  builder: (_) => EditorPage(
                    controller: c,
                    defaultMonth: nowMonth(),
                    preset: {
                      'accountId': 'pulse',
                      'amount': 500,
                      'catId': 'dining'
                    },
                  ),
                )),
                child: const Text('打开记账页'),
              )),
    ));
    await tester.tap(find.text('打开记账页'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.byType(EditorPage), findsOneWidget);

    // 点底部保存（新建时为「完成」）
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));

    // 关键断言：页面应已关闭，回到入口按钮——证明积分提示没有阻断关页流程
    expect(find.byType(EditorPage), findsNothing, reason: '积分提示不应阻断保存后的关闭页面');
    expect(find.text('打开记账页'), findsOneWidget);
    expect(s.state.records.length, greaterThan(before), reason: '这笔消费应已落库');
  });
}
