import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:youshu_app/core/database/database_manager.dart';
import 'package:youshu_app/core/database/database_version.dart';
import 'package:youshu_app/core/security/encryption_service.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/data/models/models.dart';

Map<String, dynamic> _financeStateRaw({int subs = 1}) => <String, dynamic>{
      'version': 1,
      'ledger': '默认账本',
      'records': <dynamic>[
        <String, dynamic>{
          'id': 'r1',
          'type': 'expense',
          'amount': 32.5,
          'currency': 'CNY',
          'catId': 'food',
          'accountId': 'a1',
          'date': '2026-12-01T10:00',
          'note': '旧数据必须保留',
        },
      ],
      'accounts': <dynamic>[
        <String, dynamic>{
          'id': 'a1',
          'name': '储蓄卡',
          'type': 'fund',
          'currency': 'CNY',
          'balance': 1000,
          'subs': <dynamic>[
            <String, dynamic>{'code': 'CNY', 'balance': 1000}
          ],
        },
      ],
      'categories': <dynamic>[
        <String, dynamic>{'id': 'food', 'name': '餐饮', 'type': 'expense'},
      ],
      'ledgers': <dynamic>[
        <String, dynamic>{'id': 'default', 'name': '默认账本'},
      ],
      // v1.5.22 财务中心新增集合（全部位于加密 payload 顶层）
      'subscriptions': <dynamic>[
        for (var i = 0; i < subs; i++)
          <String, dynamic>{
            'id': 'sub$i',
            'name': '视频会员$i',
            'amountCents': 2500,
            'cycle': 'month',
            'status': 'active',
          },
      ],
      'savingPlans': <dynamic>[
        <String, dynamic>{
          'id': 'g1',
          'name': '旅行基金',
          'target': 10000,
          'saved': 2000,
          'status': 'active',
        },
      ],
      'debtAccounts': <dynamic>[
        <String, dynamic>{'id': 'd1', 'name': '车贷', 'remainingCents': 50000},
      ],
      'transactionAttachments': <dynamic>[
        <String, dynamic>{'id': 'att1', 'title': '发票', 'kind': 'invoice'},
      ],
      'exchangeRates': <dynamic>[
        <String, dynamic>{'code': 'USD', 'rate': 7.0, 'at': '2026-12-01'},
      ],
      'householdMembers': <dynamic>[
        <String, dynamic>{'id': 'hm1', 'name': '我', 'role': 'owner'},
      ],
    };

/// 检查用连接：singleInstance:false，避免与 SqliteStateStore 的连接共享实例，
/// close() 时误关掉被测 store 的数据库连接。
Future<Database> _inspect(String path) => databaseFactory.openDatabase(path,
    options: OpenDatabaseOptions(singleInstance: false));

