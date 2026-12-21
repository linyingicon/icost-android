import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/app/app_shell.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  group('全面屏返回手势', () {
    test('主 Manifest 声明 enableOnBackInvokedCallback，确保手势返回交给 Flutter', () {
      final xml =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(xml, contains('android:enableOnBackInvokedCallback="true"'),
          reason: 'targetSdk 36 下必须注册 OnBackInvokedCallback，'
              '否则二三级页面边缘滑动返回会直接 finish Activity 退出 app');
    });
  });

  group('资产页添加按钮位置', () {
    testWidgets('+ 按钮在「资产」大标题左侧，不再靠右', (tester) async {
      await _size(tester);
      final c = _c();
      await tester.pumpWidget(
          MaterialApp(home: AppShell(controller: c, initialIndex: 1)));
      await tester.pumpAndSettle(const Duration(milliseconds: 350));

      final addCenter = tester.getCenter(find.byKey(const Key('assets-add')));
      // 大标题「资产」是 34 号字，取该文本的左边缘作为左对齐基准
      final titleRect = tester.getRect(find.text('资产').first);
      expect(addCenter.dx, lessThan(titleRect.left + 40),
          reason: '加号应与页面标题左对齐，位于左侧，而不是被 Spacer 推到右边');
      // 左侧留白不应过大（原实现 Spacer 把它推到 ~350 的位置）
      expect(addCenter.dx, lessThan(120), reason: '加号中心应落在屏幕左侧区域');
    });
  });
}
