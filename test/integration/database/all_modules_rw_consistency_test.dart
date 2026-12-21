import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:youshu_app/core/database/database_manager.dart';
import 'package:youshu_app/core/security/encryption_service.dart';
import 'package:youshu_app/core/isolate/isolate_manager.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/repositories/repositories.dart';

/// 任务 06：全模块数据库读写一致性检查。
///
/// 架构约定：UI/Controller → Repository → Store → IcostState.raw →
/// 统一持久化（编码/加密/校验/落盘）。本测试验证：
/// 1. 所有模块经 Repository 写入后都落在同一份 raw 的正确分区；
/// 2. 经后台编码→加密→校验→解密→解析全链路往返，所有模块的字段无损；
/// 3. 从 SQLite 重载后，所有模块读回值与写入一致（无串写、无丢失）。

Map<String, dynamic>? _account(IcostState st, String id) {
  final list = st.raw['accounts'] as List? ?? const <dynamic>[];
  for (final e in list) {
    if (e is Map && '${e['id']}' == id) return Map<String, dynamic>.from(e);
  }
  return null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory dir;
  late Store store;
  late AppRepositories repos;
  late String testKey;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('youshu-rw-consistency-');
    store = Store(IcostState.fromJson(
        jsonDecode(File('assets/sample_state.json').readAsStringSync())
            as Map<String, dynamic>));
    repos = AppRepositories(storeProvider: () => store);
    testKey = DataCipher.generateKey();
  });
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('全模块写入落在同一 raw 的正确分区，读回值一致', () {
    // 账户
    final acc = repos.accounts.create({
      'id': 'cons-acc',
      'name': '一致性卡',
      'type': 'fund',
      'balance': 500,
    });
    // 流水
    final rec = repos.transactions.add({
      'type': 'expense',
      'amount': 33.3,
      'accountId': acc.id,
      'catId': 'food',
      'date': '2026-06-15',
      'note': '一致性流水',
    });
    // 预算
    repos.budgets.setMonthlyTotal(888.8);
    // 账本
    repos.ledgers.create('一致性账本');
    // 分类
    final cat = repos.categories.create(name: '一致性分类', type: 'expense');
    // 券包
    repos.benefits.create({
      'id': 'cons-benefit',
      'name': '一致性券包',
      'cost': 10,
      'total': 3,
      'charge': 30,
      'cut': 12,
    });
    // 设置
    repos.settings.setProfileName('一致性昵称');

    final raw = store.state.raw;
    // 所有模块写入同一份 raw 的正确分区。
    expect((raw['accounts'] as List).any((e) => e['id'] == acc.id), isTrue);
    expect((raw['records'] as List).any((e) => e['id'] == rec.id), isTrue);
    expect((raw['budget'] as Map)['monthly'], 888.8);
    expect((raw['ledgers'] as List).any((e) => e['name'] == '一致性账本'), isTrue);
    expect((raw['categories'] as List).any((e) => e['id'] == cat!.id), isTrue);
    expect((raw['benefits'] as List).any((e) => e['id'] == 'cons-benefit'),
        isTrue);
    expect(store.state.profile.name, '一致性昵称');

    // 读回值与写入一致。
    expect(store.account(acc.id)!.name, '一致性卡');
    expect(store.records.firstWhere((r) => r.id == rec.id).amount, 33.3);
    expect((store.state.raw['budget'] as Map)['monthly'], 888.8);
  });

  test('全模块经编码/加密/校验/解密/解析往返，所有字段无损', () {
    final rtAcc = repos.accounts.create({
      'name': '往返卡',
      'type': 'fund',
      'balance': 321,
    });
    final rtRec = repos.transactions.add({
      'type': 'income',
      'amount': 77.7,
      'accountId': rtAcc.id,
      'catId': 'salary',
      'date': '2026-07-01',
      'note': '往返流水',
    });
    repos.budgets.setMonthlyTotal(456.7);
    repos.settings.setProfileName('往返昵称');

    final encoded = encodeAndSealStateInBackground(<String, dynamic>{
      'key': testKey,
      'data': store.state.toJson(),
    });
    final decoded = decodeAndParseSealedStateInBackground(<String, dynamic>{
      'key': testKey,
      'sealed': encoded['sealed'],
      'hash': encoded['hash'],
    });
    expect(decoded['ok'], isTrue);
    final restored = decoded['state'] as IcostState;

    expect(_account(restored, rtAcc.id)!['name'], '往返卡');
    expect(_account(restored, rtAcc.id)!['balance'], 398.7,
        reason: '收入 77.7 应加到初始 321');
    expect(restored.records.firstWhere((r) => r.id == rtRec.id).note, '往返流水');
    expect(restored.records.firstWhere((r) => r.id == rtRec.id).amount, 77.7);
    expect(restored.raw['budget']['monthly'], 456.7);
    expect(restored.profile.name, '往返昵称');
  });

  test('删除账户后关联账单的到账账户引用被清理，SQLite 重载一致', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    final sqlite =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);

    // 建两个账户：记账账户、到账账户；一笔账单指向记账账户且到账到第二张卡。
    final fromAcc =
        repos.accounts.create({'name': '记账卡', 'type': 'fund', 'balance': 100});
    final toAcc =
        repos.accounts.create({'name': '到账卡', 'type': 'fund', 'balance': 0});
    final rec = repos.transactions.add({
      'type': 'expense',
      'amount': 20,
      'accountId': fromAcc.id,
      'catId': 'food',
      'date': '2026-09-09',
      'settlementAccountId': toAcc.id,
    });

    // 删除到账账户（keepRecords：账单保留，但要清掉指向它的到账账户引用）。
    final err = store.deleteAccount(toAcc.id, keepRecords: true);
    expect(err, isNull, reason: 'keepRecords 下应允许删除无直接引用的账户');
    final rawRec = store.state.raw['records'] as List;
    final target = rawRec.firstWhere((e) => e is Map && e['id'] == rec.id);
    expect((target as Map).containsKey('settlementAccountId'), isFalse,
        reason: '删除账户后账单不得残留指向已删账户的到账引用');

    // 落盘重载后：账户已删、账单仍在、引用仍被清理（无串写、无孤儿引用）。
    await sqlite.saveAsync(store.state);
    await sqlite.waitForWrites();
    final reloaded =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final result = await reloaded.loadAsync();
    expect(result.status, LoadStatus.ok, reason: '${result.error}');
    final st = result.state!;
    expect(_account(st, toAcc.id), isNull);
    expect(st.records.any((r) => r.id == rec.id), isTrue);
    final reread = st.records.firstWhere((r) => r.id == rec.id);
    expect(reread.raw.containsKey('settlementAccountId'), isFalse);
    await reloaded.waitForWrites();
  });

  test('SQLite 重载后所有模块读回一致（无串写、无丢失）', () async {
    final dbPath = '${dir.path}/youshu.db';
    final keyPath = '${dir.path}/key/icost_data.key';
    final legacy = '${dir.path}/icost_state.json';
    final sqlite =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);

    final dbAcc = repos.accounts.create({
      'name': '落库卡',
      'type': 'fund',
      'balance': 999,
    });
    final dbRec = repos.transactions.add({
      'type': 'expense',
      'amount': 15.5,
      'accountId': dbAcc.id,
      'catId': 'food',
      'date': '2026-08-08',
      'note': '落库流水',
    });
    repos.budgets.setMonthlyTotal(222.2);
    repos.settings.setProfileName('落库昵称');

    await sqlite.saveAsync(store.state);
    await sqlite.waitForWrites();

    final reloaded =
        SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
    final result = await reloaded.loadAsync();
    expect(result.status, LoadStatus.ok, reason: '${result.error}');
    final st = result.state!;
    expect(_account(st, dbAcc.id)!['name'], '落库卡');
    expect(_account(st, dbAcc.id)!['balance'], 983.5,
        reason: '支出 15.5 应从初始 999 扣减');
    expect(st.records.firstWhere((r) => r.id == dbRec.id).amount, 15.5);
    expect(st.records.firstWhere((r) => r.id == dbRec.id).note, '落库流水');
    expect(st.raw['budget']['monthly'], 222.2);
    expect(st.profile.name, '落库昵称');
    await reloaded.waitForWrites();
  });
}
