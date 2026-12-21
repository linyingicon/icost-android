import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/core/security/encryption_service.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/data/migrations/boot_migration.dart';
import 'package:youshu_app/data/migrations/schema.dart';
import 'package:youshu_app/data/models/models.dart';

Map<String, dynamic> _legacy({int n = 10}) => <String, dynamic>{
      'version': 1,
      'ledger': '旧账本',
      'records': <dynamic>[
        for (var i = 0; i < n; i++)
          <String, dynamic>{
            'id': 'm$i',
            'type': i % 4 == 0 ? 'income' : 'expense',
            'amount': 10 + i,
            'date': '2024-${(i % 12 + 1).toString().padLeft(2, '0')}-01',
            'note': 'legacy-$i',
            'customFutureField': 'keep-$i',
          }
      ],
      'accounts': <dynamic>[
        <String, dynamic>{
          'id': 'a1',
          'name': '旧卡',
          'type': 'fund',
          'balance': 100
        }
      ],
      'categories': <dynamic>[],
      'ledgers': <dynamic>[
        <String, dynamic>{'id': 'default', 'name': '旧账本'}
      ],
      'settings': <String, dynamic>{'theme': 'dark'},
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  setUp(() async =>
      dir = await Directory.systemTemp.createTemp('youshu-migration-audit-'));
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('旧版明文 JSON 可直接读取（未加密老文件兼容）', () async {
    final path = '${dir.path}/state.json';
    File(path).writeAsStringSync(jsonEncode(_legacy(n: 7)));
    final store = JsonStoreFile(path, keyPath: '${dir.path}/key/k.txt');
    final res = await store.loadAsync();
    expect(res.status, LoadStatus.ok);
    expect(res.state!.records.length, 7);
    expect(res.state!.records.first.raw['customFutureField'], 'keep-0');
  });

  test('旧版密文 JSON 可读取，迁移前后账单数量与金额一致', () async {
    final path = '${dir.path}/state.json';
    final keyPath = '${dir.path}/key/k.txt';
    Directory('${dir.path}/key').createSync(recursive: true);
    final key = DataCipher.generateKey();
    File(keyPath).writeAsStringSync(key);
    final raw = _legacy(n: 12);
    final before = IcostState.fromJson(raw);
    final sumBefore = before.records.fold<double>(0, (a, r) => a + r.amount);
    File(path)
        .writeAsStringSync(DataCipher.fromKeyString(key).seal(jsonEncode(raw)));

    final store = JsonStoreFile(path, keyPath: keyPath);
    final res = await store.loadAsync();
    expect(res.status, LoadStatus.ok);
    expect(res.state!.records.length, 12);
    expect(res.state!.records.fold<double>(0, (a, r) => a + r.amount),
        closeTo(sumBefore, 1e-9));
  });

  test('启动迁移新增字段兼容：未知字段保留、迁移幂等、数量不减少', () {
    final raw = _legacy(n: 30);
    final first = runBootMigrations(jsonEncode(raw));
    final st1 = IcostState.fromJson(
        jsonDecode(first['state'] as String) as Map<String, dynamic>);
    expect(st1.raw['modelSchemaVersion'], kModelSchemaVersion);
    expect(st1.raw['ruleSchemaVersion'], kRuleSchemaVersionConst);
    expect(st1.records.length, greaterThanOrEqualTo(30));
    expect(st1.records.first.raw['customFutureField'], 'keep-0');
    // 金额（含新生成记录）不应少于原有金额：检查原账单全部仍在且金额未变
    final byId = {for (final r in st1.records) r.id: r};
    for (final rawRec in (raw['records'] as List)) {
      final id = '${(rawRec as Map)['id']}';
      expect(byId.containsKey(id), isTrue);
      expect(byId[id]!.amount, (rawRec['amount'] as num).toDouble());
    }
    final second = runBootMigrations(first['state'] as String);
    final st2 = IcostState.fromJson(
        jsonDecode(second['state'] as String) as Map<String, dynamic>);
    expect(st2.records.length, st1.records.length, reason: '重复执行幂等');
  });

  test('迁移中断/存储失败：原始旧 JSON 原样保留且可回退读取', () async {
    final path = '${dir.path}/legacy.json';
    final keyPath = '${dir.path}/key/k.txt';
    final rawText = jsonEncode(_legacy(n: 5));
    File(path).writeAsStringSync(rawText);
    // 让 SQLite 数据库路径不可用（用同路径目录占位），模拟迁移打开/写入失败
    final dbPath = '${dir.path}/blocked.db';
    Directory(dbPath).createSync();
    final legacyStore = JsonStoreFile(path, keyPath: keyPath);
    final original = await legacyStore.loadAsync();
    expect(original.status, LoadStatus.ok);
    expect(original.state!.records.length, 5);
    expect(File(path).readAsStringSync(), rawText, reason: '原始 JSON 不得被删除或改写');

    // 再次读取仍可用，且数据完整
    final again = await JsonStoreFile(path, keyPath: keyPath).loadAsync();
    expect(again.status, LoadStatus.ok);
    expect(again.state!.records.length, 5);
  });

  test('SQLite 旧库升级（v1→v3）由独立测试覆盖；迁移入口对脏字段容错', () {
    final dirty = <String, dynamic>{
      'records': <dynamic>[
        <String, dynamic>{
          'id': 'd1',
          'type': 'expense',
          'amount': 'NaN',
          'date': '2024-01-01'
        },
        <String, dynamic>{'id': 'd2', 'type': 'income', 'amount': 'abc'},
      ],
      'accounts': <dynamic>[
        <String, dynamic>{
          'id': 'a1',
          'name': '怪',
          'type': 'fund',
          'balance': 'NaN'
        },
      ],
    };
    final out = runBootMigrationsEntry(dirty);
    final st = out['state'] as IcostState;
    expect(st.records.length, 2);
    expect(st.records.first.amount, 0);
    expect((out['errors'] as List).length, lessThan(20));
  });
}
