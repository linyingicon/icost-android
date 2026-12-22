import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_sqlcipher/sqflite.dart' as sqlcipher;

import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/core/database/database_transaction.dart';
import 'package:youshu_app/core/database/database_version.dart';
import 'package:youshu_app/core/database/sqlite_encryption_migration.dart';
import 'package:youshu_app/core/isolate/isolate_manager.dart';
import 'package:youshu_app/core/security/encryption_service.dart';
import 'package:youshu_app/core/security/key_manager.dart';

/// 后台编码结果：[plain] 为完整 JSON（含同步时间戳），[fingerprint] 为
/// 排除 syncMeta.updatedAt 后的业务指纹，用于判断业务数据是否真的变化。
typedef EncodedState = ({
  String plain,
  String fingerprint,
  Map<String, int> financeIndex
});


int _countRecords(String text) {
  try {
    final v = jsonDecode(text);
    return v is Map && v['records'] is List ? (v['records'] as List).length : 0;
  } catch (_) {
    return 0;
  }
}

/// 后台隔离里解密并统计全部备份元数据。
///
/// 主线程只传入密文字符串（可跨 isolate 拷贝），AES 解密与 JSON 统计都在这里
/// 完成。老数据动辄几 MB、`.daily` 又可能累积多份快照，若在主线程同步解密 +
/// jsonDecode，事件循环会被彻底堵死——连 UI 看门狗的 Timer 和「跳过加载」
/// 按钮都排不上队，表现就是「有数 + 转圈」永久进不去。
Map<String, dynamic> scanBackupMetaInBackground(Map<String, dynamic> args) {
  final cipher = DataCipher.fromKeyString(args['key'] as String);
  final snapshots = <Map<String, dynamic>>[];

  void add(String id, String? sealed, int count) {
    String? text;
    if (sealed != null && sealed.isNotEmpty) {
      try {
        text = cipher.open(sealed);
      } catch (_) {}
    }
    snapshots.add(<String, dynamic>{
      'id': id,
      'count': count,
      'text': text ?? '',
    });
  }

  for (final raw in (args['rows'] as List?) ?? const <dynamic>[]) {
    final r = raw as Map;
    add('${r['id']}', r['payload'] as String?,
        r['record_count'] is int ? r['record_count'] as int : 0);
  }

  String? backupText;
  var backupCount = 0;
  var backupSize = 0;
  // SQLite 行按 created_at 倒序，首行即最新备份。
  if (snapshots.isNotEmpty) {
    final first = snapshots.first['text'] as String? ?? '';
    if (first.isNotEmpty) {
      backupText = first;
      backupCount = snapshots.first['count'] as int? ?? 0;
      backupSize = first.length;
    }
  }
  // 老版本没有 SQLite 快照时回退 .bak（密文由主线程异步读入）。
  final legacyBackup = args['legacyBackup'] as String?;
  if (backupText == null && legacyBackup != null && legacyBackup.isNotEmpty) {
    String? plain;
    try {
      plain = cipher.open(legacyBackup);
    } catch (_) {}
    if (plain != null && plain.trim().isNotEmpty) {
      backupText = plain;
      backupCount = _countRecords(plain);
      backupSize = plain.length;
    }
  }

  // 老版本遗留的 .daily 快照：与 SQLite 快照按 id 去重后合并。
  final have = <String>{for (final s in snapshots) '${s['id']}'};
  for (final raw in (args['legacyItems'] as List?) ?? const <dynamic>[]) {
    final item = raw as Map;
    final id = '${item['id']}';
    final sealed = item['sealed'] as String?;
    if (sealed == null || sealed.isEmpty || have.contains(id)) continue;
    String? plain;
    try {
      plain = cipher.open(sealed);
    } catch (_) {}
    if (plain == null || plain.isEmpty) continue;
    snapshots.add(<String, dynamic>{
      'id': id,
      'count': _countRecords(plain),
      'text': plain,
    });
    have.add(id);
  }

  return <String, dynamic>{
    'snapshots': snapshots,
    'backupText': backupText,
    'backupCount': backupCount,
    'backupSize': backupSize,
  };
}

/// 后台 isolate 里把状态 Map 编码为 JSON，并计算业务指纹。
/// [data] 来自 [IcostState.toJson]，是纯 JSON 兼容的 Map/List/标量，
/// 可安全跨 isolate 发送；大数据编码放到后台，避免阻塞主线程。
EncodedState encodeStatePayload(Map<String, dynamic> data) {
  final plain = jsonEncode(data);
  // 业务指纹：抹掉每次保存都会前进的同步时间戳，只反映真正的业务数据。
  final biz = <String, dynamic>{...data};
  final sync = biz['syncMeta'];
  if (sync is Map) {
    final m = <String, dynamic>{...sync.map((k, v) => MapEntry('$k', v))};
    m.remove('updatedAt');
    biz['syncMeta'] = m;
  }
  final fingerprint = sha256.convert(utf8.encode(jsonEncode(biz))).toString();
  return (
    plain: plain,
    fingerprint: fingerprint,
    financeIndex: financeIndexFromData(data),
  );
}

