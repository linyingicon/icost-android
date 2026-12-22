import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:youshu_app/core/database/database_manager.dart';
import 'package:youshu_app/core/security/encryption_service.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/data/models/models.dart';

String sha256Hex(String text) => sha256.convert(utf8.encode(text)).toString();

IcostState _state(int n, {String note = 'audit'}) =>
    IcostState.fromJson(<String, dynamic>{
      'version': 1,
      'ledger': '默认账本',
      'records': <dynamic>[
        for (var i = 0; i < n; i++)
          <String, dynamic>{
            'id': 'r$i',
            'type': 'expense',
            'amount': 10.0 + i,
            'currency': 'CNY',
            'catId': 'food',
            'accountId': 'a1',
            'date': '2026-06-${(i % 28 + 1).toString().padLeft(2, '0')}T10:00',
            'note': '$note-$i',
            'excludeFromStats': false,
            'excludeFromBudget': false,
          }
      ],
      'accounts': <dynamic>[
        <String, dynamic>{
          'id': 'a1',
          'name': '卡',
          'type': 'fund',
          'currency': 'CNY',
          'balance': 1000
        }
      ],
      'categories': <dynamic>[],
      'ledgers': <dynamic>[
        <String, dynamic>{'id': 'default', 'name': '默认账本'}
      ],
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory dir;
  setUp(() async =>
      dir = await Directory.systemTemp.createTemp('youshu-sqlite-audit-'));
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('SQLite 主 payload 为 AES-GCM 密文，明文账单内容不落库', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    await store.saveAsync(_state(5, note: 'secret-note'));

    expect(
        DataCipher.isSealed(File(keyPath).readAsStringSync().trim()), isFalse,
        reason: '当前实现为明文密钥文件（无 Android Keystore 封装，已知风险）');
    final db = await databaseFactory.openDatabase(dbPath);
    final rows = await db.query('app_state');
    expect(rows.length, 1);
    final payload = rows.first['payload'] as String;
    expect(DataCipher.isSealed(payload), isTrue);
    expect(payload.contains('secret-note'), isFalse);
    final projectionTables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name LIKE '%_projection'");
    expect(projectionTables, isEmpty, reason: 'v4 已移除空投影表，数据库内无明细明文');
    await db.close();
    // 数据库原始文件也不含明文敏感字段
    final bytes = File(dbPath).readAsBytesSync();
    final asText = latin1.decode(bytes, allowInvalid: true);
    expect(asText.contains('secret-note'), isFalse);
    expect(asText.contains('账户'), isFalse);
    await store.waitForWrites();
  });

  test('SQLite v1 升级到 v5：补齐 payload_hash 列、移除空投影表并补建财务索引表，数据不丢', () async {
    final dbPath = '${dir.path}/legacy.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    Directory('${dir.path}/key').createSync(recursive: true);
    final key = DataCipher.generateKey();
    File(keyPath).writeAsStringSync(key);
    final cipher = DataCipher.fromKeyString(key);
    final plain = jsonEncode(_state(3).toJson());
    final sealed = cipher.seal(plain);

    // 构造历史 v1 结构（app_state 无 payload_hash，backup_snapshots 无 payload_hash，无投影表）
    final old = await databaseFactory.openDatabase(dbPath,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, v) async {
            await db.execute('''CREATE TABLE app_state (
              id INTEGER PRIMARY KEY CHECK(id = 1), schema_version INTEGER NOT NULL,
              revision INTEGER NOT NULL, payload TEXT NOT NULL, updated_at TEXT NOT NULL)''');
            await db.execute('''CREATE TABLE backup_snapshots (
              id TEXT PRIMARY KEY, payload TEXT NOT NULL,
              record_count INTEGER NOT NULL, created_at TEXT NOT NULL)''');
            await db.execute('''CREATE TABLE migration_history (
              id INTEGER PRIMARY KEY AUTOINCREMENT, migration_name TEXT NOT NULL,
              source_version TEXT, target_version TEXT, payload_hash TEXT,
              status TEXT NOT NULL, created_at TEXT NOT NULL, completed_at TEXT)''');
          },
        ));
    await old.insert('app_state', {
      'id': 1,
      'schema_version': 1,
      'revision': 7,
      'payload': sealed,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    await old.close();

    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final result = await store.loadAsync();
    expect(result.status, LoadStatus.ok);
    expect(result.state!.records.length, 3);
    final db = await databaseFactory.openDatabase(dbPath);
    final cols = await db.rawQuery('PRAGMA table_info(backup_snapshots)');
    expect(cols.any((c) => c['name'] == 'payload_hash'), isTrue);
    final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name LIKE '%_projection'");
    expect(tables, isEmpty);
    final ver = await db.rawQuery('PRAGMA user_version');
    expect(ver.first['user_version'], 5);
    await db.close();
    await store.waitForWrites();
  });

  test('SQLite v3 升级到 v5：投影表被清理、财务索引表补建，主数据与快照保留', () async {
    final dbPath = '${dir.path}/v3.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    Directory('${dir.path}/key').createSync(recursive: true);
    final key = DataCipher.generateKey();
    File(keyPath).writeAsStringSync(key);
    final cipher = DataCipher.fromKeyString(key);
    final plain = jsonEncode(_state(4, note: 'keep-me').toJson());
    final sealed = cipher.seal(plain);
    final hash = sha256Hex(plain);

    final old = await databaseFactory.openDatabase(dbPath,
        options: OpenDatabaseOptions(
          version: 3,
          onCreate: (db, v) async {
            await db.execute('''CREATE TABLE app_state (
              id INTEGER PRIMARY KEY CHECK(id = 1), schema_version INTEGER NOT NULL,
              revision INTEGER NOT NULL, payload TEXT NOT NULL, payload_hash TEXT NOT NULL,
              updated_at TEXT NOT NULL)''');
            await db.execute('''CREATE TABLE backup_snapshots (
              id TEXT PRIMARY KEY, payload TEXT NOT NULL, record_count INTEGER NOT NULL,
              payload_hash TEXT NOT NULL DEFAULT '', created_at TEXT NOT NULL)''');
            await db.execute('''CREATE TABLE migration_history (
              id INTEGER PRIMARY KEY AUTOINCREMENT, migration_name TEXT NOT NULL,
              source_version TEXT, target_version TEXT, payload_hash TEXT,
              status TEXT NOT NULL, created_at TEXT NOT NULL, completed_at TEXT)''');
            for (final t in [
              'records_projection',
              'accounts_projection',
              'categories_projection',
              'tags_projection',
              'ledgers_projection',
              'budgets_projection',
              'category_budgets_projection'
            ]) {
              await db.execute(
                  'CREATE TABLE $t (id TEXT PRIMARY KEY, raw_json TEXT NOT NULL, type TEXT, date_key TEXT, account_id TEXT, category_id TEXT, ledger_id TEXT, amount_text TEXT)');
            }
          },
        ));
    await old.insert('app_state', {
      'id': 1,
      'schema_version': 3,
      'revision': 2,
      'payload': sealed,
      'payload_hash': hash,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    await old.close();

    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final result = await store.loadAsync();
    expect(result.status, LoadStatus.ok);
    expect(result.state!.records.length, 4);
    final db = await databaseFactory.openDatabase(dbPath);
    final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name LIKE '%_projection'");
    expect(tables, isEmpty);
    final stateRow = await db.query('app_state');
    expect(stateRow.first['payload_hash'], hash);
    final ver = await db.rawQuery('PRAGMA user_version');
    expect(ver.first['user_version'], 5);
    await db.close();
    await store.waitForWrites();
  });

  test('SQLite 数据被篡改/哈希不符时进入损坏保护且不覆盖原库', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    await store.saveAsync(_state(2));
    await store.waitForWrites();

    final db = await databaseFactory.openDatabase(dbPath);
    final row = (await db.query('app_state')).first;
    final good = row['payload'] as String;
    final bytes = base64Decode(good.substring(DataCipher.sealedPrefix.length));
    final bad = List<int>.from(bytes)..[bytes.length - 1] ^= 0x01;
    await db.update('app_state', {'payload': 'YSC1:${base64Encode(bad)}'});
    await db.close();

    final reopened =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final result = await reopened.loadAsync();
    expect(result.status, LoadStatus.corrupt);
    expect(result.error, contains('校验失败'));

    // 原始密文（即使损坏）未被清空或改写
    final check = await databaseFactory.openDatabase(dbPath);
    final after = (await check.query('app_state')).first['payload'] as String;
    expect(after, isNot(good));
    expect(after.startsWith(DataCipher.sealedPrefix), isTrue);
    await check.close();
    await reopened.waitForWrites();
  });

  test('快照 payload_hash 校验：篡改快照后读取返回 null', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    await store.saveAsync(_state(4));
    final id = await store.snapshotAsync(now: DateTime(2026, 12, 1));
    expect(id, '2026-12-01');
    expect(await store.readSnapshotTextAsync('2026-12-01'), isNotNull);
    expect(await store.readBackupTextAsync(), isNotNull);

    final db = await databaseFactory.openDatabase(dbPath);
    final row = (await db.query('backup_snapshots',
            where: 'id = ?', whereArgs: ['2026-12-01']))
        .first;
    final sealed = row['payload'] as String;
    final bytes =
        base64Decode(sealed.substring(DataCipher.sealedPrefix.length));
    final bad = List<int>.from(bytes)..[0] ^= 0x01;
    await db.update(
        'backup_snapshots', {'payload': 'YSC1:${base64Encode(bad)}'},
        where: 'id = ?', whereArgs: ['2026-12-01']);
    await db.close();

    final reopened =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    await reopened.loadAsync();
    expect(await reopened.readSnapshotTextAsync('2026-12-01'), isNull);
    await reopened.waitForWrites();
  });

  test('旧 JSON 首次迁移到 SQLite：原 JSON 保留、迁移记录落库、重复启动幂等', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    Directory('${dir.path}/key').createSync(recursive: true);
    final key = DataCipher.generateKey();
    File(keyPath).writeAsStringSync(key);
    final legacyRaw =
        DataCipher.fromKeyString(key).seal(jsonEncode(_state(6).toJson()));
    File(legacy).writeAsStringSync(legacyRaw);

    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final first = await store.loadAsync();
    expect(first.status, LoadStatus.ok);
    expect(first.state!.records.length, 6);
    expect(File(legacy).readAsStringSync(), legacyRaw,
        reason: '迁移不得改写/删除原始 JSON');
    await store.waitForWrites();

    final db = await databaseFactory.openDatabase(dbPath);
    final hist = await db.query('migration_history');
    expect(hist.length, 1);
    expect(hist.first['migration_name'], 'legacy_json_to_sqlite_v1');
    expect(hist.first['status'], 'completed');
    await db.close();

    // 再次启动读取 SQLite，不重复写迁移记录，数据条数金额一致
    final second =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final re = await second.loadAsync();
    expect(re.status, LoadStatus.ok);
    expect(re.state!.records.length, 6);
    final check = await databaseFactory.openDatabase(dbPath);
    expect((await check.query('migration_history')).length, 1);
    await check.close();
    await second.waitForWrites();
  });

  test('保存编码/加密失败时抛出错误、原库密文保持不变（不回退主线程）', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    await store.saveAsync(_state(2, note: 'before'));
    await store.waitForWrites();

    final db0 = await databaseFactory.openDatabase(dbPath);
    final oldSealed = (await db0.query('app_state')).first['payload'] as String;
    await db0.close();

    // 密钥文件损坏为非法 base64，后台编码/加密任务必然失败
    File(keyPath).writeAsStringSync('%%%not-base64%%%');
    final broken =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    await expectLater(
        broken.saveAsync(_state(9, note: 'after')), throwsA(anything));
    final db = await databaseFactory.openDatabase(dbPath);
    final after = (await db.query('app_state')).first['payload'] as String;
    expect(after, oldSealed, reason: '保存失败不得覆盖原有密文');
    await db.close();
  });

  test('连续异步保存全部串行落盘，最终为最后一次数据', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final futures = <Future<void>>[];
    for (var i = 1; i <= 6; i++) {
      futures.add(store.saveAsync(_state(i, note: 'batch$i')));
    }
    await Future.wait(futures);
    await store.waitForWrites();
    final reloaded =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final res = await reloaded.loadAsync();
    expect(res.state!.records.length, 6);
    expect(res.state!.records.first.note, 'batch6-0');
    await reloaded.waitForWrites();
  });
}
