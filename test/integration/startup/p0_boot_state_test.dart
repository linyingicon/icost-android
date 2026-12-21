import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/app/bootstrap/startup_coordinator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('P0-01 启动阶段状态机', () {
    test('初始状态全部 pending，按阶段推进到 homeReady 成功', () {
      var state = BootState.initial();
      for (final p in BootPhase.values) {
        expect(state.statusOf(p), BootPhaseStatus.pending);
      }
      for (final p in BootPhase.values) {
        state = state.start(p);
        expect(state.statusOf(p), BootPhaseStatus.running);
        expect(state.currentRunning, p);
        state = state.succeed(p);
        expect(state.statusOf(p), BootPhaseStatus.success);
      }
      expect(state.isReady, isTrue);
      expect(state.hasFailure, isFalse);
      expect(state.recoverable, isFalse);
    });

    test('阶段失败进入 recoverable 且保留明确错误信息与失败阶段', () {
      var state = BootState.initial();
      state = state.start(BootPhase.dataLoad);
      state = state.fail(BootPhase.dataLoad, '数据解密超时', isRecoverable: true);
      expect(state.statusOf(BootPhase.dataLoad), BootPhaseStatus.recoverable);
      expect(state.hasFailure, isTrue);
      expect(state.recoverable, isTrue);
      expect(state.failedPhase, BootPhase.dataLoad);
      expect(state.failureMessage, '数据解密超时');
      expect(state.isReady, isFalse);
    });

    test('启动超时兜底只读空状态，且再次调用不覆盖已有 store', () {
      final c = AppController();
      addTearDown(c.dispose);
      expect(c.store, isNull);
      c.forceBootReady();
      expect(c.store, isNotNull);
      expect(c.readOnly, isTrue, reason: '超时兜底必须是只读，绝不覆盖原始账本');
      expect(c.bootState.recoverable, isTrue);
      expect(c.bootState.failureMessage, contains('超时'));
      final first = c.store;
      c.forceBootReady();
      expect(identical(c.store, first), isTrue);
    });

    test('并发 load 单飞：重复调用复用同一 Future，不会重复初始化', () async {
      final c = AppController();
      addTearDown(c.dispose);
      final f1 = c.load();
      final f2 = c.load();
      expect(identical(f1, f2), isTrue, reason: '同一时刻只允许一个启动 Future');
      await f1;
      // 加载结束后允许重试（单飞标记已释放），retryLoad 可再次启动。
      final f3 = c.retryLoad();
      expect(f3, isA<Future<void>>());
      await f3;
    });
  });
}
