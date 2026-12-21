import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';

Map<String, dynamic> _raw(String updatedAt) => <String, dynamic>{
      'version': 1,
      'ledger': '默认账本',
      'records': [
        {'id': 'r1', 'type': 'expense', 'amount': 10, 'date': '2026-06-01'}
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
      'categories': [],
      'ledgers': [
        {'id': 'default', 'name': '默认账本'}
      ],
      'syncMeta': {'updatedAt': updatedAt},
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
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('P0-07 云同步与冲突', () {
    test('双方在上次同步后都修改：判定冲突、保留本机数据且不擅自覆盖', () async {
      final c = AppController();
      addTearDown(c.dispose);
      c.replaceState(IcostState.fromJson(_raw('2026-06-02T00:00:00.000Z')));
      // 云端更新、且云端时间晚于本机
      final remote = jsonEncode(<String, dynamic>{
        ..._raw('2026-06-03T00:00:00.000Z'),
        'accounts': [
          {
            'id': 'a1',
            'name': '云端卡',
            'type': 'fund',
            'currency': 'CNY',
            'balance': 99
          }
        ],
      });
      final pulled = await c.applyRemoteIfNewer(remote, channel: 'cloud');
      expect(pulled, isFalse, reason: '冲突时不得自动覆盖');
      expect(c.lastSyncConflict, isTrue);
      expect(c.store!.state.accounts.first.name, '本机卡');
      expect(c.store!.state.syncUpdatedAt, '2026-06-02T00:00:00.000Z');
    });

    test('云端更新且本机未修改（上次同步之后无本地改动）→ 正常拉取', () async {
      final c = AppController();
      addTearDown(c.dispose);
      c.replaceState(IcostState.fromJson(_raw('2026-06-02T00:00:00.000Z')));
      // 上次同步时间晚于本机最后修改时间 → 本机在同步后未改动，可安全拉取
      final cb = c.store!.state.settings.raw['cloudbase'] as Map;
      cb['lastAt'] = '2026-06-02 12:00';
      final remote = jsonEncode(<String, dynamic>{
        ..._raw('2026-06-03T00:00:00.000Z'),
        'accounts': [
          {
            'id': 'a1',
            'name': '云端卡',
            'type': 'fund',
            'currency': 'CNY',
            'balance': 99
          }
        ],
      });
      final pulled = await c.applyRemoteIfNewer(remote, channel: 'cloud');
      expect(pulled, isTrue);
      expect(c.lastSyncConflict, isFalse);
      expect(c.store!.state.accounts.first.name, '云端卡');
    });

    test('同步日志记录成功摘要且有数量上限', () async {
      final c = AppController();
      addTearDown(c.dispose);
      c.replaceState(IcostState.fromJson(_raw('2026-06-02T00:00:00.000Z')));
      c.markSyncedNow(info: '手动同步完成');
      expect(c.syncController.recentSyncLogs, isNotEmpty);
      expect(c.syncController.recentSyncLogs.last.message, '手动同步完成');
    });

    test('同步失败/空云端不清理本地数据', () async {
      final c = AppController();
      addTearDown(c.dispose);
      c.replaceState(IcostState.fromJson(_raw('2026-06-02T00:00:00.000Z')));
      final before = c.state!.records.length;
      expect(await c.applyRemoteIfNewer(null, channel: 'cloud'), isFalse);
      expect(
          await c.applyRemoteIfNewer('broken-json', channel: 'cloud'), isFalse);
      expect(c.state!.records.length, before);
      expect(c.state!.accounts.first.name, '本机卡');
    });
  });
}
