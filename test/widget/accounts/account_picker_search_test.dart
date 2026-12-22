import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/accounts/presentation/widgets/account_picker.dart';

AppController _c() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t, [Size s = const Size(390, 844)]) async {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  testWidgets('账户选择器支持按名称搜索并过滤列表', (tester) async {
    await _size(tester);
    final s = _c().store!;
    final accounts = s.state.accounts.where((a) => !a.hidden).toList();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
            builder: (ctx) => ElevatedButton(
                  onPressed: () =>
                      showAccountPicker(ctx, title: '选择账户', accounts: accounts),
                  child: const Text('open'),
                )),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // 搜索框存在
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('招商银行'), findsOneWidget);
    expect(find.text('汇丰香港'), findsOneWidget);

    // 搜索「招商」：只剩招商银行
    await tester.enterText(find.byType(TextField), '招商');
    await tester.pumpAndSettle();
    expect(find.text('招商银行'), findsOneWidget);
    expect(find.text('汇丰香港'), findsNothing);
    expect(find.text('没有找到匹配的账户'), findsNothing);

    // 搜索无结果：给出提示
    await tester.enterText(find.byType(TextField), '不存在的账户xyz');
    await tester.pumpAndSettle();
    expect(find.text('没有找到匹配的账户'), findsOneWidget);
  });

  testWidgets('同一银行多张卡时，选择器展示卡号后四位并支持按卡号搜索', (tester) async {
    await _size(tester);
    final s = _c().store!;
    final accounts = s.state.accounts
        .where((a) => !a.hidden && (a.type == 'fund' || a.type == 'credit'))
        .take(2)
        .toList();
    accounts[0].raw['name'] = '招商银行';
    accounts[0].raw['cardNo'] = '6222000000001234';
    accounts[1].raw['name'] = '招商银行';
    accounts[1].raw['cardNo'] = '6225000000005678';

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
            builder: (ctx) => ElevatedButton(
                  onPressed: () =>
                      showAccountPicker(ctx, title: '选择账户', accounts: accounts),
                  child: const Text('open'),
                )),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // 名称主体与尾号分开排版：长名称被省略时尾号仍独立完整显示。
    expect(find.text('（1234）'), findsOneWidget);
    expect(find.text('（5678）'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '5678');
    await tester.pumpAndSettle();
    expect(find.text('（1234）'), findsNothing);
    expect(find.text('（5678）'), findsOneWidget);
  });

  testWidgets('系统键盘弹出时弹层底部留出键盘高度，搜索结果不被遮挡', (tester) async {
    await _size(tester);
    const keyboardHeight = 300.0;
    final s = _c().store!;
    final accounts = s.state.accounts.where((a) => !a.hidden).toList();

    await tester.pumpWidget(MaterialApp(
      // 通过 builder 注入 viewInsets，模拟系统键盘弹出；bottom sheet 会继承
      // 这个 MediaQuery（builder 的 child 包含 Navigator，位于 sheet 之上）。
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
            viewInsets: const EdgeInsets.only(bottom: keyboardHeight)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
            builder: (ctx) => ElevatedButton(
                  onPressed: () =>
                      showAccountPicker(ctx, title: '选择账户', accounts: accounts),
                  child: const Text('open'),
                )),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // 回归：此前弹层不随键盘上移，搜索结果被系统键盘盖住。
    // 现在弹层根部的 Padding.bottom 应等于键盘高度，把内容顶到键盘之上。
    final hasKeyboardPadding = tester
        .widgetList<Padding>(find.byType(Padding))
        .any((p) =>
            p.padding.resolve(TextDirection.ltr).bottom == keyboardHeight);
    expect(hasKeyboardPadding, isTrue, reason: '键盘弹出时弹层应留出键盘高度，让搜索结果保持可见');

    // 搜索仍然可用
    await tester.enterText(find.byType(TextField), '汇丰');
    await tester.pumpAndSettle();
    expect(find.text('汇丰香港'), findsOneWidget);
    expect(find.text('招商银行'), findsNothing);
  });

  testWidgets('账户选择器默认不展示 Reward+（支出/收入不可选积分账户）', (tester) async {
    await _size(tester);
    final s = _c().store!;
    final accounts = s.state.accounts.where((a) => !a.hidden).toList();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
            builder: (ctx) => ElevatedButton(
                  onPressed: () =>
                      showAccountPicker(ctx, title: '选择账户', accounts: accounts),
                  child: const Text('open'),
                )),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // 默认（allowRc=false）：积分账户被兜底剔除，搜索「积分」也找不到。
    expect(find.text('Reward+'), findsNothing);
    await tester.enterText(find.byType(TextField), '积分');
    await tester.pumpAndSettle();
    expect(find.text('Reward+'), findsNothing);
  });

  test('账户弹出性能：预计算行数据 + 快速动画 + 行重绘隔离', () {
    final src =
        File('lib/features/accounts/presentation/widgets/account_picker.dart')
            .readAsStringSync();
    final palette = File('lib/shared/theme/app_colors.dart').readAsStringSync();
    // 副标题/余额/图标在弹层打开前一次算好，StatefulBuilder 只做字符串过滤
    expect(src.contains('final rows = list.map((a) {'), isTrue,
        reason: '账户行数据应一次性预计算');
    expect(src.contains('haystack:'), isTrue,
        reason: '搜索串应预计算，避免每次按键重复 toLowerCase');
    expect(src.contains('rows.where((r) => r.haystack.contains(q))'), isTrue,
        reason: '过滤应基于预计算的 haystack，不重复调用 subtitle/trailing 回调');
    expect(src.contains('leading: r.leading'), isTrue,
        reason: '图标 widget 应复用预计算结果，不重复构造 Image.asset');
    // 每行 RepaintBoundary 隔离重绘
    expect(src.contains('RepaintBoundary('), isTrue,
        reason: '账户行应隔离重绘，键盘/搜索时不连带重绘每行');
    // 高频选择器使用更快的弹层动画
    expect(src.contains('animationStyle: kFastSheetAnimation'), isTrue,
        reason: '账户弹层应使用快速动画减少弹出等待感');
    expect(palette.contains('kFastSheetAnimation = AnimationStyle('), isTrue);
    expect(
        palette.contains(
            'sheetAnimationStyle: animationStyle ?? kIosSheetAnimation'),
        isTrue,
        reason: 'showAppSheet 应支持按需覆盖动画，默认仍是全局 iOS 手感');
  });

  testWidgets('转账场景 allowRc=true 时账户选择器展示并可选 Reward+', (tester) async {
    await _size(tester);
    final s = _c().store!;
    final accounts = s.state.accounts.where((a) => !a.hidden).toList();

    String? picked;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
            builder: (ctx) => ElevatedButton(
                  onPressed: () async {
                    picked = await showAccountPicker(ctx,
                        title: '选择转入账户', accounts: accounts, allowRc: true);
                  },
                  child: const Text('open'),
                )),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // 转账放行：Reward+ 出现在列表，搜索「积分」能找到。
    expect(find.text('Reward+'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '积分');
    await tester.pumpAndSettle();
    expect(find.text('Reward+'), findsOneWidget);

    // 点击可选中并返回其 id
    await tester.tap(find.text('Reward+'));
    await tester.pumpAndSettle();
    expect(picked, isNotNull);
    expect(picked, isNotEmpty);
    final rc = s.state.accounts.firstWhere((a) => a.type == 'rc');
    expect(picked, rc.id);
  });
}
