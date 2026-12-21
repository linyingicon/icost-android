import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:youshu_app/core/database/sqlite_encryption_migration.dart';
import 'package:youshu_app/core/security/encryption_service.dart';

Future<void> _createLegacyPlainDb(String path) async {
  final db = await databaseFactory.openDatabase(path,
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
          await db.execute(
              'CREATE TABLE records_projection (id TEXT PRIMARY KEY, raw_json TEXT NOT NULL, type TEXT, date_key TEXT, account_id TEXT, category_id TEXT, ledger_id TEXT, amount_text TEXT)');
          await db.execute(
              'CREATE INDEX idx_records_date ON records_projection(date_key)');
        },
      ));
  await db.insert('app_state', {
    'id': 1,
    'schema_version': 3,
    'revision': 5,
    'payload': 'YSC1:legacy-payload',
    'payload_hash': 'legacy-hash',
    'updated_at': '2026-06-01T00:00:00.000Z',
  });
  await db.insert('backup_snapshots', {
    'id': '2026-06-01',
    'payload': 'YSC1:legacy-snapshot',
    'record_count': 42,
    'payload_hash': 'snap-hash',
    'created_at': '2026-06-01T00:00:00.000Z',
  });
  await db.insert('records_projection', {
    'id': 'r1',
    'raw_json': '',
    'type': 'expense',
    'date_key': '2026-06',
    'account_id': 'a1',
    'category_id': 'food',
    'ledger_id': 'default',
    'amount_text': '12.50',
  });
  await db.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory dir;
  setUp(() async =>
      dir = await Directory.systemTemp.createTemp('youshu-sqlcipher-'));
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('子密钥派生：64 位十六进制、用途隔离、结果稳定', () {
    final key = DataCipher.generateKey();
    final a = DataCipher.deriveSubkey(key, 'youshu-sqlcipher-v1');
    final b = DataCipher.deriveSubkey(key, 'youshu-sqlcipher-v1');
    final c = DataCipher.deriveSubkey(key, 'backup-v1');
    expect(a.length, 64);
    expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(a), isTrue);
    expect(a, b);
    expect(a, isNot(c));
    expect(a, isNot(key));
  });

  test('明文 SQLite 迁移：表结构/索引/数据/user_version 完整拷贝，原库保留备份', () async {
    final source = '${dir.path}/youshu.db';
    await _createLegacyPlainDb(source);
    final originalBytes = await File(source).readAsBytes();

    final migrated = await migratePlainSqliteToEncrypted(
      sourcePath: source,
      // 用独立文件 + 普通 SQLite 模拟加密目标库的拷贝过程（真实 SQLCipher 由 Android 插件提供）
      openEncrypted: (p) => databaseFactory.openDatabase(p,
          options: OpenDatabaseOptions(singleInstance: false)),
    );
    expect(migrated, isTrue);

    final db = await databaseFactory.openDatabase(source,
        options: OpenDatabaseOptions(singleInstance: false));
    final state = await db.query('app_state');
    expect(state.length, 1);
    expect(state.first['payload'], 'YSC1:legacy-payload');
    expect(state.first['payload_hash'], 'legacy-hash');
    final snaps = await db.query('backup_snapshots');
    expect(snaps.length, 1);
    expect(snaps.first['record_count'], 42);
    final proj = await db.query('records_projection');
    expect(proj.length, 1);
    expect(proj.first['amount_text'], '12.50');
    final idx = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='index' AND name='idx_records_date'");
    expect(idx.length, 1);
    final uv = await db.rawQuery('PRAGMA user_version');
    expect(uv.first.values.first, 3);
    await db.close();

    // 原始明文库被保留为独立备份文件，字节未变
    final legacy = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.contains('.plain-legacy-'))
        .toList();
    expect(legacy.length, 1);
    expect(await legacy.first.readAsBytes(), originalBytes);
  });

  test('迁移失败：临时文件清理、原库字节不变、无 legacy 备份', () async {
    final source = '${dir.path}/youshu.db';
    await _createLegacyPlainDb(source);
    final before = await File(source).readAsBytes();
    await expectLater(
      migratePlainSqliteToEncrypted(
        sourcePath: source,
        openEncrypted: (p) async => throw StateError('模拟 SQLCipher 打开失败'),
      ),
      throwsA(isA<StateError>()),
    );
    expect(await File(source).readAsBytes(), before);
    final names = dir.listSync().map((e) => e.path).toList();
    expect(names.where((p) => p.contains('.plain-legacy-')), isEmpty);
    expect(names.where((p) => p.contains('.sqlcipher-')), isEmpty);
  });

  test('已是密文/非明文头或文件不存在时跳过迁移', () async {
    final missing = '${dir.path}/none.db';
    expect(
        await migratePlainSqliteToEncrypted(
          sourcePath: missing,
          openEncrypted: (p) async => throw StateError('不应打开'),
        ),
        isFalse);
    final sealed = File('${dir.path}/sealed.db');
    // 模拟 SQLCipher 文件（随机盐头，不是明文 SQLite 头）
    await sealed.writeAsBytes(List<int>.generate(64, (i) => i + 7));
    final before = await sealed.readAsBytes();
    expect(
        await migratePlainSqliteToEncrypted(
          sourcePath: sealed.path,
          openEncrypted: (p) async => throw StateError('不应打开'),
        ),
        isFalse);
    expect(await sealed.readAsBytes(), before);
  });
}
