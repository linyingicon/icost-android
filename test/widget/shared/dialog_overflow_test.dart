import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/automation/presentation/pages/recurring_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('小屏下新增分期页面可滚动到全部字段，保存按钮始终可见', (tester) async {
    // 模拟较小安卓机逻辑分辨率
    const h = 640.0;
    tester.view.physicalSize = const Size(360, h);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: RecurringPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    await tester.tap(find.byIcon(Icons.add).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('新增分期'), findsOneWidget);

    // 首屏字段都在屏幕内
    for (final label in ['名称', '本金', '扣款账户', '分类']) {
      final f = find.text(label);
      expect(f, findsWidgets, reason: '$label 应出现在表单中');
      final rect = tester.getRect(f.first);
      expect(rect.bottom, lessThanOrEqualTo(h + 1),
          reason: '$label 超出屏幕底部（被裁剪）');
    }

    // 底部按钮固定在 footer，不随列表滚动
    final save = tester.getRect(find.widgetWithText(ElevatedButton, '创建分期'));
    debugPrint('创建分期按钮 bottom=${save.bottom.toStringAsFixed(0)}');
    expect(save.bottom, lessThanOrEqualTo(h + 1), reason: '创建分期按钮超出屏幕底部（被裁剪）');

    // 向下滚动可以到达记账模式等靠后的字段（列表可滚动，不溢出）
    await tester.scrollUntilVisible(find.text('记账模式'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('记账模式'), findsWidgets);
  });
}
