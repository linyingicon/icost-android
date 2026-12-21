import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/app/app_shell.dart';
import 'package:youshu_app/features/settings/presentation/pages/profile_page.dart';

AppController _c() {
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
  test('默认设置是完整模式', () {
    final st =
        IcostState.fromJson(<String, dynamic>{'settings': <String, dynamic>{}});
    expect(st.settings.appMode, 'full');
    expect(st.settings.simpleMode, isFalse);
  });

  testWidgets('我的页：完整模式显示全部功能分组', (tester) async {
    await _size(tester, const Size(390, 2600));
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ProfilePage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 模式切换入口始终在
    expect(find.text('使用模式'), findsOneWidget);
    expect(find.text('完整模式'), findsOneWidget);
    expect(find.text('简易模式'), findsOneWidget);
    // 完整模式：全部功能可见（分组已合并为 记账 / 资产与存钱 / 数据与安全 / 系统与关于）
    for (final label in [
      '图表管理',
      '标签管理',
      '资产管理',
      '数据与安全',
      '系统与关于',
      '外观',
      '记账提醒'
    ]) {
      expect(find.text(label), findsOneWidget, reason: '完整模式应显示 $label');
    }
  });

  testWidgets('我的页：切到简易模式后只留记账相关，且能切回', (tester) async {
    await _size(tester, const Size(390, 2600));
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ProfilePage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 点击「简易模式」行
    await tester.tap(find.text('简易模式'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(c.store!.state.settings.appMode, 'simple');
    expect(c.store!.state.settings.simpleMode, isTrue);

    // 记账相关保留
    for (final label in ['账本管理', '分类管理', '预算管理', '记账模板', '分期管理', '周期管理']) {
      expect(find.text(label), findsOneWidget, reason: '简易模式应保留 $label');
    }
    // 非记账功能隐藏
    for (final label in [
      '图表管理',
      '标签管理',
      '资产管理',
      '货币与汇率',
      '跨设备同步',
      '备份与同步',
      '密码保护',
      '数据与系统',
      '外观',
      '记账提醒'
    ]) {
      expect(find.text(label), findsNothing, reason: '简易模式应隐藏 $label');
    }
    // 切换入口仍在，可切回完整模式
    expect(find.text('完整模式'), findsOneWidget);
    await tester.tap(find.text('完整模式'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(c.store!.state.settings.appMode, 'full');
    expect(find.text('资产管理'), findsOneWidget);
  });

  testWidgets('AppShell：简易模式底部只显示账单与记账', (tester) async {
    await _size(tester, const Size(390, 844));
    final c = _c();
    c.store!.state.settings.raw['appMode'] = 'simple';
    await tester.pumpWidget(MaterialApp(home: AppShell(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 底栏只有账单与记账，没有资产/存钱/图表
    expect(find.text('账单'), findsWidgets);
    expect(find.text('记账'), findsWidgets);
    for (final label in ['资产', '存钱', '图表']) {
      expect(find.text(label), findsNothing, reason: '简易模式底栏应隐藏 $label');
    }
  });

  testWidgets('AppShell：完整模式底部显示全部页签', (tester) async {
    await _size(tester, const Size(390, 844));
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: AppShell(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    for (final label in ['账单', '资产', '存钱', '图表', '记账']) {
      expect(find.text(label), findsWidgets, reason: '完整模式底栏应显示 $label');
    }
  });
}
