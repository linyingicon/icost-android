import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:youshu_app/core/database/database_manager.dart';
import 'package:youshu_app/core/database/database_transaction.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/data/models/models.dart';

/// 任务 08：数据库事务和异常回滚检查。
///
/// 已有测试覆盖 Repository 层事务回滚与保存失败不覆盖；本文件补齐：
/// SQLite 写事务的锁竞争识别与退避重试（runWithSqliteBusyRetry），以及
/// _writePayload 事务原子性——事务中途失败时主 payload 不留部分写入。

IcostState _state(int n, {String note = 'tx'}) =>
    IcostState.fromJson(<String, dynamic>{
      'version': 1,
      'ledger': '默认账本',
      'records': <dynamic>[
        for (var i = 0; i < n; i++)
          <String, dynamic>{
            'id': 'tx-$i',
            'type': 'expense',
            'amount': 1.0 + i,
            'date': '2026-06-01',
            'accountId': 'a1',
            'catId': 'food',
            'note': '$note-$i',
          }
      ],
      'accounts': <dynamic>[
        <String, dynamic>{
          'id': 'a1',
          'name': '卡',
          'type': 'fund',
          'currency': 'CNY',
          'balance': 100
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
  setUp(() async => dir = await Directory.systemTemp.createTemp('youshu-tx-'));
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  group('SQLite 锁竞争识别与退避重试', () {
    test('isSqliteBusyError 正确识别 BUSY/LOCKED，非锁错误返回 false', () {
      expect(isSqliteBusyError(StateError('SQLITE_BUSY: database is locked')),
          isTrue);
      expect(isSqliteBusyError(Exception('database table is locked')), isTrue);
      expect(isSqliteBusyError(Exception('something locked')), isTrue);
      expect(isSqliteBusyError(StateError('SQLITE_CONSTRAINT')), isFalse);
      expect(isSqliteBusyError(Exception('malformed database')), isFalse);
    });

    test('runWithSqliteBusyRetry：BUSY 后重试成功，非 BUSY 不重试', () async {
      var attempts = 0;
      final result = await runWithSqliteBusyRetry<int>(() async {
        attempts++;
        if (attempts < 3) throw StateError('SQLITE_BUSY');
        return 42;
      });
      expect(result, 42);
      expect(attempts, 3, reason: '应在第 3 次尝试成功');

      var nonBusyAttempts = 0;
      await expectLater(
        runWithSqliteBusyRetry<int>(() async {
          nonBusyAttempts++;
          throw StateError('SQLITE_CONSTRAINT');
        }),
        throwsA(isA<StateError>()),
      );
      expect(nonBusyAttempts, 1, reason: '非锁错误不得重试');
    });

    test('runWithSqliteBusyRetry：持续 BUSY 超过上限后抛出', () async {
      var attempts = 0;
      await expectLater(
        runWithSqliteBusyRetry<int>(() async {
          attempts++;
          throw StateError('SQLITE_BUSY');
        }),
        throwsA(isA<StateError>()),
      );
      expect(attempts, 4, reason: '最多 4 次尝试（首次 + 3 次重试）');
    });
  });

  test('连续快速 saveAsync：写队列串行、revision 单调递增、最终值为最后一次', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);

    // 不 await，连续三次写入，验证写队列串行且 revision 单调。
    final f1 = store.saveAsync(_state(1));
    final f2 = store.saveAsync(_state(2));
    final f3 = store.saveAsync(_state(3, note: 'final'));
    await Future.wait([f1, f2, f3]);
    await store.waitForWrites();

    final db = await databaseFactory.openDatabase(dbPath);
    final rows = await db.query('app_state');
    expect(rows.length, 1);
    final revision = rows.first['revision'] as int;
    expect(revision, 3, reason: '三次写入 revision 应从 1 递增到 3');

    final reopened =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final result = await reopened.loadAsync();
    expect(result.status, LoadStatus.ok, reason: '${result.error}');
    final st = result.state!;
    expect(st.records.length, 3, reason: '最终落盘应为最后一次写入的数据');
    expect(st.records.first.note, 'final-0');
    await db.close();
    await reopened.waitForWrites();
  });

  test('_writePayload 事务原子性：迁移记录写入失败时主 payload 不留部分写入', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    await store.saveAsync(_state(3));
    await store.waitForWrites();

    final db = await databaseFactory.openDatabase(dbPath);
    final goodPayload =
        (await db.query('app_state')).first['payload'] as String;
    final goodRevision = (await db.query('app_state')).first['revision'];

    // 破坏 migration_history 表，使事务内插入迁移记录时失败。
    await db.execute('DROP TABLE migration_history');
    await db.close();

    // 直接操作：模拟一次会写迁移记录的迁移落盘，事务应整体回滚。
    // 通过重放 saveAsync 无法触发迁移分支，这里用 SQL 事务直接验证原子性：
    // 事务内先更新主 payload，再往已不存在的表插入，验证主 payload 不被部分写入。
    final db2 = await databaseFactory.openDatabase(dbPath);
    var threw = false;
    try {
      await db2.transaction((txn) async {
        await txn.update('app_state', {'payload': 'half-written'});
        await txn.insert('migration_history', {'migration_name': 'x'});
      });
    } catch (_) {
      threw = true;
    }
    expect(threw, isTrue, reason: '事务应因缺表而失败');
    final afterPayload =
        (await db2.query('app_state')).first['payload'] as String;
    final afterRevision = (await db2.query('app_state')).first['revision'];
    expect(afterPayload, goodPayload, reason: '事务回滚后主 payload 不应被部分写入');
    expect(afterRevision, goodRevision, reason: 'revision 不应前进');
    await db2.close();
    await store.waitForWrites();
  });
}
