import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/features/benefits/presentation/pages/benefit_pages.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(390, 1400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('多选权益包：新增后随账本序列化，重启仍保留候选项与已标记状态', () {
    final c = _c();
    final p = c.store!.addBenefit({
      'id': 'choice-pkg',
      'name': '6选2 充电权益',
      'choiceLimit': 2,
      'choiceOptions': [
        {'name': '出行券', 'selected': true},
        {'name': '咖啡券', 'selected': false},
        {'name': '电影券', 'selected': true},
      ],
    });
    expect(p.raw['choiceLimit'], 2);
    final restored = IcostState.fromJson(
        jsonDecode(jsonEncode(c.store!.state.raw)) as Map<String, dynamic>);
    final saved = restored.benefits.firstWhere((b) => b.id == 'choice-pkg');
    expect(saved.raw['choiceLimit'], 2);
    final options = saved.raw['choiceOptions'] as List;
    expect(options.length, 3);
    expect((options[0] as Map)['selected'], isTrue);
    expect((options[2] as Map)['selected'], isTrue);
  });

  test('编辑时关闭多选会清除历史选项，避免继续占用次数', () {
    final c = _c();
    c.store!.addBenefit({
      'id': 'choice-pkg',
      'name': '6选1 充电权益',
      'choiceLimit': 1,
      'choiceOptions': [
        {'name': '出行券', 'selected': true},
      ],
    });
    c.store!.updateBenefit('choice-pkg', {
      'name': '普通券包',
      'choiceLimit': null,
      'choiceOptions': null,
    });
    final p = c.store!.benefit('choice-pkg')!;
    expect(p.raw.containsKey('choiceLimit'), isFalse);
    expect(p.raw.containsKey('choiceOptions'), isFalse);
  });

  testWidgets('账户详情手动标记已兑换、达到上限拦截、撤销后可重选', (tester) async {
    _size(tester);
    final c = _c();
    final store = c.store!;
    final account = store.addAccount({
      'id': 'benefit-choice',
      'name': '我的权益',
      'type': 'benefit',
      'balance': 0,
    });
    store.addBenefit({
      'id': 'choice-pkg',
      'name': '6选1 充电权益',
      'cardId': account.id,
      'choiceLimit': 1,
      'choiceOptions': [
        {'name': '出行券', 'selected': false},
        {'name': '咖啡券', 'selected': false},
        {'name': '电影券', 'selected': false},
      ],
    });
    await tester.pumpWidget(
        MaterialApp(home: AccountDetailPage(controller: c, account: account)));
    await tester.pumpAndSettle();

    expect(find.text('出行券'), findsOneWidget);
    expect(find.textContaining('已选 0 / 1 次'), findsWidgets);

    await tester.tap(find.widgetWithText(ListTile, '出行券'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已选 1 / 1 次'), findsWidgets);

    // 上限保护：再点其他候选项不会改变已标记状态
    await tester.tap(find.widgetWithText(ListTile, '咖啡券'));
    await tester.pumpAndSettle();
    final options = store.benefit('choice-pkg')!.raw['choiceOptions'] as List;
    expect((options[0] as Map)['selected'], isTrue);
    expect((options[1] as Map)['selected'], isFalse);

    // 撤销后可以换一项
    await tester.tap(find.widgetWithText(ListTile, '出行券'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '电影券'));
    await tester.pumpAndSettle();
    final after = store.benefit('choice-pkg')!.raw['choiceOptions'] as List;
    expect((after[0] as Map)['selected'], isFalse);
    expect((after[2] as Map)['selected'], isTrue);
  });

  testWidgets('各候选券独立显示满减金额', (tester) async {
    _size(tester);
    final c = _c();
    final account =
        c.store!.addAccount({'id': 'faces', 'name': '权益', 'type': 'benefit'});
    c.store!.addBenefit({
      'id': 'faces-pkg',
      'name': '任选券',
      'cardId': account.id,
      'choiceLimit': 1,
      'choiceOptions': [
        {'name': '', 'threshold': 31, 'discount': 30, 'selected': false},
        {'name': '', 'threshold': 50, 'discount': 20, 'selected': false},
      ]
    });
    await tester.pumpWidget(
        MaterialApp(home: AccountDetailPage(controller: c, account: account)));
    await tester.pumpAndSettle();
    expect(find.text('满 31.00 减 30.00'), findsOneWidget);
    expect(find.text('满 50.00 减 20.00'), findsOneWidget);
    final restored = IcostState.fromJson(
        jsonDecode(jsonEncode(c.store!.state.raw)) as Map<String, dynamic>);
    final options = restored.benefits
        .firstWhere((b) => b.id == 'faces-pkg')
        .raw['choiceOptions'] as List;
    expect(options[1]['threshold'], 50);
    expect(options[1]['discount'], 20);
  });

  testWidgets('券包表单有多选开关与候选项输入', (tester) async {
    _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: BenefitFormPage(controller: c)));
    await tester.pumpAndSettle();
    expect(find.text('多选权益包'), findsOneWidget);
    expect(find.text('兑换后手动记录，不会在原平台兑换'), findsOneWidget);
    final multiSwitch = find.descendant(
      of: find.widgetWithText(SwitchListTile, '多选权益包'),
      matching: find.byType(Switch),
    );
    await tester.tap(multiSwitch);
    await tester.pumpAndSettle();
    expect(find.text('可选权益'), findsOneWidget);
    expect(find.text('可选次数'), findsOneWidget);
    expect(find.text('权益 1名称'), findsOneWidget);
    expect(find.byTooltip('删除选项 1'), findsOneWidget);
    await tester.tap(find.text('添加选项'));
    await tester.pumpAndSettle();
    expect(find.text('权益 2名称'), findsOneWidget);
    await tester.tap(find.byTooltip('删除选项 2'));
    await tester.pumpAndSettle();
    expect(find.text('权益 2名称'), findsNothing);
    expect(find.text('选项 1 · 满'), findsOneWidget);
    expect(find.text('选项 1 · 减'), findsOneWidget);
  });
}
