import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/benefits/presentation/pages/benefit_pages.dart';

Map<String, dynamic> _raw() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  d['benefits'] = <dynamic>[];
  return d;
}

AppController _controller() {
  final c = AppController();
  c.replaceState(IcostState.fromJson(_raw()));
  return c;
}

Finder _field(String hint) => find
    .byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == hint);

Future<void> _openForm(WidgetTester tester, AppController c) async {
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => BenefitFormPage(controller: c),
            )),
            child: const Text('open-form'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open-form'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('买券成本填 0 可以保存为券包，且不生成购买账单', (tester) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final c = _controller();
    addTearDown(c.dispose);
    await _openForm(tester, c);

    await tester.enterText(_field('输入优惠券包名称'), '免费领券包');
    await tester.enterText(_field('128'), '0');
    await tester.enterText(_field('12'), '2');
    await tester.ensureVisible(_field('30'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('30'), '20');
    await tester.pumpAndSettle();

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final list =
        c.store!.benefitPackages.where((p) => p.name == '免费领券包').toList();
    expect(list, hasLength(1), reason: '成本为 0 应允许保存');
    expect(list.single.cost, 0);
    expect(c.store!.hasBenefitPurchase(list.single.id), isFalse,
        reason: '成本为 0 不产生 0 元购买账单');
  });

  testWidgets('买券成本填负数会被拦截，不新增券包', (tester) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final c = _controller();
    addTearDown(c.dispose);
    await _openForm(tester, c);

    await tester.enterText(_field('输入优惠券包名称'), '负成本券');
    await tester.enterText(_field('128'), '-1');
    await tester.enterText(_field('12'), '2');
    await tester.ensureVisible(_field('30'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('30'), '20');
    await tester.pumpAndSettle();

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.text('请输入有效的买券成本、券总数、充电原价和每券抵扣'), findsOneWidget);
    expect(c.store!.benefitPackages.where((p) => p.name == '负成本券'), isEmpty);
  });
}
