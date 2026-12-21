import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:youshu_app/core/isolate/background_executor.dart';
import 'package:youshu_app/core/isolate/isolate_manager.dart';
import 'package:youshu_app/core/security/encryption_service.dart';

/// 任务 04：后台 Isolate 超时及失败测试。
///
/// 已有 `p0_background_executor_test.dart` 覆盖「异常抛出」与 singleFlight 合并，
/// 但从未真正触发 [BackgroundTaskExecutor.run] 的 timeout 分支。本文件补齐：
/// 超时直接抛 TimeoutException、计数正确、singleFlight 超时后清理 key 可重试，
/// 以及后台解码/解密入口对损坏输入返回失败而非回退主线程。

Future<int> _slowTask(int x) async {
  await Future<void>.delayed(const Duration(seconds: 3));
  return x;
}

Future<int> _fastTask(int x) async => x * 2;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('任务04 后台 Isolate 超时及失败', () {
    test('后台任务超时：抛 TimeoutException、失败计数+1、活跃归零、不回主线程', () async {
      final beforeFailed = BackgroundTaskExecutor.instance.failedTasks;
      await expectLater(
        BackgroundTaskExecutor.instance.run<int, int>(
          entry: _slowTask,
          message: 1,
          label: 'iso.timeout',
          timeout: const Duration(milliseconds: 60),
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(BackgroundTaskExecutor.instance.failedTasks, beforeFailed + 1);
      expect(BackgroundTaskExecutor.instance.activeTasks, 0,
          reason: '超时后活跃任务必须归零');
      expect(BackgroundTaskExecutor.instance.lastLabel, 'iso.timeout');
      expect(
          BackgroundTaskExecutor.instance.lastError, isA<TimeoutException>());
    });

    test('singleFlight 内后台任务超时后移除 key，允许同 key 重试', () async {
      await expectLater(
        BackgroundTaskExecutor.instance.singleFlight<int>(
          key: 'iso-timeout-single',
          task: () => BackgroundTaskExecutor.instance.run<int, int>(
            entry: _slowTask,
            message: 2,
            label: 'iso.timeout.single',
            timeout: const Duration(milliseconds: 60),
          ),
        ),
        throwsA(isA<TimeoutException>()),
      );
      // 超时结束后 key 应被清理，同 key 的新任务可正常执行。
      await BackgroundTaskExecutor.instance.idle;
      final retried = await BackgroundTaskExecutor.instance.singleFlight<int>(
        key: 'iso-timeout-single',
        task: () => BackgroundTaskExecutor.instance.run<int, int>(
          entry: _fastTask,
          message: 21,
          label: 'iso.retry',
        ),
      );
      expect(retried, 42);
    });

    test('后台解码/解析入口对损坏输入返回失败结果，不抛异常、不回主线程', () {
      final key = DataCipher.generateKey();
      final badDecode = decodeAndParseSealedStateInBackground(<String, dynamic>{
        'key': key,
        'sealed': 'YSC1:%FF-not-base64%',
        'hash': 'x',
      });
      expect(badDecode['ok'], isFalse);
      expect(badDecode['state'], isNull);

      final emptyDecode = decodeAndParseSealedStateInBackground(
          <String, dynamic>{'key': key, 'sealed': ''});
      expect(emptyDecode['ok'], isFalse);
      expect(emptyDecode['reason'], 'decrypt');

      // 密封格式但内容损坏：base64 解码失败应返回 null（非密封文本按老明文透传是预期行为）。
      expect(
        decryptTextInBackground(
            <String, dynamic>{'key': key, 'raw': 'YSC1:%FF-invalid-base64%'}),
        isNull,
      );
      expect(
        decryptAndParseStateInBackground(
            <String, dynamic>{'key': key, 'raw': 'bad-cipher'}),
        isNull,
      );
    });

    test('后台任务成功路径：completedTasks 递增、lastLabel 更新、失败数不变', () async {
      final beforeDone = BackgroundTaskExecutor.instance.completedTasks;
      final beforeFailed = BackgroundTaskExecutor.instance.failedTasks;
      final result = await BackgroundTaskExecutor.instance.run<int, int>(
        entry: _fastTask,
        message: 9,
        label: 'iso.success',
      );
      expect(result, 18);
      expect(BackgroundTaskExecutor.instance.completedTasks, beforeDone + 1);
      expect(BackgroundTaskExecutor.instance.failedTasks, beforeFailed,
          reason: '成功任务不得计入失败数');
      expect(BackgroundTaskExecutor.instance.activeTasks, 0);
      expect(BackgroundTaskExecutor.instance.lastLabel, 'iso.success');
    });

    test('singleFlight 并发失败：所有等待者收到同一异常，结束后 key 可重试', () async {
      final f1 = BackgroundTaskExecutor.instance.singleFlight<int>(
        key: 'iso-concurrent-fail',
        task: () => BackgroundTaskExecutor.instance.run<int, int>(
          entry: _slowTask,
          message: 1,
          label: 'iso.concurrent.fail',
          timeout: const Duration(milliseconds: 50),
        ),
      );
      final f2 = BackgroundTaskExecutor.instance.singleFlight<int>(
        key: 'iso-concurrent-fail',
        task: () => BackgroundTaskExecutor.instance.run<int, int>(
          entry: _fastTask,
          message: 1,
          label: 'iso.concurrent.fail.2',
        ),
      );
      // 两个订阅者都拿到超时异常；第二个 task 因单飞未真正执行。
      final results = await Future.wait([
        f1.then((_) => 'ok', onError: (_) => 'err'),
        f2.then((_) => 'ok', onError: (_) => 'err')
      ]);
      expect(results, ['err', 'err']);
      await BackgroundTaskExecutor.instance.idle;
      final retried = await BackgroundTaskExecutor.instance.singleFlight<int>(
        key: 'iso-concurrent-fail',
        task: () => BackgroundTaskExecutor.instance.run<int, int>(
          entry: _fastTask,
          message: 4,
          label: 'iso.concurrent.retry',
        ),
      );
      expect(retried, 8, reason: '失败后 key 必须清理，同 key 可重试');
    });

    test('启动链路各后台重活均有超时保护，失败不回主线程同步执行', () {
      final executor =
          File('lib/core/isolate/background_executor.dart').readAsStringSync();
      final db =
          File('lib/core/database/database_manager.dart').readAsStringSync();
      final ctrl = File('lib/app/app_controller.dart').readAsStringSync();

      // 统一执行器：超时参数 + 超时直接抛出 + 不回退主线程。
      expect(
          executor, contains('Duration timeout = const Duration(seconds: 30)'));
      expect(
          executor, contains('compute<M, R>(entry, message).timeout(timeout)'));
      expect(executor, contains('rethrow'));

      // 启动解析/解密/编码/迁移各自有超时，且统一走后台 compute。
      expect(db, contains('compute(parseIcostStateText, plain)'));
      expect(db, contains('.timeout(const Duration(seconds: 30))'));
      expect(db, contains('.timeout(const Duration(seconds: 90))'));
      expect(ctrl, contains('Duration(seconds: 120)'));
      expect(ctrl, contains('runBootMigrationsEntry'));

      // 后台迁移失败只保留原始数据，禁止在主 isolate 同步重跑。
      final start =
          ctrl.indexOf('Future<void> _applyBootMigrationsInBackground');
      final body = ctrl.substring(start, start + 2400);
      expect(body, contains('catch (_)'));
      expect(body, contains('return;'));
      expect(body, isNot(contains('runBootMigrations(')));
      expect(body, isNot(contains('IcostState.fromJson')));
    });
  });
}
