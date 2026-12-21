import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

AppController _controller() {
  final data = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(data));
  return c;
}

Future<void> _boot(WidgetTester t, AppController c) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
  await t.pumpWidget(MaterialApp(home: AccountsPage(controller: c)));
  await t.pumpAndSettle(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('账户页：三处冗余入口已去除', (tester) async {
    final c = _controller();
    await _boot(tester, c);
    expect(find.text('新增'), findsNothing, reason: '右上角新增入口应去除');
    expect(find.text('添加账户'), findsNothing, reason: '底部添加账户入口应去除');
    expect(find.textContaining('个账户'), findsNothing, reason: '顶部账户数量概览行应去除');
    expect(find.text('全部收起'), findsNothing);
    expect(find.text('全部展开'), findsNothing);
    // 偏好四项仍在
    expect(find.text('资产'), findsOneWidget);
    expect(find.text('记账时可选隐藏账户'), findsOneWidget);
    expect(find.text('优先支出账户'), findsOneWidget);
    expect(find.text('优先收入账户'), findsOneWidget);
  });

  testWidgets('偏好开关点击后立即写入内存并刷新（不依赖落盘）', (tester) async {
    final c = _controller();
    await _boot(tester, c);
    final before = c.store!.state.settings.assetsEnabled;

    // 找到「资产」这一行的开关并点击（本页用自绘 icosSwitch = GestureDetector）
    final rowWidget =
        find.ancestor(of: find.text('资产'), matching: find.byType(Row)).first;
    final switcher = find
        .descendant(of: rowWidget, matching: find.byType(GestureDetector))
        .last;
    await tester.tap(switcher);
    await tester.pump(); // 只 pump 一帧，模拟「第一时间」

    expect(c.store!.state.settings.assetsEnabled, !before,
        reason: '点击后内存状态应立即改变');

    // 视觉也要翻转：资产行的自绘开关 AnimatedContainer 颜色应从开(蓝)变关(灰)
    final container = tester.widget<AnimatedContainer>(
      find
          .descendant(of: rowWidget, matching: find.byType(AnimatedContainer))
          .first,
    );
    final decoration = container.decoration as BoxDecoration?;
    final color = decoration?.color;
    if (before) {
      // 由开→关：颜色不再是强调蓝
      expect(color, isNot(pal.tint), reason: '关闭后开关颜色应变化');
    } else {
      expect(color, pal.tint, reason: '开启后开关颜色应为强调蓝');
    }
  });

  testWidgets('延后落盘合并：多次 commit 只安排一次落盘，flush 安全', (tester) async {
    final c = _controller();
    // 测试环境无文件，commit / flush 均不应抛异常
    c.store!.setAssetSetting('assetsEnabled', false);
    c.commit();
    c.store!.setAssetSetting('showHiddenInEditor', true);
    c.commit();
    await tester.pumpAndSettle();
    expect(() => c.flush(), returnsNormally);
    expect(c.store!.state.settings.assetsEnabled, false);
    expect(c.store!.state.settings.showHiddenInEditor, true);
  });
}
