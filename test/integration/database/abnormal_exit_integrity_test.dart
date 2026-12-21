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

/// 任务 03：异常退出后的数据完整性测试。
///
/// 现有测试都在写完数据后调用 `db.close()`（会触发 WAL checkpoint），
/// 本文件补齐真实缺口：进程异常退出、WAL 尚未 checkpoint 就中断时，
/// 从 `db + db-wal + db-shm` 文件快照恢复，验证数据完整、哈希校验通过、
/// 快照/备份元数据仍在；并覆盖重复/并发写入与写入失败的完整性。

IcostState _state(int n, {String note = 'crash'}) =>
    IcostState.fromJson(<String, dynamic>{
      'version': 1,
      'ledger': '默认账本',
      'records': <dynamic>[
        for (var i = 0; i < n; i++)
          <String, dynamic>{
            'id': 'c-$i',
            'type': 'expense',
            'amount': 10.0 + i,
            'currency': 'CNY',
            'catId': 'food',
            'accountId': 'a1',
            'date': '2026-06-${(i % 28 + 1).toString().padLeft(2, '0')}T10:00',
            'note': '$note-$i',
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

/// 复制数据库文件三件套，模拟异常退出后文件系统留下的快照（WAL 未 checkpoint）。
Future<void> _copyDbSnapshot(String from, String to) async {
  for (final ext in const ['', '-wal', '-shm']) {
    final f = File('$from$ext');
    if (f.existsSync()) await f.copy('$to$ext');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory dir;
  setUp(
      () async => dir = await Directory.systemTemp.createTemp('youshu-crash-'));
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('WAL 未 checkpoint 时异常退出：从文件快照恢复，数据完整且哈希校验通过', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    await store.saveAsync(_state(40));
    await store.waitForWrites();

    // 未正常关闭连接：WAL 中仍有已提交但未 checkpoint 的数据。
    final wal = File('$dbPath-wal');
    expect(wal.existsSync(), isTrue, reason: 'WAL 模式应有 -wal 文件');
    expect(wal.lengthSync(), greaterThan(0), reason: 'WAL 应含未 checkpoint 的提交');

    // 复制崩溃后的文件快照，用全新 store 从快照恢复（复用密钥）。
    final recoveredPath = '${dir.path}/recovered.db';
    await _copyDbSnapshot(dbPath, recoveredPath);
    final recovered = SqliteStateStore(recoveredPath,
        legacyPath: '${dir.path}/recovered.json', keyPath: keyPath);
    final result = await recovered.loadAsync();
    expect(result.status, LoadStatus.ok, reason: '崩溃恢复后应正常加载: ${result.error}');
    expect(result.state, isNotNull);
    expect(result.state!.records.length, 40);
    expect(result.state!.records.first.id, 'c-0');
    expect(result.state!.records.last.id, 'c-39');
    expect(result.state!.records.every((r) => r.note.startsWith('crash-')),
        isTrue);

    // 恢复后 payload_hash 与 payload 一致（后台解码必须校验通过）。
    final db = await databaseFactory.openDatabase(recoveredPath);
    final row = (await db.query('app_state')).first;
    expect(row['payload_hash'], isNotEmpty);
    expect(row['revision'], 1);
    await db.close();
    await recovered.waitForWrites();
  });

  test('异常退出后自动快照与备份元数据仍在，可逐条恢复', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    // 两次写入：第二次业务指纹变化，会在事务内生成 auto 快照。
    await store.saveAsync(_state(10, note: 'before'));
    await store.waitForWrites();
    await store.saveAsync(_state(12, note: 'after'));
    await store.waitForWrites();
    final snapId = await store.snapshotAsync(now: DateTime(2026, 12, 18));
    expect(snapId, '2026-12-18');

    await _copyDbSnapshot(dbPath, '${dir.path}/recovered.db');
    final recovered = SqliteStateStore('${dir.path}/recovered.db',
        legacyPath: '${dir.path}/recovered.json', keyPath: keyPath);
    final result = await recovered.loadAsync();
    expect(result.status, LoadStatus.ok, reason: '${result.error}');
    expect(result.state!.records.length, 12);

    // 崩溃恢复后每日快照可读且哈希校验通过。
    final snapText = await recovered.readSnapshotTextAsync('2026-12-18');
    expect(snapText, isNotNull);
    final snapState = IcostState.fromJson(
        Map<String, dynamic>.from(jsonDecode(snapText!) as Map));
    expect(snapState.records.length, 12);
    expect(recovered.backupInfo, isNotNull);
    await recovered.waitForWrites();
  });

  test('重复/并发写入（同批任务多次提交）后数据完整、revision 单调、无半写入', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    // 并发提交 5 次（写队列串行化），每次条数递增。
    final futures = <Future<void>>[
      for (var i = 1; i <= 5; i++) store.saveAsync(_state(i * 3)),
    ];
    await Future.wait(futures);
    await store.waitForWrites();

    final reopened =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final result = await reopened.loadAsync();
    expect(result.status, LoadStatus.ok, reason: '${result.error}');
    // 最终状态是最后一次提交，数据完整无半写入。
    expect(result.state!.records.length, 15);
    expect(result.state!.records.last.id, 'c-14');
    final db = await databaseFactory.openDatabase(dbPath);
    final row = (await db.query('app_state')).first;
    // 5 次提交 revision 连续递增，无丢失。
    expect(row['revision'], 5);
    await db.close();
    await reopened.waitForWrites();
  });

  test('写入被中断（主 payload 哈希被破坏）时进入损坏保护，绝不落空数据', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    await store.saveAsync(_state(8));
    await store.waitForWrites();

    // 模拟中断导致 payload 与哈希不匹配：保留密文，改坏哈希字段。
    final db = await databaseFactory.openDatabase(dbPath);
    final before =
        (await db.query('app_state', columns: ['payload'])).first['payload'];
    await db.update('app_state', {'payload_hash': 'deadbeef'});
    await db.close();

    final reopened =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final result = await reopened.loadAsync();
    expect(result.status, LoadStatus.corrupt);
    expect(result.state, isNull, reason: '损坏时不得用空状态冒充数据');

    // 原始密文未被清空、未被空数据覆盖。
    final check = await databaseFactory.openDatabase(dbPath);
    final after =
        (await check.query('app_state', columns: ['payload'])).first['payload'];
    expect(after, before);
    await check.close();
    await reopened.waitForWrites();
  });

  test('主 payload 损坏、旧 JSON 可用：回退读取成功并带提示，原始密文不被清空', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    Directory('${dir.path}/key').createSync(recursive: true);
    final key = DataCipher.generateKey();
    File(keyPath).writeAsStringSync(key);

    // 1) 写入一份完好的 SQLite 主 payload，作为被破坏的对象。
    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    await store.saveAsync(_state(9, note: 'main'));
    await store.waitForWrites();

    // 2) 另放一份有效的旧 JSON（迁移前备份仍在，用同一把密钥加密）。
    final legacyRaw = DataCipher.fromKeyString(key)
        .seal(jsonEncode(_state(3, note: 'legacy').toJson()));
    File(legacy).writeAsStringSync(legacyRaw);

    // 3) 破坏主 payload 的哈希：后台解码会判定校验失败，进入 _recoverLegacy。
    final db = await databaseFactory.openDatabase(dbPath);
    final before =
        (await db.query('app_state', columns: ['payload'])).first['payload'];
    await db.update('app_state', {'payload_hash': 'deadbeef'});
    await db.close();

    final reopened =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final result = await reopened.loadAsync();
    expect(result.status, LoadStatus.ok,
        reason: '旧 JSON 可用时应回退成功: ${result.error}');
    expect(result.state, isNotNull);
    expect(result.state!.records.length, 3, reason: '应回退读取旧 JSON 的 3 条');
    expect(result.state!.records.every((r) => r.note.startsWith('legacy-')),
        isTrue);
    expect(result.error, isNotNull, reason: '回退必须给用户可读提示');
    expect(result.error, contains('已回退读取旧 JSON'), reason: '提示应说明已回退旧 JSON');

    // 4) 原始损坏密文未被清空、未被旧 JSON 覆盖回主库。
    final check = await databaseFactory.openDatabase(dbPath);
    final after =
        (await check.query('app_state', columns: ['payload'])).first['payload'];
    expect(after, before, reason: '回退只读旧 JSON，不得改写主 payload');
    await check.close();
    await reopened.waitForWrites();
  });

  test('后台 isolate 解码失败（结构非法但哈希匹配）：进入损坏保护，绝不把坏数据写回磁盘', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    Directory('${dir.path}/key').createSync(recursive: true);
    final key = DataCipher.generateKey();
    File(keyPath).writeAsStringSync(key);

    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    await store.saveAsync(_state(7, note: 'good'));
    await store.waitForWrites();

    // 构造「能被正确解密、哈希也匹配，但明文不是合法 IcostState 结构」的坏数据：
    // 这样走的是后台 reason='parse' 分支（区别于哈希/解密失败），
    // 且旧 JSON 不可用，最终必须进入损坏保护而非空数据/只读好数据。
    final cipher = DataCipher.fromKeyString(key);
    final badPlain = '<not-json>{bad state';
    final badSealed = cipher.seal(badPlain);
    final matchingHash = sha256.convert(utf8.encode(badPlain)).toString();

    final db = await databaseFactory.openDatabase(dbPath);
    await db.update('app_state', {
      'payload': badSealed,
      'payload_hash': matchingHash,
    });
    await db.close();

    final reopened =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final result = await reopened.loadAsync();
    expect(result.status, LoadStatus.corrupt,
        reason: '结构解析失败且旧 JSON 不可用，必须进入损坏保护');
    expect(result.state, isNull, reason: '损坏时不得用空状态冒充正常数据（只读保护语义）');
    expect(result.error, isNotNull);
    expect(result.error, contains('旧 JSON 也不可用'),
        reason: '应明确提示无法恢复，交由用户走备份恢复');

    // 损坏保护绝不把坏数据 / 空数据写回主 payload。
    final check = await databaseFactory.openDatabase(dbPath);
    final after =
        (await check.query('app_state', columns: ['payload'])).first['payload'];
    expect(after, badSealed, reason: '坏密文原样保留，未被空状态覆盖');
    await check.close();
    await reopened.waitForWrites();
  });
}
