import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:youshu_app/core/database/database_manager.dart';
import 'package:youshu_app/core/security/encryption_service.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';

/// 任务 07：旧 JSON 账本迁移完整性检查。
///
/// 现有迁移测试只验证 records 数量/金额与原 JSON 保留；本文件补齐：
/// 含多分区（账本/分类/预算/券包/设置/自动化规则）与未知字段的旧 JSON，
/// 经 SQLite 首次迁移 + 重载后，所有分区字段与未知字段完整无损、幂等。

Map<String, dynamic> _richLegacy() => <String, dynamic>{
      'version': 1,
      'ledger': '旧账本',
      'modelSchemaVersion': 2,
      // 未知字段必须保留
      'futureField': 'keep-me',
      'records': <dynamic>[
        <String, dynamic>{
          'id': 'old-r1',
          'type': 'expense',
          'amount': 12.34,
          'currency': 'CNY',
          'catId': 'old-cat',
          'accountId': 'old-acc',
          'date': '2025-01-05T09:30',
          'note': '旧流水',
          'ledger': '旧账本',
          'customFutureField': 'keep-0',
          'tagIds': ['old-tag'],
        },
        <String, dynamic>{
          'id': 'old-r2',
          'type': 'income',
          'amount': 500.0,
          'currency': 'CNY',
          'catId': 'old-salary',
          'accountId': 'old-acc',
          'date': '2025-02-01T10:00',
          'note': '旧工资',
        },
      ],
      'accounts': <dynamic>[
        <String, dynamic>{
          'id': 'old-acc',
          'name': '旧账户',
          'type': 'fund',
          'currency': 'CNY',
          'balance': 1234.5,
          'multiCur': true,
          'subs': [
            {'code': 'CNY', 'balance': 1000.0},
            {'code': 'HKD', 'balance': 300.0},
          ],
        }
      ],
      'categories': <dynamic>[
        {'id': 'old-cat', 'name': '旧分类', 'type': 'expense'},
        {'id': 'old-salary', 'name': '旧收入', 'type': 'income'},
      ],
      'tags': <dynamic>[
        {'id': 'old-tag', 'name': '旧标签'},
      ],
      'ledgers': <dynamic>[
        {'id': 'l-old', 'name': '旧账本'},
      ],
      'budget': <String, dynamic>{'monthly': 3000.0},
      'benefits': <dynamic>[
        <String, dynamic>{
          'id': 'old-benefit',
          'name': '旧券包',
          'cost': 20,
          'total': 5,
          'charge': 50,
          'cut': 15,
        }
      ],
      'automationRules': <dynamic>[
        <String, dynamic>{
          'id': 'old-rule',
          'name': '旧规则',
          'priority': 10,
          'enabled': true,
          'conditions': {'type': 'expense'},
          'actions': {'setCategoryId': 'old-cat'},
        }
      ],
      'settings': <String, dynamic>{
        'currency': 'CNY',
        'profileName': '旧昵称',
      },
      'syncMeta': <String, dynamic>{'updatedAt': '2025-03-01T00:00:00.000Z'},
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory dir;
  setUp(() async =>
      dir = await Directory.systemTemp.createTemp('youshu-legacy-int-'));
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('多分区旧 JSON 迁移到 SQLite：所有分区与未知字段完整无损', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    Directory('${dir.path}/key').createSync(recursive: true);
    final key = DataCipher.generateKey();
    File(keyPath).writeAsStringSync(key);
    final raw = _richLegacy();
    final sealed = DataCipher.fromKeyString(key).seal(jsonEncode(raw));
    File(legacy).writeAsStringSync(sealed);

    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final first = await store.loadAsync();
    expect(first.status, LoadStatus.ok, reason: '${first.error}');
    await store.waitForWrites();

    final st = first.state!;
    // 所有分区完整
    expect(st.records.length, 2);
    expect(st.records.first.note, '旧流水');
    expect(st.records.first.note.contains('旧'), isTrue);
    expect((st.raw['accounts'] as List).first['id'], 'old-acc');
    expect((st.raw['categories'] as List).length, 2);
    expect((st.raw['tags'] as List).length, 1);
    expect((st.raw['ledgers'] as List).length, 1);
    expect((st.raw['budget'] as Map)['monthly'], 3000.0);
    expect((st.raw['benefits'] as List).length, 1);
    expect((st.raw['automationRules'] as List).length, 1);
    expect(st.raw['settings']['profileName'], '旧昵称');
    // 未知字段保留
    expect(st.raw['futureField'], 'keep-me');
    expect(st.records.first.raw['customFutureField'], 'keep-0');
    expect(st.records.first.tagIds, ['old-tag']);
    // 多币种账户 subs 完整
    final acc = (st.raw['accounts'] as List).first as Map;
    expect((acc['subs'] as List).length, 2);

    // 原 JSON 未被改写
    expect(File(legacy).readAsStringSync(), sealed);
  });

  test('首次启动旧 JSON 损坏：返回 corrupt，不写空账本、不产生迁移记录', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    Directory('${dir.path}/key').createSync(recursive: true);
    final key = DataCipher.generateKey();
    File(keyPath).writeAsStringSync(key);
    // 无法解密的旧 JSON 原文（不是本密钥的密文、也不是合法明文 JSON）。
    final brokenLegacy = 'YSC1:%FF-broken-legacy%';
    File(legacy).writeAsStringSync(brokenLegacy);

    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final result = await store.loadAsync();
    expect(result.status, LoadStatus.corrupt, reason: '损坏旧 JSON 不得被当成空账本正常启动');
    expect(result.state, isNull);
    await store.waitForWrites();

    // 旧文件原文保留；数据库不该被写入空账本或迁移记录。
    expect(File(legacy).readAsStringSync(), brokenLegacy);
    final db = await databaseFactory.openDatabase(dbPath);
    final rows = await db.query('app_state');
    final hist = await db.query('migration_history');
    expect(rows, isEmpty, reason: '损坏数据不得写入任何主 payload');
    expect(hist, isEmpty, reason: '未成功迁移不得写迁移记录');
    await db.close();
  });

  test('迁移后重载：字段一致且迁移记录幂等（不重复迁移）', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    Directory('${dir.path}/key').createSync(recursive: true);
    final key = DataCipher.generateKey();
    File(keyPath).writeAsStringSync(key);
    final raw = _richLegacy();
    File(legacy)
        .writeAsStringSync(DataCipher.fromKeyString(key).seal(jsonEncode(raw)));

    final first =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    await first.loadAsync();
    await first.waitForWrites();

    final reopened =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final again = await reopened.loadAsync();
    expect(again.status, LoadStatus.ok, reason: '${again.error}');
    await reopened.waitForWrites();

    final st = again.state!;
    expect(st.records.length, 2);
    expect(st.records.first.raw['customFutureField'], 'keep-0');
    expect(st.raw['futureField'], 'keep-me');
    expect(st.raw['budget']['monthly'], 3000.0);
    expect(st.raw['benefits'].length, 1);
    expect(st.raw['automationRules'].length, 1);

    final db = await databaseFactory.openDatabase(dbPath);
    final hist = await db.query('migration_history');
    expect(hist.length, 1, reason: '重复启动不得重复写迁移记录');
    expect(hist.first['status'], 'completed');
    await db.close();
  });
}
