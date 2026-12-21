import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/app/app_shell.dart';

import '../../source_reader.dart';

AppController _controller() {
  final c = AppController();
  final data = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  c.replaceState(IcostState.fromJson(data));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('刷新重构 · 源码级防回归', () {
    test('归档恢复走 commit，不再直接 notifyListeners 漏落盘', () {
      final src = readDartWithParts(
          'lib/features/benefits/presentation/pages/benefit_archived.dart');
      expect(src.contains('widget.controller.commit()'), isTrue,
          reason: '恢复券包必须走 commit 触发落盘');
      expect(src.contains('widget.controller.notifyListeners()'), isFalse,
          reason: '不应再出现绕过落盘的直接通知');
    });

    test('setBenefitArchived 只改内存（佐证必须走 commit）', () {
      final src = readDartWithParts('lib/data/datasources/store_benefits.dart');
      final start = src.indexOf('void setBenefitArchived(');
      expect(start, greaterThanOrEqualTo(0));
      final body = src.substring(start, start + 500);
      expect(body.contains('commit'), isFalse, reason: '数据层不自行落盘，UI 必须 commit');
    });

    test('setAutoCheckUpdate 无双重通知', () {
      final src = readDartWithParts('lib/app/app_controller.dart');
      final start = src.indexOf('void setAutoCheckUpdate(');
      final end = src.indexOf('\n  }', start);
      final body = src.substring(start, end + 4);
      expect(body.contains('commit()'), isTrue);
      expect(body.contains('notifyListeners()'), isFalse,
          reason: 'commit 已含通知，不应再手动通知一次');
    });

    test('AppShell 使用签名去重刷新', () {
      final src = readDartWithParts('lib/app/app_shell.dart');
      expect(src.contains('_computeShellSignature'), isTrue);
      final refreshStart = src.indexOf('void _refresh() {');
      final body = src.substring(refreshStart, refreshStart + 200);
      expect(body.contains('sig == _shellSignature'), isTrue,
          reason: '签名一致时应跳过重建');
    });
  });

  group('刷新重构 · 行为不变', () {
    testWidgets('多次 commit 后 AppShell 仍正常渲染与切页', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.reset());
      final c = _controller();
      await tester.pumpWidget(MaterialApp(home: AppShell(controller: c)));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));

      // 连续多次写操作：每次都触发全局通知，外壳签名去重不应破坏渲染
      for (var i = 0; i < 5; i++) {
        c.store!.state.settings.raw['probe'] = i;
        c.commit();
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(tester.takeException(), isNull);
      expect(find.byType(AppShell), findsOneWidget);
      // 底部导航仍在（外壳没被错误地整树丢掉）
      expect(find.text('账单'), findsWidgets);

      await tester.pumpWidget(const SizedBox.shrink());
      c.dispose();
    });

    testWidgets('影响外壳的字段变化后仍会重建（不漏刷新）', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.reset());
      final c = _controller();
      await tester.pumpWidget(MaterialApp(home: AppShell(controller: c)));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));

      // 关闭「图表」页签后通知：visible 列表变化必须让外壳重建
      c.store!.state.settings.raw['statsEnabled'] = false;
      c.commit();
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
      expect(find.byType(AppShell), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      c.dispose();
    });
  });
}
