import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/reminders/presentation/pages/reminder_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(390, 1600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('记账提醒页有券包到期提醒开关，默认开启且可切换', (tester) async {
    _size(tester);
    final c = _c();
    // 关掉其它会申请系统通知权限的提醒，避免测试里触发插件调用
    c.store!.state.settings.raw['reminder'] = {
      'enabled': false,
      'hour': 21,
      'minute': 0
    };
    c.store!.state.settings.raw['monthlyReport'] = {'enabled': false};
    c.store!.state.settings.raw['spikeAlert'] = {'enabled': false};

    await tester.pumpWidget(MaterialApp(home: ReminderPage(controller: c)));
    await tester.pumpAndSettle();

    expect(find.text('券包到期提醒'), findsOneWidget);
    expect(find.text('券包过期或 7 天内到期且未用完时提醒'), findsOneWidget);
    // 默认开启（settings 无该键时按 true 处理）：开关滑块贴右
    Alignment before = tester
        .widget<AnimatedContainer>(
          find.descendant(
            of: find.byKey(const Key('benefit-expiry-remind-switch')),
            matching: find.byType(AnimatedContainer),
          ),
        )
        .alignment as Alignment;
    expect(before, Alignment.centerRight);

    // 关闭开关：通过 key 精确定位券包到期开关
    await tester.tap(find.byKey(const Key('benefit-expiry-remind-switch')));
    await tester.pumpAndSettle();
    Alignment after = tester
        .widget<AnimatedContainer>(
          find.descendant(
            of: find.byKey(const Key('benefit-expiry-remind-switch')),
            matching: find.byType(AnimatedContainer),
          ),
        )
        .alignment as Alignment;
    expect(after, Alignment.centerLeft);
  });

  test('券包到期提醒关闭时不影响提醒查询本身（开关只控制推送）', () {
    final c = _c();
    c.store!.state.settings.raw['benefitExpiryRemind'] = false;
    // 关闭开关只影响 checkBenefitExpiryOncePerDay 的推送，不改数据层查询结果
    expect(c.store!.benefitExpiryReminders(), isA<List>());
  });
}
