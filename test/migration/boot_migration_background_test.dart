import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/migrations/boot_migration.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/migrations/schema.dart';

Map<String, dynamic> _fixture() =>
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>;

/// 构造一份「真实老数据」形态：数千笔账单，其中大量带 RC pending 字段，
/// 并放一批目前生效的周期规则，覆盖迁移里最重的几条路径。
Map<String, dynamic> _heavyOldState({int records = 2000}) {
  final d = _fixture();
  final recs = (d['records'] as List).cast<Map<String, dynamic>>().toList();
  final base = recs.isEmpty ? <String, dynamic>{} : recs.first;
  for (var i = 0; i < records; i++) {
    final raw = <String, dynamic>{...base};
    raw['id'] = 'bulk_$i';
    raw['amount'] = 100 + (i % 900);
    raw['accountId'] = i.isEven ? 'pulse' : 'hsbc';
    raw['date'] = '2026-1${i % 9 + 1}-${i % 28 + 1}T12:00';
    // 约 1/3 账单带 RC pending，模拟真实积分流水
    if (i % 3 == 0) {
      raw['rcAccountId'] = 'rc';
      raw['rcPoints'] = 1 + (i % 4);
      raw['rcStatus'] = 'pending';
      raw['rcPostDate'] = '2026-12-20';
      raw['rcSubCurrency'] = i.isEven ? 'HKD' : 'CNY';
    } else {
      raw.remove('rcAccountId');
      raw.remove('rcPoints');
      raw.remove('rcStatus');
    }
    recs.add(raw);
  }
  d['records'] = recs;
  d['periodic'] = <dynamic>[
    {
      'id': 'per_1',
      'name': '月租',
      'amount': 5000,
      'type': 'expense',
      'accountId': 'pulse',
      'catId': 'housing',
      'cycle': 'monthly',
      'day': 1,
      'nextDate': '2024-01-01',
      'ledger': '默认账本',
    }
  ];
  return d;
}

void main() {
  test('后台迁移能处理数千笔老数据，不丢数据且迁移标记落位', () {
    final raw = jsonEncode(_heavyOldState());
    final result = runBootMigrations(raw);

    expect(result.containsKey('state'), isTrue);
    final decoded =
        jsonDecode(result['state'] as String) as Map<dynamic, dynamic>;
    final out = IcostState.fromJson(
        Map<String, dynamic>.from(decoded.map((k, v) => MapEntry('$k', v))));
    // 原始账单不丢（到期补记只会增加，不会删除）
    expect(out.records.length, greaterThanOrEqualTo(2000));
    // 迁移标记正确落位，保证幂等——这是「每次启动重跑 O(n²)」恶性循环的终止条件
    expect(out.raw['ruleSchemaVersion'], kRuleSchemaVersionConst);
    expect(out.raw['brandIconSchemaVersion'], 2);
  });

  test('后台迁移对同一份数据幂等：第二次不再新增账单', () {
    final raw = jsonEncode(_heavyOldState(records: 300));
    final first = runBootMigrations(raw);
    final second = runBootMigrations(first['state'] as String);
    final a = IcostState.fromJson(
        jsonDecode(first['state'] as String) as Map<String, dynamic>);
    final b = IcostState.fromJson(
        jsonDecode(second['state'] as String) as Map<String, dynamic>);
    expect(b.records.length, a.records.length, reason: '迁移标记已落位，第二次不应再补记或重建账单');
  });

  test('后台迁移对空数据幂等且安全', () {
    final result = runBootMigrations(jsonEncode(<String, dynamic>{}));
    expect(result.containsKey('state'), isTrue);
    expect(jsonDecode(result['state'] as String) is Map, isTrue);
  });
}