/// 在后台 isolate 解析 SQLite 主 payload：覆盖安装后旧数据往往更大，
/// jsonDecode + IcostState.fromJson 在主 isolate 同步跑会卡住整个 UI 事件循环，
/// 连启动看门狗的 Timer 都没机会触发，表现就是「有数 + 转圈」永久进不去。
/// Isolate 不可用时向上层抛出异常；禁止退回主线程解析大账本，
/// 否则会阻塞首屏动画和启动看门狗，形成无限转圈。
Future<IcostState?> parseStatePayloadInBackground(String plain) async {
  return compute(parseIcostStateText, plain)
      .timeout(const Duration(seconds: 30));
}

/// SQLite state container. The complete, forward-compatible JSON payload is
/// encrypted before it enters SQLite; business models and JSON sync format stay
/// unchanged. This is encrypted-payload SQLite, not SQLCipher page encryption.
class SqliteStateStore implements StatePersistence {
  SqliteStateStore(this.path,
      {required this.legacyPath, required this.keyPath});

  @override
  final String path;
  final String legacyPath;
  final String keyPath;
  Database? _db;
  // 缓存正在打开的 Future：并发启动/保存请求共享同一次 openDatabase，
  // 避免多个调用在 _db 赋值前重复打开数据库引发回调竞态。
  Future<Database>? _dbOpening;
  ({String key, bool created})? _keyInfo;
  Future<({String key, bool created})>? _keyFuture;

  Future<({String key, bool created})> _ensureKey() async {
    final cached = _keyInfo;
    if (cached != null) return cached;
    try {
      final info = await (_keyFuture ??= loadOrCreateDataKeyAsync(keyPath));
      _keyInfo = info;
      return info;
    } catch (_) {
      // 失败不缓存：Keystore / 文件系统瞬时失败后允许「重试加载」再次执行，
      // 否则同一会话内所有重试都会复用同一个失败的 Future 立刻抛错。
      _keyFuture = null;
      rethrow;
    }
  }

  Future<void> _writeQueue = Future<void>.value();
  bool _hasPayload = false;

  /// 上次落盘的业务指纹（排除同步时间戳）。用于跳过无实质变化的快照/投影重建。
  String? _businessFingerprint;
  String? _backupPayload;
  List<({String id, int count})> _snapshots = [];
  final Map<String, String> _snapshotTexts = {};
  ({int count, int size})? _backupInfo;
  JsonStoreFile? _legacyStore;

  /// 当前主数据的记录条数：写入自动快照 / 每日快照时直接复用，
  /// 避免为了统计旧快照条数在主线程重新解密 + 解析整份旧 payload。
  int _lastRecordCount = 0;

  /// 旧版 .bak / .daily 元数据只做一次后台懒扫描。
  bool _legacyMetaStarted = false;

  Future<Database> get _database {
    final current = _db;
    if (current != null) return Future<Database>.value(current);
    return _dbOpening ??= _openDatabase();
  }

  Future<Database> _openDatabase() async {
    try {
      final parent = Directory(File(path).parent.path);
      if (!await parent.exists()) await parent.create(recursive: true);
      final keyInfo = await _ensureKey();
      // SQLCipher 页加密密钥：由主数据密钥经 HMAC-SHA256 派生，用途隔离。
      final dbPassword =
          DataCipher.deriveSubkey(keyInfo.key, 'youshu-sqlcipher-v1');
      var useCipher = Platform.isAndroid;
      if (useCipher) {
        try {
          // 历史明文 SQLite 首次升级为 SQLCipher 加密库（原明文库保留备份）。
          await migratePlainSqliteToEncrypted(
            sourcePath: path,
            openEncrypted: (p) => sqlcipher.openDatabase(
              p,
              password: dbPassword,
              singleInstance: false,
            ),
          );
        } catch (_) {
          // 迁移失败绝不删除旧库：本次降级以明文 SQLite 打开保证数据可用，
          // 下次启动继续尝试迁移。
          useCipher = false;
        }
      }
      Future<void> onConfigureDb(Database db) async {
        // 单连接串行写入之外再设置 busy timeout，降低与系统/其它连接短暂
        // 锁竞争时的 SQLITE_BUSY 概率；失败不阻断打开（老设备兼容）。
        try {
          await db.execute('PRAGMA busy_timeout = 5000');
        } catch (_) {}
        try {
          await db.execute('PRAGMA journal_mode = WAL');
        } catch (_) {}
      }

      Future<void> onUpgradeDb(
          Database db, int oldVersion, int newVersion) async {
        if (oldVersion < 4) await _dropProjections(db);
        if (oldVersion < 3) {
          try {
            await db.execute(
                "ALTER TABLE backup_snapshots ADD COLUMN payload_hash TEXT NOT NULL DEFAULT ''");
          } catch (_) {
            // 列已存在（部分增量升级场景）时忽略，保证可重复升级。
          }
        }
        // v5（v1.5.22）：只新增派生索引表，不改旧表结构、不触碰旧数据。
        if (oldVersion < 5) await _migrateV4ToV5(db);
      }

      Future<Database> openWith(bool cipher) {
        if (cipher) {
          return sqlcipher.openDatabase(
            path,
            password: dbPassword,
            version: kStateStoreSchemaVersion,
            onConfigure: onConfigureDb,
            onCreate: (db, version) async => _createSchema(db),
            onUpgrade: onUpgradeDb,
            singleInstance: true,
          );
        }
        return openDatabase(
          path,
          version: kStateStoreSchemaVersion,
          onConfigure: onConfigureDb,
          onCreate: (db, version) async => _createSchema(db),
          onUpgrade: onUpgradeDb,
          singleInstance: true,
        );
      }

      Database db;
      try {
        // Android 上 openDatabase 偶发无回调（数据库文件被占用 / 插件线程卡住），
        // 没有超时会让整个 loadAsync 永久挂起。限时 20 秒，超时按打开失败处理。
        db = await openWith(useCipher).timeout(const Duration(seconds: 20));
      } catch (_) {
        if (!useCipher) rethrow;
        // 极少数环境 SQLCipher 打开失败：若文件仍是明文 SQLite 则降级打开，
        // 绝不删除/改写用户数据库。
        final header = await File(path)
            .openRead(0, 16)
            .fold<List<int>>(<int>[], (a, b) => a..addAll(b));
        final plainHeader = String.fromCharCodes(header) == 'SQLite format 3';
        if (!plainHeader) rethrow;
        db = await openDatabase(
          path,
          version: kStateStoreSchemaVersion,
          onConfigure: onConfigureDb,
          onCreate: (db, version) async => _createSchema(db),
          onUpgrade: onUpgradeDb,
          singleInstance: true,
        ).timeout(const Duration(seconds: 15));
      }
      _db = db;
      return db;
    } catch (_) {
      // 打开失败允许恢复流程重试，不缓存失败的 Future。
      _dbOpening = null;
      rethrow;
    }
  }

