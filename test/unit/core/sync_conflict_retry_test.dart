import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/sync/sync_engine.dart';
import 'package:youshu_app/data/models/models.dart';

Map<String, dynamic> _raw(String updatedAt, {List<Map<String, dynamic>>? recs}) =>
    <String, dynamic>{
      'version': 1,
      'modelSchemaVersion': 2,
      'ledger': '默认账本',
      'records': recs ??
          [
            {
              'id': 'r1',
              'type': 'expense',
              'amount': 10,
              'currency': 'CNY',
              'catId': 'food',
              'accountId': 'a1',
              'date': '2026-06-01T10:00',
              'note': '本机',
            }
          ],
      'accounts': [
        {
          'id': 'a1',
          'name': '本机卡',
          'type': 'fund',
          'currency': 'CNY',
          'balance': 10
        }
      ],
      'categories': [
        {'id': 'food', 'name': '餐饮', 'type': 'expense'}
      ],
      'tags': <dynamic>[],
      'ledgers': [
        {'id': '默认账本', 'name': '默认账本'}
      ],
      'settings': <String, dynamic>{
        'cloudbase': <String, dynamic>{
          'username': 'u',
          'password': 'p',
          'loggedIn': true,
          'env': 'env',
          'autoSync': true,
          'lastAt': '2026-06-01 10:00',
        }
      },
      'syncMeta': {'updatedAt': updatedAt},
    };

Future<AppController> _conflicted() async {
  final c = AppController();
  c.replaceState(IcostState.fromJson(_raw('2026-06-02T00:00:00.000Z')));
  final remote = jsonEncode(_raw('2026-06-03T00:00:00.000Z', recs: [
    {
      'id': 'r2',
      'type': 'expense',
      'amount': 20,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'a1',
      'date': '2026-06-02T10:00',
      'note': '云端新增',
    },
  ]));
  final pulled = await c.applyRemoteIfNewer(remote, channel: 'cloud');
  expect(pulled, isFalse);
  expect(c.lastSyncConflict, isTrue);
  expect(c.hasPendingSyncConflict, isTrue);
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('P2 F4 同步冲突处理', () {
    test('采用云端：覆盖本机并清除冲突', () async {
      final c = await _conflicted();
      addTearDown(c.dispose);
      final msg = await c.syncController.resolveSyncConflict('remote');
      expect(msg, contains('已采用云端版本'));
      expect(c.state!.records.single.id, 'r2');
      expect(c.hasPendingSyncConflict, isFalse);
      expect(c.lastSyncConflict, isFalse);
    });

    test('合并双方：保留两边账单，上传成功后清除冲突', () async {
      final c = await _conflicted();
      addTearDown(c.dispose);
      String? uploaded;
      final msg = await c.syncController.resolveSyncConflict('merge',
          uploader: (channel, text) async {
        uploaded = text;
        return true;
      });
      expect(msg, contains('已合并双方数据'));
      expect(c.state!.records.map((r) => r.id).toSet(), {'r1', 'r2'});
      expect(uploaded, isNotNull);
      expect(uploaded, contains('r2'));
      expect(c.hasPendingSyncConflict, isFalse);
    });

    test('保留本机：上传失败保留冲突，上传成功清除冲突', () async {
      final c = await _conflicted();
      addTearDown(c.dispose);
      final fail = await c.syncController.resolveSyncConflict('local',
          uploader: (_, __) async => false);
      expect(fail, contains('上传本机版本失败'));
      expect(c.hasPendingSyncConflict, isTrue);
      expect(c.state!.records.single.id, 'r1',
          reason: '保留本机且上传失败时本机数据不变');

      String? uploaded;
      final ok = await c.syncController.resolveSyncConflict('local',
          uploader: (_, text) async {
        uploaded = text;
        return true;
      });
      expect(ok, contains('已保留本机版本'));
      expect(uploaded, contains('r1'));
      expect(c.hasPendingSyncConflict, isFalse);
    });
  });

  group('P2 F5 退避重试参数', () {
    test('退避间隔为 30s / 2m / 10m，最多 3 次', () {
      expect(SyncController.retryDelays, const [
        Duration(seconds: 30),
        Duration(minutes: 2),
        Duration(minutes: 10),
      ]);
      expect(SyncController.retryDelayFor(0), const Duration(seconds: 30));
      expect(SyncController.retryDelayFor(1), const Duration(minutes: 2));
      expect(SyncController.retryDelayFor(2), const Duration(minutes: 10));
      expect(SyncController.retryDelayFor(5), const Duration(minutes: 10));
      expect(SyncController.retryDelays.length, 3);
    });
  });
}
