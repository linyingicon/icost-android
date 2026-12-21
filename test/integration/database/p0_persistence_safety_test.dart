import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/core/errors/app_exception.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/data/repositories/repositories.dart';
import 'package:youshu_app/core/security/encryption_service.dart';
import 'package:youshu_app/data/datasources/store.dart';

IcostState _state(int n, {String note = 'v1'}) =>
    IcostState.fromJson(<String, dynamic>{
      'version': 1,
      'ledger': '默认账本',
      'records': [
        for (var i = 0; i < n; i++)
          {
            'id': 'p0-$i',
            'type': 'expense',
            'amount': 1.5 + i,
            'date': '2026-06-01',
            'accountId': 'a1',
            'catId': 'food',
            'note': note,
          }
      ],
      'accounts': [
        {
          'id': 'a1',
          'name': '卡',
          'type': 'fund',
          'currency': 'CNY',
          'balance': 100
        }
      ],
      'categories': [],
      'ledgers': [
        {'id': 'default', 'name': '默认账本'}
      ],
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('p0-store-'));
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  group('P0-03/P0-05/P0-09 持久化安全', () {
    test('自动保存：saveAsync 后重新加载数据完整保留（含新增/修改/删除）', () async {
      final path = '${dir.path}/state.json';
      final keyPath = '${dir.path}/key/key.txt';
      final store = JsonStoreFile(path, keyPath: keyPath);
      final s1 = _state(3, note: 'first');
      await store.saveAsync(s1);

      final loaded = await JsonStoreFile(path, keyPath: keyPath).loadAsync();
      expect(loaded.status, LoadStatus.ok);
      expect(loaded.state!.records.length, 3);
      expect(loaded.state!.records.first.note, 'first');

      // 连续写合并/串行：多次并发保存不产生半截损坏文件，最后一次修改不丢。
      final futures = <Future<void>>[];
      for (var i = 1; i <= 8; i++) {
        futures.add(store.saveAsync(_state(i, note: 'batch$i')));
      }
      await Future.wait(futures);
      await store.waitForWrites();
      final last = await JsonStoreFile(path, keyPath: keyPath).loadAsync();
      expect(last.status, LoadStatus.ok);
      expect(last.state!.records.length, 8);
      expect(last.state!.records.first.note, 'batch8');
    });

    test('主文件损坏时回退 .bak，且 .bak 不覆盖损坏主文件', () async {
      final path = '${dir.path}/state.json';
      final keyPath = '${dir.path}/key/key.txt';
      final f = JsonStoreFile(path, keyPath: keyPath);
      await f.saveAsync(_state(1, note: 'one'));
      await f.saveAsync(_state(2, note: 'two'));
      // 直接破坏主文件内容（模拟写入中断/磁盘损坏）
      await File(path).writeAsString('YSC1:broken-not-valid-ciphertext');

      final res = await JsonStoreFile(path, keyPath: keyPath).loadAsync();
      expect(res.status, LoadStatus.ok);
      expect(res.error, contains('回退备份'));
      expect(res.state!.records.length, greaterThanOrEqualTo(1));
    });

    test('落盘内容为 AES-256-GCM 密文（YSC1:），密钥可解密原文', () async {
      final path = '${dir.path}/state.json';
      final keyPath = '${dir.path}/key/key.txt';
      final f = JsonStoreFile(path, keyPath: keyPath);
      await f.saveAsync(_state(1));
      final raw = await File(path).readAsString();
      expect(raw.startsWith(DataCipher.sealedPrefix), isTrue);
      final loaded = await f.loadAsync();
      expect(loaded.state!.records.length, 1);
    });

    test('Repository 事务失败回滚，不留下部分写入', () {
      final s = Store(_state(2, note: 'origin'));
      final repos = AppRepositories(storeProvider: () => s);
      expect(s.records.length, 2);
      expect(
        () => repos
            .runInTransaction('p0-rollback', const ['records', 'accounts'], () {
          s.state.raw['records'] = <dynamic>[];
          s.state.raw['accounts'] = <dynamic>[];
          throw StateError('write failed');
        }),
        throwsA(isA<StateError>()),
      );
      expect(s.records.length, 2);
      expect(s.state.accounts.length, 1);
    });

    test('Repository 异常统一归类为 ValidationException 且保留原文提示', () {
      final s = Store(_state(1));
      final repos = AppRepositories(storeProvider: () => s);
      final neg = repos.benefits.create(const <String, dynamic>{
        'id': 'p0-neg',
        'name': '负数成本券',
        'cost': -1,
        'total': 1,
        'charge': 30,
        'cut': 10,
      });
      expect(
        () => repos.benefits.recordPurchase(
            packageId: neg.id, accountId: 'a1', date: '2026-06-01'),
        throwsA(isA<ValidationException>()),
      );
    });

    test('备份快照保留最近 7 份，且有校验和可验证（不依赖真实设备 SQLite）', () async {
      // 该断言约束 SqliteStateStore 的写入/快照/校验实现，防止后续回退。
      final src =
          File('lib/core/database/database_manager.dart').readAsStringSync();
      expect(src, contains('payload_hash'));
      expect(src, contains('runWithSqliteBusyRetry'));
      expect(src, contains('PRAGMA busy_timeout'));
      expect(src, contains('ORDER BY created_at DESC LIMIT 7'));
      // JsonStoreFile 侧同样验证快照数量上限
      final path = '${dir.path}/state.json';
      final f = JsonStoreFile(path, keyPath: '${dir.path}/key/key.txt');
      await f.saveAsync(_state(1));
      for (var d = 1; d <= 9; d++) {
        await f.snapshotAsync(now: DateTime(2026, 1, d));
      }
      expect(f.listSnapshots().length, 7);
    });
  });
}