  Future<void> _createSchema(DatabaseExecutor db) async {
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
    await _createFinanceTables(db);
  }

  /// v5 新增表：`finance_index`（派生条数索引）与 `finance_meta`（元信息）。
  /// 均为幂等建表（IF NOT EXISTS），不引用、不修改任何旧表。
  Future<void> _createFinanceTables(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS finance_index (
      collection TEXT PRIMARY KEY, item_count INTEGER NOT NULL DEFAULT 0,
      updated_at TEXT NOT NULL)''');
    await db.execute('''CREATE TABLE IF NOT EXISTS finance_meta (
      key TEXT PRIMARY KEY, value TEXT NOT NULL, updated_at TEXT NOT NULL)''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_finance_index_updated ON finance_index(updated_at)');
  }

  /// v4 → v5 安全迁移：补建财务中心派生索引表，写一条迁移历史；旧表与旧数据
  /// 一律不删除、不改写。重复执行安全（建表幂等 + 迁移历史按名称查重）。
  Future<void> _migrateV4ToV5(DatabaseExecutor db) async {
    await _createFinanceTables(db);
    final now = DateTime.now().toUtc().toIso8601String();
    await db.insert(
        'finance_meta',
        {
          'key': 'finance_schema_version',
          'value': kFinanceIndexSchemaVersion,
          'updated_at': now,
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
    try {
      final exist = await db.query('migration_history',
          columns: ['id'],
          where: 'migration_name = ?',
          whereArgs: ['schema_v4_to_v5_finance_index'],
          limit: 1);
      if (exist.isEmpty) {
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
    } catch (_) {
      // 迁移历史表异常不得阻断升级；新表已建好即可继续启动。
    }
  }

  /// v4：移除从未写入的空投影表（旧 v2 预留的 records_projection 等 7 张表）。
  /// 这些表占空间且含 raw_json 字段，若未来误写入会形成明文副副本；
  /// 当前架构为「整包密文 + 内存索引」，不启用投影表，统一清理。
  Future<void> _dropProjections(DatabaseExecutor db) async {
    for (final table in const [
      'records_projection',
      'accounts_projection',
      'categories_projection',
      'tags_projection',
      'ledgers_projection',
      'budgets_projection',
      'category_budgets_projection'
    ]) {
      await db.execute('DROP TABLE IF EXISTS $table');
    }
  }

  String _hash(String text) => sha256.convert(utf8.encode(text)).toString();

  @override
  Future<LoadResult> loadAsync() async {
    try {
      await _ensureKey();
      _legacyStore ??= JsonStoreFile(legacyPath, keyPath: keyPath);
      final db = await _database;
      final rows = await db.query('app_state', where: 'id = 1', limit: 1);
      if (rows.isNotEmpty) {
        final row = rows.first;
        // 解密 + 哈希校验 + 解析整包都放后台 isolate：旧数据几十 MB 时，
        // 主线程只等异步结果，启动动画、看门狗和按钮始终可响应。
        final decoded = await _decodeInBackground(
          row['payload'] as String?,
          row['payload_hash'] as String?,
        );
        if (decoded == null || decoded['ok'] != true) {
          final reason = '${decoded?['reason'] ?? ''}';
          final msg = reason == 'parse'
              ? 'SQLite 数据结构无效，尝试从旧 JSON 恢复'
              : 'SQLite 数据校验失败，尝试从旧 JSON 恢复';
          return await _recoverLegacy(msg);
        }
        final st = decoded['state'] as IcostState;
        _hasPayload = true;
        _lastRecordCount = st.records.length;
        await _refreshCaches(db);
        return LoadResult(LoadStatus.ok, state: st);
      }
      // First-run migration: legacy JSON reader remains intact and untouched.
      final old =
          await _legacyStore!.loadAsync().timeout(const Duration(seconds: 25));
      if (old.status == LoadStatus.ok && old.state != null) {
        // 迁移编码 + AES 加密 + SHA-256 全部在后台 isolate 完成；
        // 旧版在主线程同步 seal 几十 MB 数据，直接把启动事件循环堵死。
        final count = old.state!.records.length;
        final prep = await _encodeInBackground(old.state!.toJson());
        await _writePayload(prep.plain,
            sealed: prep.sealed,
            hash: prep.hash,
            recordCount: count,
            migration: true,
            sourceVersion: '${old.state!.raw['version'] ?? 'legacy'}',
            fingerprint: prep.fingerprint,
            refreshCaches: false,
            financeIndex: prep.financeIndex);
        final check = (await db.query('app_state', where: 'id = 1')).first;
        if ('${check['payload_hash'] ?? ''}' != prep.hash) {
          return LoadResult(LoadStatus.corrupt, error: 'JSON 迁移回读校验失败，旧文件已保留');
        }
        _hasPayload = true;
        _lastRecordCount = count;
        await _refreshCaches(db);
        final note = old.error == null ? null : '${old.error}；已从备份迁移到 SQLite';
        return LoadResult(LoadStatus.ok, state: old.state!, error: note);
      }
      if (old.status == LoadStatus.corrupt) return old;
      return LoadResult(LoadStatus.empty);
    } catch (e) {
      return _recoverLegacy('SQLite 打开失败：$e');
    }
  }

  /// 后台解密并解析主 payload。失败/超时返回 null（由调用方按损坏/回退处理）。
  Future<Map<String, dynamic>?> _decodeInBackground(
      String? sealed, String? expectedHash) async {
    if (sealed == null || sealed.isEmpty) return null;
    try {
      final keyInfo = await _ensureKey();
      return await compute(
          decodeAndParseSealedStateInBackground, <String, dynamic>{
        'key': keyInfo.key,
        'sealed': sealed,
        'hash': expectedHash ?? '',
      }).timeout(const Duration(seconds: 30));
    } catch (_) {
      return null;
    }
  }

  Future<LoadResult> _recoverLegacy(String message) async {
    try {
      _legacyStore ??= JsonStoreFile(legacyPath, keyPath: keyPath);
      final old =
          await _legacyStore!.loadAsync().timeout(const Duration(seconds: 25));
      // 主 payload 不可用时，SQLite 里的自动/每日快照往往仍完好：
      // 只查元数据（不解密大 payload），让用户仍能从备份页恢复。
      // 若数据库还没打开过，才退回清空缓存（避免同步读文件阻塞启动）。
      final db = _db;
      if (db != null) {
        try {
          await _refreshCaches(db);
        } catch (_) {}
      } else {
        _backupPayload = null;
        _backupInfo = null;
        _snapshots = const [];
      }
      if (old.status == LoadStatus.ok && old.state != null) {
        return LoadResult(LoadStatus.ok,
            state: old.state, error: '$message；已回退读取旧 JSON（只保留原文件）');
      }
    } catch (_) {}
    return LoadResult(LoadStatus.corrupt, error: '$message；旧 JSON 也不可用');
  }

  /// 写入主 payload。加密、哈希、指纹都已在后台 isolate 算好传入，
  /// 这里只做轻量的 SQLite 事务（绝不重新加密 / 解密 / 解析整包数据）。
  Future<void> _writePayload(
    String plain, {
    required String sealed,
    required String hash,
    String fingerprint = '',
    int? recordCount,
    bool migration = false,
    String? sourceVersion,
    bool refreshCaches = true,
    Map<String, int>? financeIndex,
  }) async {
    final db = await _database;
    final fp = fingerprint.isEmpty ? _hash(plain) : fingerprint;
    // 业务数据没变（仅同步时间戳前进）：只更新主记录，跳过自动快照。
    final bizChanged =
        _businessFingerprint == null || _businessFingerprint != fp;
    await runWithSqliteBusyRetry(() async {
      await db.transaction((txn) async {
        final old = await txn.query('app_state',
            columns: ['id', 'revision', 'payload', 'payload_hash'],
            where: 'id = 1',
            limit: 1);
        if (bizChanged && old.isNotEmpty) {
          final now = DateTime.now().toUtc().toIso8601String();
          await txn.insert(
              'backup_snapshots',
              {
                'id': 'auto-$now',
                'payload': old.first['payload'],
                // 旧快照的条数就是本次写入前的当前数据条数，无需解密旧密文重数。
                'record_count': _lastRecordCount,
                'payload_hash': '${old.first['payload_hash'] ?? ''}',
                'created_at': now,
              },
              conflictAlgorithm: ConflictAlgorithm.replace);
          await txn.delete('backup_snapshots',
              where:
                  "id LIKE 'auto-%' AND id NOT IN (SELECT id FROM backup_snapshots WHERE id LIKE 'auto-%' ORDER BY created_at DESC LIMIT 7)");
        }
        final revision =
            old.isEmpty ? 1 : ((old.first['revision'] as int? ?? 0) + 1);
        await txn.insert(
            'app_state',
            {
              'id': 1,
              'schema_version': kStateStoreSchemaVersion,
              'revision': revision,
              'payload': sealed,
              'payload_hash': hash,
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            },
            conflictAlgorithm: ConflictAlgorithm.replace);
        if (migration) {
          final now = DateTime.now().toUtc().toIso8601String();
          await txn.insert('migration_history', {
            'migration_name': kLegacySqliteMigrationName,
            'source_version': sourceVersion,
            'target_version': '$kStateStoreSchemaVersion',
            'payload_hash': hash,
            'status': 'completed',
            'created_at': now,
            'completed_at': now,
          });
        }
        // v5：财务中心派生索引随主 payload 在同一事务内原子更新
        // （主数据与索引要么一起成功、要么一起回滚，不会出现不一致）。
        if (financeIndex != null) {
          final now = DateTime.now().toUtc().toIso8601String();
          for (final e in financeIndex.entries) {
            await txn.insert(
                'finance_index',
                {
                  'collection': e.key,
                  'item_count': e.value,
                  'updated_at': now,
                },
                conflictAlgorithm: ConflictAlgorithm.replace);
          }
          await txn.insert(
              'finance_meta',
              {
                'key': 'finance_schema_version',
                'value': kFinanceIndexSchemaVersion,
                'updated_at': now,
              },
              conflictAlgorithm: ConflictAlgorithm.replace);
          await txn.insert(
              'finance_meta',
              {
                'key': 'finance_index_updated_at',
                'value': now,
                'updated_at': now,
              },
              conflictAlgorithm: ConflictAlgorithm.replace);
        }
      });
    });
    _hasPayload = true;
    if (recordCount != null) _lastRecordCount = recordCount;
    _businessFingerprint = fp;
    if (refreshCaches) await _refreshCaches(db);
  }

  /// 刷新备份元数据缓存（纯 SQLite 元数据查询，**不解密、不解析任何 payload**）。
  ///
  /// 这是启动卡死的核心修复：旧实现在这里把 SQLite 快照、`.bak`、`.daily`
  /// 全部解密成明文 + jsonDecode + 常驻内存，数据大/快照多时既拖慢启动又
  /// 可能 OOM。现在启动只查 id 与 record_count（表里已有），尺寸用 SQL
  /// 的 length() 计算；旧版遗留文件交给后台 isolate 懒扫描。
  Future<void> _refreshCaches(Database db) async {
    List<Map<String, Object?>> rows;
    try {
      rows = await db.query(
        'backup_snapshots',
        columns: ['id', 'record_count', 'length(payload) AS payload_size'],
        orderBy: 'created_at DESC',
      );
    } catch (_) {
      rows = const [];
    }
    final list = <({String id, int count})>[];
    for (final r in rows) {
      list.add((
        id: '${r['id']}',
        count: r['record_count'] is int ? r['record_count'] as int : 0,
      ));
    }
    list.sort((a, b) => b.id.compareTo(a.id));
    _snapshots = list;
    _snapshotTexts.clear();
    _backupPayload = null;
    if (rows.isNotEmpty) {
      final first = rows.first;
      _backupInfo = (
        count: first['record_count'] is int ? first['record_count'] as int : 0,
        size: first['payload_size'] is int ? first['payload_size'] as int : 0,
      );
    }
    // 老版本遗留 .bak / .daily：后台懒扫描元数据，不阻塞启动。
    unawaited(_warmLegacyMeta());
  }

  /// 后台扫描旧版 `.bak` / `.daily` 的元数据（id + 条数），合并进快照列表。
  /// 只在后台 isolate 里读文件、解密、计数，主线程不接触任何大字符串。
  Future<void> _warmLegacyMeta() async {
    if (_legacyMetaStarted) return;
    _legacyMetaStarted = true;
    try {
      final paths = <Map<String, dynamic>>[];
      try {
        final dir = Directory('$legacyPath.daily');
        if (await dir.exists()) {
          await for (final f in dir.list()) {
            if (f is! File || !f.path.endsWith('.json')) continue;
            final id =
                f.uri.pathSegments.last.replaceFirst(RegExp(r'\.json$'), '');
            paths.add(<String, dynamic>{'id': id, 'path': f.path});
          }
        }
      } catch (_) {}
      final bakPath = File('$legacyPath.bak');
      final hasBak = await bakPath.exists();
      if (!hasBak && paths.isEmpty) return;
      final keyInfo = await _ensureKey();
      final scanned =
          await compute(scanLegacyBackupMetaInBackground, <String, dynamic>{
        'key': keyInfo.key,
        'legacyPaths': paths,
        'backupPath': hasBak ? bakPath.path : null,
      });
      final existing = <String>{for (final s in _snapshots) s.id};
      final merged = <({String id, int count})>[..._snapshots];
      for (final raw in (scanned['items'] as List?) ?? const <dynamic>[]) {
        final m = raw as Map;
        final id = '${m['id']}';
        if (existing.add(id)) {
          merged
              .add((id: id, count: m['count'] is int ? m['count'] as int : 0));
        }
      }
      merged.sort((a, b) => b.id.compareTo(a.id));
      _snapshots = merged;
      if (_backupInfo == null && scanned['hasBackup'] == true) {
        _backupInfo = (
          count: scanned['backupCount'] as int? ?? 0,
          size: scanned['backupSize'] as int? ?? 0,
        );
      }
    } catch (_) {
      // 后台扫描失败不影响启动与已有 SQLite 快照
    }
  }

  @override
  LoadResult load() => throw UnsupportedError('SQLite 持久层必须使用 loadAsync()');

  @override
  void save(IcostState state) {
    unawaited(saveAsync(state));
  }

  @override
  Future<void> waitForWrites() => _writeQueue;

  @override
  Future<void> saveAsync(IcostState state) {
    // toJson() 只是浅拷贝 raw，很轻；jsonEncode + 指纹 + AES 加密 + 哈希
    // 全部放到后台 isolate，避免大数据保存阻塞主线程。
    final data = state.toJson();
    final count = state.records.length;
    final task = _writeQueue.then((_) async {
      final prep = await _encodeInBackground(data);
      try {
        await _writePayload(prep.plain,
            sealed: prep.sealed,
            hash: prep.hash,
            fingerprint: prep.fingerprint,
            recordCount: count,
            financeIndex: prep.financeIndex);
      } catch (e) {
        // P0-03：写失败默认直接报错（不清空、不删除数据库）。
        // 仅当明确是数据库文件损坏时才尝试备份原文件后重建；
        // 锁竞争（BUSY/LOCKED）已在事务层重试，绝不通过删库“修复”。
        final msg = '$e'.toLowerCase();
        final corrupt = msg.contains('malformed') ||
            msg.contains('not a database') ||
            msg.contains('database disk image') ||
            msg.contains('file is encrypted');
        if (_legacyStore == null || !corrupt) rethrow;
        try {
          final src = File(path);
          if (await src.exists()) {
            await src
                .copy('$path.corrupt-${DateTime.now().millisecondsSinceEpoch}');
          }
        } catch (_) {}
        try {
          await _db?.close();
        } catch (_) {}
        _db = null;
        _dbOpening = null;
        await deleteDatabase(path);
        await _database;
        await _writePayload(prep.plain,
            sealed: prep.sealed,
            hash: prep.hash,
            fingerprint: prep.fingerprint,
            recordCount: count,
            financeIndex: prep.financeIndex);
      }
    });
    _writeQueue = task.catchError((_) {});
    return task;
  }

  /// 在后台 isolate 编码 JSON + 计算指纹 + AES-GCM 加密 + SHA-256。
  ///
  /// 安全约束：isolate 不可用、异常或超时一律直接抛出，禁止回退到主 isolate
  /// 同步编码/加密大账本；本次保存在上层失败并提示，内存数据与磁盘旧数据
  /// 都不会被覆盖。
  Future<({
    String plain,
    String sealed,
    String hash,
    String fingerprint,
    Map<String, int> financeIndex
  })> _encodeInBackground(Map<String, dynamic> data) async {
    final keyInfo = await _ensureKey();
    final args = <String, dynamic>{'key': keyInfo.key, 'data': data};
    final Map<String, dynamic> m;
    try {
      m = await compute(encodeAndSealStateInBackground, args)
          .timeout(const Duration(seconds: 30));
    } catch (e) {
      throw StateError('后台保存编码/加密失败（已中止，不覆盖原数据）：$e');
    }
    final idx = <String, int>{};
    final rawIdx = m['financeIndex'];
    if (rawIdx is Map) {
      rawIdx.forEach((k, v) {
        idx['$k'] = v is int ? v : (v is num ? v.toInt() : 0);
      });
    }
    return (
      plain: m['plain'] as String,
      sealed: m['sealed'] as String,
      hash: m['hash'] as String,
      fingerprint: m['fingerprint'] as String,
      financeIndex: idx,
    );
  }

  /// 后台解密一段密文（按需恢复快照 / 备份时用）。
  Future<String?> _decryptTextInBackground(String raw) async {
    final keyInfo = await _ensureKey();
    final args = <String, dynamic>{'key': keyInfo.key, 'raw': raw};
    try {
      return await compute(decryptTextInBackground, args)
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      // P0-02：禁止回退主线程同步解密；失败按无法读取处理。
      return null;
    }
  }

  @override
  String? snapshot({int keep = 7, DateTime? now}) {
    if (!_hasPayload) return null;
    final d = now ?? DateTime.now();
    String p(int n) => n.toString().padLeft(2, '0');
    final id = '${d.year}-${p(d.month)}-${p(d.day)}';
    unawaited(snapshotAsync(keep: keep, now: d).catchError((_) => null));
    return id;
  }

  @override
  Future<String?> snapshotAsync({int keep = 7, DateTime? now}) async {
    if (!_hasPayload) return null;
    final d = now ?? DateTime.now();
    String p(int n) => n.toString().padLeft(2, '0');
    final id = '${d.year}-${p(d.month)}-${p(d.day)}';
    final task = _writeQueue.then((_) async {
      final db = await _database;
      // 直接复用主数据的密文与已知条数：无需在主线程重新加密/解析整包。
      final cur = await db.query('app_state',
          columns: ['payload', 'payload_hash'], where: 'id = 1', limit: 1);
      final sealed = cur.isEmpty ? null : cur.first['payload'] as String?;
      if (sealed == null || sealed.isEmpty) return id;
      await runWithSqliteBusyRetry(() async {
        await db.transaction((txn) async {
          await txn.insert(
              'backup_snapshots',
              {
                'id': id,
                'payload': sealed,
                'record_count': _lastRecordCount,
                'payload_hash': '${cur.first['payload_hash'] ?? ''}',
                'created_at': d.toUtc().toIso8601String(),
              },
              conflictAlgorithm: ConflictAlgorithm.ignore);
          await txn.execute(
              "DELETE FROM backup_snapshots WHERE id NOT LIKE 'auto-%' AND id NOT IN (SELECT id FROM backup_snapshots WHERE id NOT LIKE 'auto-%' ORDER BY id DESC LIMIT ?)",
              [keep]);
        });
      });
      await _refreshCaches(db);
    });
    _writeQueue = task.then((_) {}).catchError((_) {});
    await task;
    return id;
  }

  @override
  int snapshotCount() =>
      _snapshots.where((s) => !s.id.startsWith('auto-')).length;
  @override
  List<({String id, int count})> listSnapshots() =>
      _snapshots.where((s) => !s.id.startsWith('auto-')).toList();

  /// 同步接口：只返回内存里已缓存的明文（启动时不再预载任何快照明文），
  /// 或旧 .daily 文件同步读取。正常恢复路径走 [readSnapshotTextAsync]。
  @override
  String? readSnapshotText(String id) =>
      _snapshotTexts[id] ?? _legacyStore?.readSnapshotText(id);

  @override
  Future<String?> readSnapshotTextAsync(String id) async {
    final cached = _snapshotTexts[id];
    if (cached != null) return cached;
    try {
      final db = await _database;
      final rows = await db.query('backup_snapshots',
          columns: ['payload', 'payload_hash'],
          where: 'id = ?',
          whereArgs: [id],
          limit: 1);
      if (rows.isNotEmpty) {
        final sealed = rows.first['payload'] as String?;
        if (sealed != null && sealed.isNotEmpty) {
          final plain = await _decryptTextInBackground(sealed);
          if (plain == null) return null;
          final expected = '${rows.first['payload_hash'] ?? ''}';
          // 新快照带校验和；历史快照（无 hash）保持兼容，仍由结构校验兜底。
          if (expected.isNotEmpty && _hash(plain) != expected) return null;
          return plain;
        }
      }
    } catch (_) {}
    // 旧版本 .daily 快照：后台 isolate 读文件并解密
    try {
      final f = File('$legacyPath.daily/$id.json');
      if (await f.exists()) {
        return await _decryptTextInBackground(await f.readAsString());
      }
    } catch (_) {}
    return _legacyStore?.readSnapshotText(id);
  }

  @override
  ({int count, int size})? get backupInfo => _backupInfo;

  @override
  String? readBackupText() => _backupPayload ?? _legacyStore?.readBackupText();

  @override
  Future<String?> readBackupTextAsync() async {
    final cached = _backupPayload;
    if (cached != null) return cached;
    try {
      final db = await _database;
      final rows = await db.query('backup_snapshots',
          columns: ['payload', 'payload_hash'],
          orderBy: 'created_at DESC',
          limit: 1);
      if (rows.isNotEmpty) {
        final sealed = rows.first['payload'] as String?;
        if (sealed != null && sealed.isNotEmpty) {
          final plain = await _decryptTextInBackground(sealed);
          if (plain == null) return null;
          final expected = '${rows.first['payload_hash'] ?? ''}';
          if (expected.isNotEmpty && _hash(plain) != expected) return null;
          return plain;
        }
      }
    } catch (_) {}
    try {
      final f = File('$legacyPath.bak');
      if (await f.exists()) {
        return await _decryptTextInBackground(await f.readAsString());
      }
    } catch (_) {}
    return _legacyStore?.readBackupText();
  }

  @override
  void wipe() {
    unawaited(wipeAsync());
  }

  @override
  Future<void> wipeAsync() async {
    await _writeQueue;
    try {
      final db = await _database;
      await db.transaction((txn) async {
        await txn.delete('app_state');
        await txn.delete('backup_snapshots');
        await txn.delete('migration_history');
        await txn.delete('finance_index');
        await txn.delete('finance_meta');
      });
    } catch (_) {
      // 显式重置也应能修复损坏数据库：移除数据库文件并重建空 schema。
      try {
        await _db?.close();
      } catch (_) {}
      _db = null;
      _dbOpening = null;
      await deleteDatabase(path);
      await _database;
    }
    // 用户显式清空数据时，旧 JSON 回退源也必须一起清除，避免下次
    // 数据库被移除后意外复活重置前的账本。正常迁移不会触碰这些文件。
    (_legacyStore ??= JsonStoreFile(legacyPath, keyPath: keyPath)).wipe();
    _hasPayload = false;
    _backupPayload = null;
    _backupInfo = null;
    _snapshots = [];
    _snapshotTexts.clear();
  }
}

/// 兼容两套存储的启动壳：
///
/// v1.3.3 引入 SQLite 后，老用户覆盖安装首次启动需要走「旧 JSON → SQLite」
/// 迁移，这条链路在真实老数据上出现过卡死/极慢，导致一直停在启动转圈页。
/// 而旧 JSON 存储（v1.2.7 起沿用）是长期验证可用的路径，因此这里按以下策略选路：
///
/// 1. 只有旧 JSON 文件（绝大多数老用户）→ 直接用 JSON 存储，绕开 SQLite 迁移；
///    首次启动只读 + 解析都在后台 isolate，界面立刻可用。
/// 2. 只有 SQLite 库、或 SQLite 明显比旧 JSON 更新（新版本里导入/写入过数据）
///    → 走 SQLite 读取；若 8 秒内没返回则回退旧 JSON，绝不无限等待。
/// 3. JSON 与 SQLite 都没有 → 视为首次启动，之后数据同样写入 JSON 文件。
///
/// 写回统一写到本次实际加载来源的那套存储，避免两边数据互相覆盖/错位。
class _BootStateStore implements StatePersistence {
  _BootStateStore(this.dbPath, this.legacyPath, this.keyPath);

  final String dbPath;
  final String legacyPath;
  final String? keyPath;

  late final JsonStoreFile _json = JsonStoreFile(legacyPath, keyPath: keyPath);
  late final SqliteStateStore _sqlite = SqliteStateStore(dbPath,
      legacyPath: legacyPath, keyPath: keyPath ?? '$legacyPath.key');
  StatePersistence? _active;

  StatePersistence get _a => _active ?? _json;

  Future<bool> _preferSqlite() async {
    try {
      final df = File(dbPath);
      if (!await df.exists()) return false;
      final jf = File(legacyPath);
      if (!await jf.exists()) return true;
      final jm = await jf.lastModified();
      final dm = await df.lastModified();
      return dm.difference(jm).inSeconds > 5;
    } catch (_) {
      return false;
    }
  }

  Future<LoadResult?> _trySqlite() async {
    try {
      // 外层超时必须大于内部各阶段超时（打开 15s + 旧库迁移 + 后台解码 30s），
      // 否则会在大账本仍在正常解密时提前放弃，误判为失败。
      final r = await _sqlite.loadAsync().timeout(const Duration(seconds: 90));
      if (r.status == LoadStatus.ok && r.state != null) {
        _active = _sqlite;
        return r;
      }
      // 数据库可打开但没有主数据（清空后尚未落盘 / 新建库）：如实返回 empty，
      // 不能当作损坏，否则会永久卡在只读保护。
      if (r.status == LoadStatus.empty) {
        _active = _sqlite;
        return r;
      }
    } catch (_) {}
    return null;
  }

  @override
  Future<LoadResult> loadAsync() async {
    final preferDb = await _preferSqlite();
    if (preferDb) {
      // SQLite 是较新的数据来源：读不出来就按损坏保护，绝不静默回退旧 JSON
      // 并把写入切走（否则会读回迁移前的旧数据，之后新数据还写进旧 JSON）。
      final r = await _trySqlite();
      if (r != null) return r;
      _active = _json;
      return LoadResult(LoadStatus.corrupt, error: '本地数据库读取超时或校验失败，已保留原文件');
    }
    LoadResult jr;
    try {
      jr = await _json.loadAsync().timeout(const Duration(seconds: 15));
    } catch (_) {
      jr = LoadResult(LoadStatus.corrupt, error: '读取旧版数据超时');
    }
    if (jr.status == LoadStatus.ok && jr.state != null) {
      _active = _json;
      return jr;
    }
    if (jr.status == LoadStatus.empty) {
      // 旧 JSON 不存在：看 SQLite 是否存过数据（清数据后在新版里导入过）
      if (await File(dbPath).exists()) {
        final r = await _trySqlite();
        if (r != null && r.status == LoadStatus.ok) return r;
      }
      _active = _json;
      return jr;
    }
    if (await File(dbPath).exists()) {
      // 旧 JSON 已损坏：只有 SQLite 确认可读才接管，否则保留损坏信号。
      final r = await _trySqlite();
      if (r != null && r.status == LoadStatus.ok) return r;
    }
    _active = _json;
    return jr;
  }

  @override
  String get path => _a.path;

  @override
  LoadResult load() => _a.load();

  @override
  void save(IcostState state) => _a.save(state);

  @override
  Future<void> saveAsync(IcostState state) => _a.saveAsync(state);

  @override
  Future<void> waitForWrites() => _a.waitForWrites();

  @override
  String? snapshot({int keep = 7, DateTime? now}) =>
      _a.snapshot(keep: keep, now: now);

  @override
  Future<String?> snapshotAsync({int keep = 7, DateTime? now}) =>
      _a.snapshotAsync(keep: keep, now: now);

  @override
  int snapshotCount() => _a.snapshotCount();

  @override
  List<({String id, int count})> listSnapshots() => _a.listSnapshots();

  @override
  String? readSnapshotText(String id) => _a.readSnapshotText(id);

  @override
  Future<String?> readSnapshotTextAsync(String id) =>
      _a.readSnapshotTextAsync(id);

  @override
  ({int count, int size})? get backupInfo => _a.backupInfo;

  @override
  String? readBackupText() => _a.readBackupText();

  @override
  Future<String?> readBackupTextAsync() => _a.readBackupTextAsync();

  @override
  void wipe() {
    // 必须清两套存储：只清 active 会留下另一套旧库，下次启动
    // _preferSqlite() 会把它当成唯一数据源，把「已清空」的数据复活。
    try {
      _json.wipe();
    } catch (_) {}
    try {
      _sqlite.wipe();
    } catch (_) {}
    _active = null;
  }

  @override
  Future<void> wipeAsync() async {
    try {
      await _json.wipeAsync();
    } catch (_) {}
    try {
      await _sqlite.wipeAsync();
    } catch (_) {}
    _active = null;
  }
}

StatePersistence createStateStore(String databasePath, String legacyPath,
        {String? keyPath}) =>
    _BootStateStore(databasePath, legacyPath, keyPath);
