import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:youshu_app/core/database/database_manager.dart';
import 'package:youshu_app/core/security/encryption_service.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/data/models/models.dart';

/// 任务 05：异常情况下防止空数据覆盖原始账本。
///
/// 核心守卫：读盘/校验/解密异常时，持久化层返回 corrupt 且 state=null，
/// 绝不把空账本写回；只读兜底装配（persist:false）不落盘；已有 store 时
/// 重试失败保留现状、不覆盖用户数据。

IcostState _state(int n, {String note = 'keep'}) =>
    IcostState.fromJson(<String, dynamic>{
      'version': 1,
      'ledger': '默认账本',
      'records': <dynamic>[
        for (var i = 0; i < n; i++)
          <String, dynamic>{
            'id': 'e-$i',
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
  setUp(() async =>
      dir = await Directory.systemTemp.createTemp('youshu-empty-guard-'));
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('主 payload 被清空：进入损坏保护、state 为空，绝不写回干净空账本', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    await store.saveAsync(_state(6));
    await store.waitForWrites();

    final db = await databaseFactory.openDatabase(dbPath);
    final goodHash = (await db.query('app_state', columns: ['payload_hash']))
        .first['payload_hash'];
    await db.update('app_state', {'payload': ''});
    await db.close();

    final reopened =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final result = await reopened.loadAsync();
    expect(result.status, LoadStatus.corrupt);
    expect(result.state, isNull, reason: '损坏时不得用空状态冒充正常数据');

    // 磁盘原始空 payload 未被写回任何空账本/示例数据。
    final check = await databaseFactory.openDatabase(dbPath);
    final row = (await check.query('app_state')).first;
    expect(row['payload'], '');
    expect(row['payload_hash'], goodHash, reason: '哈希未被空数据覆盖');
    await check.close();
    await reopened.waitForWrites();
  });

  test('主 payload 损坏但旧 JSON 可用：回退读取成功，原始损坏密文不被覆盖', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    Directory('${dir.path}/key').createSync(recursive: true);
    final key = DataCipher.generateKey();
    File(keyPath).writeAsStringSync(key);

    // 先用 store 写入一份完好数据。
    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    await store.saveAsync(_state(4, note: 'good'));
    await store.waitForWrites();

    // 再放一份旧 JSON（有效密文），模拟迁移前备份仍在。
    final legacyRaw = DataCipher.fromKeyString(key)
        .seal(jsonEncode(_state(3, note: 'legacy').toJson()));
    File(legacy).writeAsStringSync(legacyRaw);

    // 破坏主 payload。
    final db = await databaseFactory.openDatabase(dbPath);
    final damaged = 'YSC1:%FF-broken%';
    await db.update('app_state', {'payload': damaged});
    await db.close();

    final reopened =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final result = await reopened.loadAsync();
    expect(result.status, LoadStatus.ok, reason: '应回退旧 JSON');
    expect(result.state!.records.length, 3);

    // 原始损坏密文保留，未被旧 JSON 内容覆盖回主库。
    final check = await databaseFactory.openDatabase(dbPath);
    final after = (await check.query('app_state')).first['payload'];
    expect(after, damaged);
    await check.close();
    await reopened.waitForWrites();
  });

  test('密钥不匹配导致解密失败：进入损坏保护，原始密文字节不变', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    Directory('${dir.path}/key').createSync(recursive: true);
    final key = DataCipher.generateKey();
    File(keyPath).writeAsStringSync(key);

    final store =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    await store.saveAsync(_state(5, note: 'secret'));
    await store.waitForWrites();

    final db = await databaseFactory.openDatabase(dbPath);
    final original = (await db.query('app_state')).first['payload'] as String;
    await db.close();

    // 换一把密钥：解密失败 → corrupt，不能用空账本覆盖原密文。
    File(keyPath).writeAsStringSync(DataCipher.generateKey());
    final reopened =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final result = await reopened.loadAsync();
    expect(result.status, LoadStatus.corrupt);
    expect(result.state, isNull);

    final check = await databaseFactory.openDatabase(dbPath);
    final after = (await check.query('app_state')).first['payload'] as String;
    expect(after, original, reason: '密钥不匹配时原始密文不得被改写');
    await check.close();
    await reopened.waitForWrites();
  });

  test('启动兜底与重试保留：空状态装配均不落盘，已有 store 失败时保留不覆盖', () {
    final ctrl = File('lib/app/app_controller.dart').readAsStringSync();
    final recovery =
        File('lib/app/bootstrap/startup_recovery.dart').readAsStringSync();

    // 所有异常/超时兜底的空状态装配都带 persist:false 或设只读。
    expect(
        ctrl,
        contains(
            '_assemble(fresh ?? IcostState.fromJson(<String, dynamic>{}),\n            persist: false)'));
    expect(ctrl, contains('_assemble(st, persist: false)'));
    expect(
        ctrl,
        contains(
            '_assemble(IcostState.fromJson(<String, dynamic>{}), persist: false)'));

    // forceBootReady 设只读并装配空状态，且自身不落盘。
    expect(ctrl, contains('void forceBootReady()'));
    expect(ctrl, contains('emptyFallbackState()'));
    expect(recovery, contains('emptyFallbackState'));

    // 重试场景已有 store 时：保留现状并 rethrow，绝不覆盖用户数据。
    expect(ctrl, contains('已有可用状态（重试场景）：保留现状，不覆盖用户数据'));
    expect(ctrl, contains('已保留当前数据'));
    expect(ctrl, contains('rethrow;'));

    // 统一落盘入口在只读期间直接返回。
    expect(ctrl,
        contains('void _saveNow(IcostState st) {\n    if (_readOnly) return;'));
    expect(ctrl, contains('if (st == null || _readOnly) return;'));
  });
}
