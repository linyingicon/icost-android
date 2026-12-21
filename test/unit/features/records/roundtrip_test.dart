import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';

void expectDeepEqual(dynamic a, dynamic b, {String path = r'$'}) {
  if (a is Map && b is Map) {
    expect(a.keys.toSet(), b.keys.toSet(), reason: '$path 键不一致');
    for (final k in a.keys) {
      expectDeepEqual(a[k], b[k], path: '$path.$k');
    }
    return;
  }
  if (a is List && b is List) {
    expect(a.length, b.length, reason: '$path 长度不一致');
    for (var i = 0; i < a.length; i++) {
      expectDeepEqual(a[i], b[i], path: '$path[$i]');
    }
    return;
  }
  if (a is num && b is num) {
    expect(a == b, isTrue, reason: '$path 数值不一致: $a vs $b');
    return;
  }
  expect(a, b, reason: '$path 不一致');
}

void main() {
  test('真实导出 JSON 解析后再序列化，字段零丢失', () {
    final text = File('test/fixtures/state.json').readAsStringSync();
    final original = jsonDecode(text) as Map<String, dynamic>;
    final state = IcostState.fromJson(original);
    final roundTripped =
        jsonDecode(jsonEncode(state.toJson())) as Map<String, dynamic>;
    expectDeepEqual(roundTripped, original);
  });

  test('账本 / 记录的读取口径正确', () {
    final state = IcostState.fromJson(
        jsonDecode(File('test/fixtures/state.json').readAsStringSync())
            as Map<String, dynamic>);
    expect(state.ledger, '默认账本');
    expect(state.records.length, 16);
    expect(state.accounts.length, 10);
    expect(state.settings.baseCurrency, 'CNY');
    expect(state.categoryBudget['food'], 3000);
    expect(state.ledgers.where((l) => l.closed).length, 1);
  });
}