/// 构造真实的 v4 库（与 v1.5.22 线上一致：无 finance_index / finance_meta 表）。
Future<void> _seedV4Db(
  String dbPath,
  String keyPath, {
  required int subs,
  bool preCreateFinanceTables = false,
}) async {
  Directory(File(keyPath).parent.path).createSync(recursive: true);
  final key = DataCipher.generateKey();
  File(keyPath).writeAsStringSync(key);
  final plain = jsonEncode(_financeStateRaw(subs: subs));
  final sealed = DataCipher.fromKeyString(key).seal(plain);
  final hash = sha256.convert(utf8.encode(plain)).toString();

  final db = await databaseFactory.openDatabase(dbPath,
      options: OpenDatabaseOptions(
        version: 4,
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
        },
      ));
  if (preCreateFinanceTables) {
    // 模拟「新表与迁移历史已存在，但 user_version 仍为 4」的异常中断场景
    await db.execute('''CREATE TABLE finance_index (
      collection TEXT PRIMARY KEY, item_count INTEGER NOT NULL DEFAULT 0,
      updated_at TEXT NOT NULL)''');
    await db.execute('''CREATE TABLE finance_meta (
      key TEXT PRIMARY KEY, value TEXT NOT NULL, updated_at TEXT NOT NULL)''');
    final now = DateTime.now().toUtc().toIso8601String();
    await db.insert('migration_history', {
      'migration_name': 'schema_v4_to_v5_finance_index',
      'source_version': '4',
      'target_version': '5',
      'payload_hash': null,
      'status': 'completed',
      'created_at': now,
      'completed_at': now,
    });
  }
  await db.insert('app_state', {
    'id': 1,
    'schema_version': 4,
    'revision': 2,
    'payload': sealed,
    'payload_hash': hash,
    'updated_at': '2026-12-01T00:00:00.000Z',
  });
  await db.insert('backup_snapshots', {
    'id': '2026-12-01',
    'payload': sealed,
    'record_count': 1,
    'payload_hash': hash,
    'created_at': '2026-12-01T00:00:00.000Z',
  });
  await db.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory dir;
  setUp(() async =>
      dir = await Directory.systemTemp.createTemp('youshu-schema-v5-'));
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('financeIndexFromData 只统计新增集合条数，不含任何业务明细', () {
    final idx = financeIndexFromData(_financeStateRaw(subs: 3));
    expect(idx['subscriptions'], 3);
    expect(idx['financial_goals'], 1);
    expect(idx['debt_accounts'], 1);
    expect(idx['transaction_attachments'], 1);
    expect(idx['exchange_rates'], 1);
    expect(idx['household_members'], 1);
    expect(idx['financial_reports'], 0);
    expect(idx.length, kFinanceIndexSources.length);
  });

  test('新库（v5）：主数据落盘同时原子写入 finance_index / finance_meta', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    final store = SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    await store.saveAsync(IcostState.fromJson(_financeStateRaw(subs: 2)));
    await store.waitForWrites();

    final db = await _inspect(dbPath);
    final uv = await db.rawQuery('PRAGMA user_version');
    expect(uv.first.values.first, kStateStoreSchemaVersion);
    expect(kStateStoreSchemaVersion, 5);

    final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('finance_index','finance_meta')");
    expect(tables.length, 2);

    final idx = await db.query('finance_index');
    final map = {for (final r in idx) '${r['collection']}': r['item_count']};
    expect(map['subscriptions'], 2);
    expect(map['financial_goals'], 1);
    expect(map['debt_accounts'], 1);
    // 索引表不含金额、备注等敏感明细字段
    final cols = idx.first.keys.toSet();
    expect(cols, {'collection', 'item_count', 'updated_at'});

    final meta = await db.query('finance_meta');
    final metaMap = {for (final r in meta) '${r['key']}': '${r['value']}'};
    expect(metaMap['finance_schema_version'], kFinanceIndexSchemaVersion);
    expect(metaMap['finance_index_updated_at'], isNotNull);

    // 主 payload 仍是加密密文行（不因新增索引表而明文化）
    final stateRow = (await db.query('app_state')).first;
    expect('${stateRow['payload']}'.startsWith('YSC1:'), isTrue);
    expect('${stateRow['payload']}'.contains('旧数据必须保留'), isFalse);
    await db.close();
    await store.waitForWrites();
  });

  test('v4 → v5 安全迁移：旧表 / 旧 payload / 快照原样保留，补建索引表并记录迁移历史', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    await _seedV4Db(dbPath, keyPath, subs: 1);

    final pre = await _inspect(dbPath);
    final beforePayload = (await pre.query('app_state')).first['payload'];
    final beforeRevision = (await pre.query('app_state')).first['revision'];
    expect((await pre.rawQuery('PRAGMA user_version')).first.values.first, 4);
    final preTables = await pre.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('finance_index','finance_meta')");
    expect(preTables, isEmpty);
    await pre.close();

    // 用当前版本打开真实 v4 库：触发 onUpgrade v4 → v5
    final store = SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final loaded = await store.loadAsync();
    expect(loaded.status, LoadStatus.ok);
    expect(loaded.state!.records.length, 1);
    expect(loaded.state!.records.first.note, '旧数据必须保留');
    expect((loaded.state!.raw['subscriptions'] as List).length, 1);
    expect((loaded.state!.raw['savingPlans'] as List).length, 1);
    expect((loaded.state!.raw['debtAccounts'] as List).length, 1);

    final check = await _inspect(dbPath);
    expect((await check.rawQuery('PRAGMA user_version')).first.values.first, 5);
    final tables = await check.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('finance_index','finance_meta')");
    expect(tables.length, 2);
    // 旧数据未被改写：payload / revision / 快照与升级前完全一致（load 不触发写入）
    final afterRow = (await check.query('app_state')).first;
    expect(afterRow['payload'], beforePayload);
    expect(afterRow['revision'], beforeRevision);
    final snaps = await check.query('backup_snapshots');
    expect(snaps.length, 1);
    expect(snaps.first['payload'], beforePayload);
    // 迁移历史记录了本次升级
    final hist = await check.query('migration_history',
        where: 'migration_name = ?', whereArgs: ['schema_v4_to_v5_finance_index']);
    expect(hist.length, 1);
    expect(hist.first['source_version'], '4');
    expect(hist.first['target_version'], '5');
    expect(hist.first['status'], 'completed');
    // 迁移后 finance_meta 带 schema 版本标记
    final meta = await check.query('finance_meta',
        where: 'key = ?', whereArgs: ['finance_schema_version']);
    expect(meta.length, 1);
    expect(meta.first['value'], kFinanceIndexSchemaVersion);
    await check.close();

    // 迁移后再次保存：主数据与派生索引在同一事务内更新
    final st = loaded.state!;
    (st.raw['subscriptions'] as List).add(<String, dynamic>{
      'id': 'sub-new',
      'name': '云存储',
      'amountCents': 9900,
      'cycle': 'year',
      'status': 'active',
    });
    await store.saveAsync(st);
    await store.waitForWrites();
    final db2 = await _inspect(dbPath);
    final idx = await db2.query('finance_index',
        where: 'collection = ?', whereArgs: ['subscriptions']);
    expect(idx.first['item_count'], 2);
    final row2 = (await db2.query('app_state')).first;
    expect(row2['revision'], (beforeRevision as int) + 1);
    expect(row2['schema_version'], 5);
    await db2.close();
  });

  test('迁移幂等：user_version 仍为 4 但新表 / 历史已存在时不重复记录、不丢数据', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    await _seedV4Db(dbPath, keyPath, subs: 1, preCreateFinanceTables: true);

    final store = SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final res = await store.loadAsync();
    expect(res.status, LoadStatus.ok);
    expect(res.state!.records.first.note, '旧数据必须保留');
    expect(res.state!.records.length, 1);

    final raw = await _inspect(dbPath);
    final hist = await raw.query('migration_history',
        where: 'migration_name = ?', whereArgs: ['schema_v4_to_v5_finance_index']);
    expect(hist.length, 1, reason: '幂等：迁移历史不重复插入');
    expect((await raw.rawQuery('PRAGMA user_version')).first.values.first, 5);
    await raw.close();
    await store.waitForWrites();
  });

  test('encodeStatePayload（后台编码入口）同步产出 financeIndex', () {
    final enc = encodeStatePayload(_financeStateRaw(subs: 4));
    expect(enc.financeIndex['subscriptions'], 4);
    expect(enc.financeIndex['financial_goals'], 1);
    expect(enc.plain.contains('视频会员0'), isTrue);
    expect(enc.fingerprint.length, 64);
  });
}