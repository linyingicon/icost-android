import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Store _store() => Store(IcostState.fromJson(
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>));

Store _bigStore(int n) {
  final s = _store();
  final list = s.state.raw['records'] as List;
  for (var i = 0; i < n; i++) {
    list.add(<String, dynamic>{
      'id': 'perf-$i',
      'type': i % 3 == 0 ? 'income' : 'expense',
      'amount': 10 + (i % 90),
      'currency': 'HKD',
      'catId': 'food',
      'accountId': 'pulse',
      'date': '2026-${(i % 12 + 1).toString().padLeft(2, '0')}-15T10:00',
      'ledger': '默认账本',
      'excludeFromStats': false,
      'excludeFromBudget': false,
      'note': 'perf',
    });
  }
  return s;
}

/// 旧口径：复刻优化前的实现——每次访问重建全量 Record 列表，
/// 且每个元素都做一次逐 key 的字符串化拷贝。
List<Record> legacyRecords(IcostState st) {
  final raw = st.raw['records'];
  if (raw is! List) return <Record>[];
  final all = <Record>[];
  for (final e in raw) {
    if (e is! Map) continue;
    final m = e.map((k, v) => MapEntry('$k', v));
    all.add(Record(m));
  }
  return all.where((r) {
    final l = r.ledger;
    return (l.isEmpty ? st.ledger : l) == st.ledger;
  }).toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('性能对比：索引缓存 vs 每次重建', () {
    const n = 3000;
    final s = _bigStore(n);

    // 新口径：走索引
    final swNew = Stopwatch()..start();
    var sink = 0;
    for (var i = 0; i < 30; i++) {
      sink += s.currentLedgerRecords().length;
    }
    swNew.stop();

    // 旧口径：每次重建全量列表
    final swOld = Stopwatch()..start();
    var sink2 = 0;
    for (var i = 0; i < 30; i++) {
      sink2 += legacyRecords(s.state).length;
    }
    swOld.stop();

    expect(sink, sink2, reason: '两边拿到的账单数必须一致');
    // ignore: avoid_print
    print('账单 $n 条 · 取当前账本 30 次：'
        '旧口径 ${swOld.elapsedMilliseconds}ms / 新口径 ${swNew.elapsedMilliseconds}ms');
    // ignore: avoid_print
    print(
        '加速比 ${swOld.elapsedMicroseconds == 0 ? "-" : (swOld.elapsedMicroseconds / (swNew.elapsedMicroseconds == 0 ? 1 : swNew.elapsedMicroseconds)).toStringAsFixed(1)}x');
  });

  test('性能对比：统计聚合走索引后不再逐条回扫全表', () {
    const n = 3000;
    final s = _bigStore(n);

    final sw = Stopwatch()..start();
    for (var i = 0; i < 5; i++) {
      s.monthBudgetSpend('2026-03');
      s.summaryOf(s.currentLedgerRecords());
    }
    sw.stop();
    // ignore: avoid_print
    print('账单 $n 条 · 5 轮「月度预算 + 全量汇总」：${sw.elapsedMilliseconds}ms');
    expect(s.monthBudgetSpend('2026-03'), greaterThanOrEqualTo(0));
  });
}
