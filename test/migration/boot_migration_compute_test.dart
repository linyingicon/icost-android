import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/migrations/boot_migration.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/migrations/schema.dart';

/// 验证 runBootMigrations 能通过 compute 跨 isolate 执行——
/// 生产代码 _applyBootMigrationsInBackground 正是这么调用的。
/// 若顶层函数/参数/返回值不满足 isolate 序列化要求，这里会直接失败。
void main() {
  test('后台迁移函数可经 compute 在独立 isolate 执行', () async {
    final state = <String, dynamic>{
      'accounts': [
        {
          'id': 'rc',
          'type': 'rc',
          'name': '汇丰 Rewards',
          'icon': '',
          'balance': 0,
          'currency': 'HKD',
        }
      ],
      'records': <dynamic>[],
      'categories': <dynamic>[],
    };
    final raw = jsonEncode(state);
    final result = await compute<String, Map<String, dynamic>>(
      runBootMigrations,
      raw,
    ).timeout(const Duration(seconds: 15));

    expect(result.containsKey('state'), isTrue);
    final decoded =
        jsonDecode(result['state'] as String) as Map<String, dynamic>;
    final out = IcostState.fromJson(decoded);
    // 验证迁移确实在 isolate 里跑过：RC 账户旧名被更名
    expect(out.accounts.first.name, 'Reward+');
    expect(out.raw['ruleSchemaVersion'], kRuleSchemaVersionConst);
  });
}
