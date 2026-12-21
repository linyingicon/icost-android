import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/isolate/background_executor.dart';
import 'package:youshu_app/core/logging/app_logger.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/benefits/presentation/pages/benefit_pages.dart';

Map<String, dynamic> _raw() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  d['benefits'] = <dynamic>[];
  return d;
}

Finder _field(String hint) => find
    .byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == hint);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('P0-08 页面重复提交', () {
    testWidgets('权益表单快速双击保存只创建一张券包', (tester) async {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final c = AppController();
      addTearDown(c.dispose);
      c.replaceState(IcostState.fromJson(_raw()));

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

      await tester.enterText(_field('输入优惠券包名称'), '双击测试券包');
      await tester.enterText(_field('128'), '0');
      await tester.enterText(_field('12'), '2');
      final charge = _field('30');
      await tester.ensureVisible(charge);
      await tester.pumpAndSettle();
      await tester.enterText(charge, '20');
      await tester.pumpAndSettle();

      final save = find.text('保存');
      await tester.tap(save);
      await tester.tap(save, warnIfMissed: false);
      await tester.pumpAndSettle();

      final saved =
          c.store!.benefitPackages.where((p) => p.name == '双击测试券包').toList();
      expect(saved.length, 1, reason: '重复点击保存不能生成重复券包');
    });
  });

  group('P0-09 内存与资源释放', () {
    test('日志环形缓存有上限，任务完成后 active 归零且不持有大对象', () {
      for (var i = 0; i < 260; i++) {
        AppLogger.info('p0 log $i', scope: 'p0-test');
      }
      expect(AppLogger.recent.length, lessThanOrEqualTo(200));
      expect(BackgroundTaskExecutor.instance.activeTasks, 0);
    });

    test('syncController.dispose 可重复调用，取消定时器不抛异常', () {
      final c = AppController();
      addTearDown(c.dispose);
      c.syncController.dispose();
      c.syncController.dispose();
      expect(c.syncController, isNotNull);
    });
  });
}
