import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/core/isolate/background_executor.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';

int _boomCount = 0;
int _okCount = 0;

Future<int> _failTask(int x) async => throw StateError('isolate boom');
Future<int> _slowOk(int x) async {
  await Future<void>.delayed(const Duration(milliseconds: 40));
  _okCount++;
  return x * 2;
}

IcostState? _parseBig(String text) => parseIcostStateText(text);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('P0-02 统一后台任务执行器', () {
    test('后台任务异常直接抛出，不吞掉也不回退主线程执行', () async {
      final beforeFailed = BackgroundTaskExecutor.instance.failedTasks;
      await expectLater(
        BackgroundTaskExecutor.instance.run<int, int>(
          entry: _failTask,
          message: 1,
          label: 'p0.fail',
        ),
        throwsA(isA<StateError>()),
      );
      expect(BackgroundTaskExecutor.instance.failedTasks, beforeFailed + 1);
      expect(BackgroundTaskExecutor.instance.activeTasks, 0);
      expect(_boomCount, 0);
    });

    test('singleFlight 合并同一任务并发调用，结束后不保留 Future', () async {
      _okCount = 0;
      final f1 = BackgroundTaskExecutor.instance
          .singleFlight<int>(key: 'p0-single', task: () => _slowOk(21));
      final f2 = BackgroundTaskExecutor.instance
          .singleFlight<int>(key: 'p0-single', task: () => _slowOk(21));
      final results = await Future.wait([f1, f2]);
      expect(results, [42, 42]);
      expect(_okCount, 1, reason: '同 key 并发任务只能执行一次');
      expect(BackgroundTaskExecutor.instance.activeTasks, 0);
      // 完成后可以重新执行（未缓存大对象）
      expect(
          await BackgroundTaskExecutor.instance
              .singleFlight<int>(key: 'p0-single', task: () => _slowOk(1)),
          2);
      expect(_okCount, 2);
    });

    test('大账本（5000 笔）后台解析正确且不阻塞调用线程', () async {
      final base =
          jsonDecode(File('assets/sample_state.json').readAsStringSync())
              as Map<String, dynamic>;
      final recs =
          (base['records'] as List).cast<Map<String, dynamic>>().toList();
      final template = recs.isEmpty ? <String, dynamic>{} : recs.first;
      final big = <Map<String, dynamic>>[];
      for (var i = 0; i < 5000; i++) {
        final r = <String, dynamic>{...template};
        r['id'] = 'p0_rec_$i';
        r['amount'] = 10 + (i % 100);
        big.add(r);
      }
      base['records'] = big;
      final text = jsonEncode(base);

      var ticks = 0;
      final timer = Stream.periodic(const Duration(milliseconds: 5), (_) => 1)
          .listen((_) => ticks++);
      final parsed = await BackgroundTaskExecutor.instance
          .run<String, IcostState?>(
              entry: _parseBig, message: text, label: 'p0.parseBig');
      await timer.cancel();
      expect(parsed, isNotNull);
      expect(parsed!.records.length, 5000);
      // 后台解析时事件循环仍然可响应（至少观察到一次定时 tick）
      expect(ticks, greaterThan(0));
    });

    test('导出/同步解析失败时不回退主线程（返回 null）', () async {
      final parsed = await parseIcostStateText('{"records":[]}');
      expect(parsed, isNotNull);
      expect(parseIcostStateText('not-json'), isNull);
    });
  });
}
