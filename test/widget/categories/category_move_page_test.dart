import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/categories/presentation/pages/category_move_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  Future<void> size(WidgetTester t) async {
    t.view.physicalSize = const Size(390, 1200);
    t.view.devicePixelRatio = 1;
    await t.pump();
  }

  testWidgets('迁移全页：标题「迁移到」+ 副标题 + 目标分类列表', (tester) async {
    await size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(
      home: CategoryMovePage(
        controller: c,
        catId: 'food',
        catName: '餐饮',
        migrate: true,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('迁移到'), findsOneWidget);
    expect(find.text('含子分类的账单一并迁移'), findsOneWidget);
    expect(find.text('选择目标分类'), findsOneWidget);
    // 目标列表里有其它一级分类（交通），不含自身（餐饮）
    expect(find.text('交通'), findsOneWidget);
    final hint = find.text('点击目标分类即完成迁移');
    await tester.scrollUntilVisible(hint, 400,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(hint, findsOneWidget);
  });

  testWidgets('降级全页：标题「降级为二级分类」', (tester) async {
    await size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(
      home: CategoryMovePage(
        controller: c,
        catId: 'food',
        catName: '餐饮',
        migrate: false,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('降级为二级分类'), findsOneWidget);
    expect(find.text('自身及子分类一并挂到目标下'), findsOneWidget);
    final hint = find.text('点击目标分类即完成降级');
    await tester.scrollUntilVisible(hint, 400,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(hint, findsOneWidget);
  });

  testWidgets('点目标分类即降级并自动返回', (tester) async {
    final c = _c();
    bool popped = false;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                await Navigator.of(ctx).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => CategoryMovePage(
                      controller: c,
                      catId: 'food',
                      catName: '餐饮',
                      migrate: false,
                    ),
                  ),
                );
                popped = true;
              },
              child: const Text('go'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('交通'));
    await tester.pumpAndSettle();

    expect(popped, isTrue);
    final food = c.store!.state.categories.firstWhere((x) => x.id == 'food');
    expect(food.parentId, 'transport', reason: '餐饮应挂到交通下完成降级');
  });
}
