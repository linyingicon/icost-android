import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:youshu_app/core/isolate/isolate_manager.dart';
import 'package:youshu_app/core/security/encryption_service.dart';
import 'package:youshu_app/data/migrations/boot_migration.dart';
import 'package:youshu_app/data/models/models.dart';

/// 任务 02：大账本压力测试（启动链路）。
///
/// 既有 `test/performance/large_ledger_benchmark_test.dart` 覆盖 1/5/10 万条
/// 的内存索引与统计基准；本文件补齐启动链路缺口：5 万条账本的
/// 编码→加密→校验→解密→解析、后台迁移入口，以及失败/超时不得回退主线程。

Map<String, dynamic> _bigRaw(int n) => <String, dynamic>{
      'version': 1,
      'ledger': '默认账本',
      'modelSchemaVersion': 2,
      'records': <dynamic>[
        for (var i = 0; i < n; i++)
          <String, dynamic>{
            'id': 'stress-$i',
            'type': i % 5 == 4 ? 'income' : 'expense',
            'amount': (i % 100) + 0.5,
            'currency': 'CNY',
            'catId': i % 2 == 0 ? 'food' : 'salary',
            'accountId': 'acc-${i % 3}',
            'date': '2026-06-${(i % 28 + 1).toString().padLeft(2, '0')}T10:00',
            'note': '压力测试 $i',
            'ledger': '默认账本',
          }
      ],
      'accounts': <dynamic>[
        <String, dynamic>{
          'id': 'acc-0',
          'name': '银行卡',
          'type': 'fund',
          'currency': 'CNY',
          'balance': 10000
        }
      ],
      'categories': <dynamic>[
        <String, dynamic>{'id': 'food', 'name': '餐饮', 'type': 'expense'},
        <String, dynamic>{'id': 'salary', 'name': '工资', 'type': 'income'},
      ],
      'ledgers': <dynamic>[
        <String, dynamic>{'id': 'default', 'name': '默认账本'}
      ],
      'settings': <String, dynamic>{'currency': 'CNY'},
      'syncMeta': <String, dynamic>{'updatedAt': '2026-01-01T00:00:00.000Z'},
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const n = 50000;
  late String key;
  late Map<String, dynamic> raw;

  setUp(() {
    key = base64Encode(List<int>.generate(32, (i) => i + 7));
    raw = _bigRaw(n);
  });

  test('5 万条账本：后台编码/加密/校验/解密/解析往返一致且无异常', () {
    final sw = Stopwatch()..start();
    final sealedOut = encodeAndSealStateInBackground(<String, dynamic>{
      'key': key,
      'data': raw,
    });
    expect(sealedOut['sealed'], isA<String>());
    expect(DataCipher.isSealed(sealedOut['sealed'] as String), isTrue);

    final parsed = decodeAndParseSealedStateInBackground(<String, dynamic>{
      'key': key,
      'sealed': sealedOut['sealed'],
      'hash': sealedOut['hash'],
    });
    expect(parsed['ok'], isTrue, reason: '大账本解密校验必须成功');
    final st = parsed['state'] as IcostState?;
    expect(st, isNotNull);
    expect(st!.records.length, n);
    expect(st.records.first.id, 'stress-0');
    expect(st.records.last.id, 'stress-${n - 1}');
    expect(st.records.any((r) => r.note.contains('压力测试')), isTrue);
    expect(sw.elapsedMilliseconds, lessThan(60000), reason: '5 万条后台链路不应退化到分钟级');

    // 坏哈希/坏密文必须失败，且不得回吐半解析数据。
    final bad = decodeAndParseSealedStateInBackground(<String, dynamic>{
      'key': key,
      'sealed': sealedOut['sealed'],
      'hash': 'deadbeef',
    });
    expect(bad['ok'], isFalse);
    expect(bad['state'], isNull);
  });

  test('5 万条账本：后台迁移入口保持条数与业务字段，标记按最新规则写入', () {
    final sw = Stopwatch()..start();
    final result = runBootMigrationsEntry(<String, dynamic>{
      ...raw,
      'records': raw['records'],
    });
    final migrated = result['state'];
    expect(migrated, isA<IcostState>());
    final st = migrated as IcostState;
    expect(st.records.length, n);
    expect(st.raw['ruleSchemaVersion'], isNotNull);
    expect(st.records.last.id, 'stress-${n - 1}');
    final errs = result['errors'];
    expect(errs == null || (errs is List && errs.isEmpty), isTrue,
        reason: '压力数据不应触发迁移错误:$errs');
    expect(sw.elapsedMilliseconds, lessThan(60000), reason: '后台迁移不应退化到分钟级');
  });

  test('大账本解析/迁移均在后台，失败或超时不回退主 isolate', () {
    final controller = File('lib/app/app_controller.dart').readAsStringSync();
    final db =
        File('lib/core/database/database_manager.dart').readAsStringSync();
    final migrate =
        File('lib/data/migrations/boot_migration.dart').readAsStringSync();
    final isolate =
        File('lib/core/isolate/isolate_manager.dart').readAsStringSync();

    // 启动解析与迁移都经 compute 派发到后台 isolate。
    expect(db, contains('compute(parseIcostStateText, plain)'));
    expect(controller,
        contains('compute<Map<String, dynamic>, Map<String, dynamic>>('));
    expect(controller, contains('runBootMigrationsEntry'));
    expect(migrate, contains('runBootMigrationsEntry'));

    // 后台失败/超时只保留原始数据，不得在主 isolate 再跑一次同步解析/迁移。
    final start =
        controller.indexOf('Future<void> _applyBootMigrationsInBackground');
    final body = controller.substring(start, start + 2400);
    expect(body, contains('catch (_)'));
    expect(body, contains('return;'));
    expect(
      body.contains('runBootMigrations('),
      isFalse,
      reason: '后台迁移失败后禁止在主 isolate 同步重跑',
    );
    expect(
      body.contains('IcostState.fromJson'),
      isFalse,
      reason: '后台迁移失败后禁止主线程再解析整份大账本',
    );

    // 后台解析有超时保护，isolate 管理器有集中入口。
    expect(db, contains('Duration(seconds: 30)'));
    expect(isolate,
        contains('Map<String, dynamic> decodeAndParseSealedStateInBackground'));
  });

  test('大账本写入前RSS有上界，不因压力数据产生倍数级内存膨胀', () {
    final before = ProcessInfo.currentRss;
    final state = IcostState.fromJson(raw);
    expect(state.records.length, n);
    final after = ProcessInfo.currentRss;
    final growthMb = (after - before) / 1024 / 1024;
    expect(growthMb, lessThan(600),
        reason: '5 万条账本内存增长应可控，实测 ${growthMb.toStringAsFixed(1)}MB');
  });
}
