import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Store _store() => Store(IcostState.fromJson(
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>));

/// 造一份大账单量的数据，用于观察统计口径的计算耗时。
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('性能：账单量增大时，统计口径仍能快速完成', () {
    // 这里不设绝对耗时阈值（CI 机器差异大），而是验证：
    // 1) 走索引后不需要为每次访问重建全量 Record 列表；
    // 2) 结果正确 —— 金额与账单量对得上。
    final s = _bigStore(2000);

    final sw = Stopwatch()..start();
    final recs = s.currentLedgerRecords();
    final spent = s.monthBudgetSpend('2026-01');
    final pending = s.pendingParentIds();
    sw.stop();

    expect(recs.length, greaterThan(2000));
    // 2026-01 的账单：i % 12 == 0 → i = 0, 12, 24, ...
    // 金额：10 + (i % 90)。港币按汇率折算到本位币（人民币），
    // 与 App 内其它页面的统计口径一致。
    // 数据里 i % 3 == 0 为收入、其余为支出；i % 12 == 0 一定落在收入侧，
    // 所以本月支出为 0、收入才是这批数据的合计。
    final rate = s.rateOf('HKD') / s.rateOf(s.baseCurrency());
    var expectedExpense = 0.0;
    var expectedIncome = 0.0;
    for (var i = 0; i < 2000; i++) {
      if (i % 12 != 0) continue;
      final v = (10 + (i % 90)) * rate;
      if (i % 3 == 0) {
        expectedIncome += v;
      } else {
        expectedExpense += v;
      }
    }
    expect(spent, closeTo(expectedExpense, 0.01));
    expect(s.summaryOf(s.recordsForMonth('2026-01')).income,
        closeTo(expectedIncome, 0.01));
    expect(pending, isEmpty);
  });

  test('性能：重复访问账单列表复用同一份索引', () {
    final s = _bigStore(1000);
    final first = s.index;
    var sameCount = 0;
    for (var i = 0; i < 50; i++) {
      if (identical(s.index, first)) sameCount++;
    }
    // 50 次访问全部命中缓存（数据没变）
    expect(sameCount, 50);
  });

  test('性能：按账户取账单走索引分组，不再全表过滤', () {
    final s = _bigStore(1500);
    final pulse = s.index.accountRecords('pulse');
    expect(pulse.length, greaterThan(1500));
    // 分组结果与直接过滤一致
    final direct = s.index.records.where((r) => r.accountId == 'pulse').length;
    expect(pulse.length, direct);
  });
}
