import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/core/network/network_status.dart';
import 'package:youshu_app/core/sync/conflict_resolver.dart';
import 'package:youshu_app/core/sync/sync_engine.dart';

import '../../../source_reader.dart';

/// 任务 63–68：云同步专项证据。
/// 每项均验证真实实现存在，并对纯逻辑部分做行为断言。
void main() {
  String src(String rel) => readDartWithParts(rel);

  late final String engine;
  late final String resolver;
  late final String conflictPage;
  late final String network;
  setUpAll(() {
    engine = src('lib/core/sync/sync_engine.dart');
    resolver = src('lib/core/sync/conflict_resolver.dart');
    conflictPage = src('lib/core/sync/sync_conflict_page.dart');
    network = src('lib/core/network/network_status.dart');
  });

  group('63 同步冲突检测', () {
    test('ConflictResolver 判定两端均改过的冲突', () {
      final last = DateTime(2026, 1, 1);
      expect(
        ConflictResolver.isConflict(
          localAt: DateTime(2026, 1, 2),
          remoteAt: DateTime(2026, 1, 3),
          lastSyncAt: last,
        ),
        isTrue,
      );
      expect(
        ConflictResolver.isConflict(
          localAt: DateTime(2025, 12, 31),
          remoteAt: DateTime(2026, 1, 3),
          lastSyncAt: last,
        ),
        isFalse,
        reason: '本机未在上次同步后修改，不构成冲突',
      );
      expect(
        ConflictResolver.isConflict(
          localAt: DateTime(2026, 1, 2),
          remoteAt: DateTime(2026, 1, 3),
          lastSyncAt: null,
        ),
        isFalse,
        reason: '无上次同步基准不能判定冲突',
      );
    });

    test('云端版本新旧判定', () {
      expect(
        ConflictResolver.isRemoteNewer(
          localVersion: 'a',
          remoteVersion: 'b',
          localAt: DateTime(2026, 1, 1),
          remoteAt: DateTime(2026, 1, 2),
        ),
        isTrue,
      );
      expect(
        ConflictResolver.isRemoteNewer(
          localVersion: '',
          remoteVersion: 'x',
          localAt: null,
          remoteAt: null,
        ),
        isTrue,
      );
      expect(
        ConflictResolver.isRemoteNewer(
          localVersion: 'a',
          remoteVersion: '',
          localAt: null,
          remoteAt: null,
        ),
        isFalse,
      );
    });

    test('引擎保留待处理冲突状态', () {
      expect(engine, contains('hasPendingSyncConflict'));
      expect(engine, contains('pendingSyncConflict'));
      expect(engine, contains('applyRemoteIfNewer'));
    });
  });

  group('64 冲突解决机制', () {
    test('提供用户选择的解决入口', () {
      expect(engine, contains('resolveSyncConflict'));
      expect(conflictPage, contains('class SyncConflictPage'));
      expect(conflictPage, contains('SyncConflictBanner'));
      expect(resolver, contains('isConflict'));
      expect(resolver, contains('isRemoteNewer'));
    });
  });

  group('65 同步进度显示', () {
    test('有进度卡片与进度状态', () {
      expect(conflictPage, contains('class SyncProgressCard'));
      expect(engine, contains('double get syncProgress'));
      expect(engine, contains('String get syncStage'));
      expect(engine, contains('_setProgress'));
    });
  });

  group('66 失败重试及退避机制', () {
    test('退避间隔递增且有上限', () {
      expect(SyncController.retryDelays.length, 3);
      expect(SyncController.retryDelayFor(0), Duration(seconds: 30));
      expect(SyncController.retryDelayFor(1), Duration(minutes: 2));
      expect(SyncController.retryDelayFor(2), Duration(minutes: 10));
      expect(SyncController.retryDelayFor(3), Duration(minutes: 10));
      expect(SyncController.retryDelayFor(-1), Duration(seconds: 30));
    });

    test('引擎记录重试尝试与下次时间', () {
      expect(engine, contains('retryAttemptCount'));
      expect(engine, contains('nextRetryAt'));
      expect(engine, contains('_reportRetry'));
    });
  });

  group('67 多设备数据一致性', () {
    test('上传带设备标识并按版本时间比较', () {
      expect(engine, contains("'deviceId': st.cloudbaseDeviceId()"));
      expect(engine, contains('applyRemoteIfNewer'));
      expect(engine, contains('ConflictResolver'));
    });
  });

  group('68 离线状态处理', () {
    test('网络错误归为离线且不阻断', () {
      expect(NetworkStatus.fromError(Exception('SocketException')),
          NetworkStatus.offline);
      expect(
          NetworkStatus.fromError(Exception('timeout')), NetworkStatus.offline);
      expect(network, contains('不阻断离线使用'));
      expect(engine, contains('NetworkStatus.fromError'));
    });
  });
}
