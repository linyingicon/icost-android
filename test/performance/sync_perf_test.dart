import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/backup/backup_service.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/core/database/database_manager.dart';

Map<String, dynamic> _state(String updatedAt) => {
      'ledger': '默认账本',
      'accounts': [
        {
          'id': 'a1',
          'name': 'A',
          'type': 'fund',
          'currency': 'CNY',
          'balance': 1
        },
      ],
      'records': [
        {
          'id': 'r1',
          'date': '2026-12-01T10:00:00.000',
          'type': 'expense',
          'catId': 'c1',
          'accountId': 'a1',
          'amount': 12.5,
          'currency': 'CNY',
          'note': '午餐'
        },
      ],
      'categories': [],
      'tags': [],
      'syncMeta': {'updatedAt': updatedAt},
      'settings': {
        'pin': '',
        'password': false,
        'faceId': false,
        'webdav': <String, dynamic>{
          'url': 'https://dav.example.com',
          'user': 'me',
          'pass': 'secret'
        },
        'cloudbase': <String, dynamic>{
          'env': 'env-1',
          'password': 'pw',
          'loggedIn': true
        },
      },
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('异步导出/解析与同步版本一致', () {
    test('jsonAsync 与 json 输出一致且已脱敏', () async {
      final s = IcostState.fromJson(_state('2026-12-01T00:00:00.000Z'));
      final sync = Exporter.json(s);
      final asyncText = await Exporter.jsonAsync(s);
      expect(asyncText, sync);
      final decoded = jsonDecode(asyncText) as Map<String, dynamic>;
      final settings = decoded['settings'] as Map<String, dynamic>;
      expect((settings['webdav'] as Map)['pass'], '');
      expect((settings['cloudbase'] as Map)['password'], '');
      expect((settings['cloudbase'] as Map)['loggedIn'], false);
    });

    test('parseAsync 与 parse 结果一致', () async {
      final text = jsonEncode(_state('2026-12-02T00:00:00.000Z'));
      final a = Exporter.parse(text);
      final b = await Exporter.parseAsync(text);
      expect(b, isNotNull);
      expect(b!.records.length, a!.records.length);
      expect(b.syncUpdatedAt, a.syncUpdatedAt);
    });

    test('parseAsync 对非法文本返回 null', () async {
      expect(await Exporter.parseAsync('not a json'), isNull);
      expect(await Exporter.parseAsync('{"foo":1}'), isNull);
    });
  });

  group('业务指纹排除同步时间戳', () {
    test('仅 syncMeta.updatedAt 不同时指纹相同', () {
      final a = encodeStatePayload(_state('2026-12-01T00:00:00.000Z'));
      final b = encodeStatePayload(_state('2026-12-09T12:34:56.000Z'));
      expect(a.fingerprint, b.fingerprint);
      // 完整文本仍应不同（含时间戳），保证落盘 payload 前进
      expect(a.plain, isNot(b.plain));
    });

    test('业务数据变化时指纹不同', () {
      final base = _state('2026-12-01T00:00:00.000Z');
      final a = encodeStatePayload(base);
      final changed = Map<String, dynamic>.from(base);
      changed['records'] = [
        ...base['records'] as List,
        {
          'id': 'r2',
          'date': '2026-12-02T10:00:00.000',
          'type': 'expense',
          'catId': 'c1',
          'accountId': 'a1',
          'amount': 9.9,
          'currency': 'CNY',
          'note': '咖啡'
        },
      ];
      final b = encodeStatePayload(changed);
      expect(a.fingerprint, isNot(b.fingerprint));
    });
  });

  group('commitQuietly 轻量保存', () {
    test('不触发全局通知、不前进 syncUpdatedAt', () async {
      final c = AppController();
      c.replaceState(IcostState.fromJson(_state('2026-12-01T00:00:00.000Z')));
      final before = c.state!.syncUpdatedAt;
      var notifications = 0;
      void listener() => notifications++;
      c.addListener(listener);
      c.store!.setWebDav(<String, dynamic>{'url': 'https://new.example.com'});
      c.commitQuietly();
      await Future<void>.delayed(Duration.zero);
      c.removeListener(listener);
      expect(notifications, 0);
      expect(c.state!.syncUpdatedAt, before);
      expect(c.store!.webdavMap()['url'], 'https://new.example.com');
    });
  });
}
