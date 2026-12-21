import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';

Map<String, dynamic> _buildRaw(int n) {
  final records = List<Map<String, dynamic>>.generate(n, (i) {
    final cat = i % 5 == 0
        ? 'food'
        : (i % 5 == 1
            ? 'transport'
            : (i % 5 == 2 ? 'shopping' : (i % 5 == 3 ? 'housing' : 'salary')));
    return <String, dynamic>{
      'id': 'bench-$i',
      'type': i % 5 == 4 ? 'income' : 'expense',
      'amount': (i % 100) + 1.5,
      'currency': 'CNY',
      'catId': cat,
      'accountId': 'acc-${i % 3}',
      'date':
          '2026-${(i % 12 + 1).toString().padLeft(2, '0')}-${(i % 28 + 1).toString().padLeft(2, '0')}T10:00',
      'note': i % 7 == 0 ? '午餐 测试 $i' : 'bench note $i',
      'ledger': '默认账本',
      'tagIds': <String>[],
      'excludeFromStats': false,
      'excludeFromBudget': false,
    };
  });
  return <String, dynamic>{
    'version': 1,
    'ledger': '默认账本',
    'modelSchemaVersion': 2,
    'records': records,
    'accounts': <dynamic>[
      <String, dynamic>{
        'id': 'acc-0',
        'name': '银行卡',
        'type': 'fund',
        'currency': 'CNY',
        'balance': 10000
      },
      <String, dynamic>{
        'id': 'acc-1',
        'name': '信用卡',
        'type': 'credit',
        'currency': 'CNY',
        'balance': -2000
      },
      <String, dynamic>{
        'id': 'acc-2',
        'name': '现金',
        'type': 'fund',
        'currency': 'CNY',
        'balance': 500
      },
    ],
    'categories': <dynamic>[
      <String, dynamic>{'id': 'food', 'name': '餐饮', 'type': 'expense'},
      <String, dynamic>{'id': 'transport', 'name': '交通', 'type': 'expense'},
      <String, dynamic>{'id': 'shopping', 'name': '购物', 'type': 'expense'},
      <String, dynamic>{'id': 'housing', 'name': '居住', 'type': 'expense'},
      <String, dynamic>{'id': 'salary', 'name': '工资', 'type': 'income'},
      <String, dynamic>{'id': 'other', 'name': '其他', 'type': 'expense'},
    ],
    'ledgers': <dynamic>[
      <String, dynamic>{'id': 'default', 'name': '默认账本'}
    ],
    'tags': <dynamic>[],
    'settings': <String, dynamic>{'currency': 'CNY'},
    'syncMeta': <String, dynamic>{'updatedAt': '2026-01-01T00:00:00.000Z'},
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final n in <int>[10000, 50000, 100000]) {
    test('大账本基准 $n 条', () async {
      final sw = Stopwatch()..start();
      void mark(String name) {
        print(
            'BENCH n=$n $name=${sw.elapsedMilliseconds}ms rss=${ProcessInfo.currentRss ~/ (1024 * 1024)}MB');
        sw.reset();
      }

      final raw = _buildRaw(n);
      mark('generate');

      final state = IcostState.fromJson(raw);
      mark('fromJson');

      final store = Store(state);
      final firstRecords = store.currentLedgerRecords();
      expect(firstRecords.length, n);
      mark('indexBuild');

      for (var i = 0; i < 20; i++) {
        // ignore: unnecessary_statements
        store.index;
      }
      mark('indexCache20');

      final monthRecs = store.recordsForMonth('2026-06');
      expect(monthRecs, isNotEmpty);
      mark('recordsForMonth');

      final spent = store.monthBudgetSpend('2026-06');
      expect(spent, greaterThan(0));
      mark('monthBudgetSpend');

      final summary = store.summaryOf(store.records);
      expect(summary.expense, greaterThan(0));
      mark('summaryAll');

      final hits = store.searchRecords('午餐');
      expect(hits, isNotEmpty);
      mark('search');

      final added = store.addRecord(<String, dynamic>{
        'type': 'expense',
        'amount': 12.5,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'acc-0',
        'date': '2026-06-15T12:00',
        'note': 'bench add',
      });
      mark('addRecord');

      final cur = store.state.records.firstWhere((r) => r.id == added.id);
      store.updateRecord(
          added.id, <String, dynamic>{...cur.raw, 'amount': 99.0});
      mark('updateRecord');

      store.deleteRecord(added.id);
      mark('deleteRecord');

      // 保存/读取往返（后台 isolate 编码 + AES-GCM）
      final dir = await Directory.systemTemp.createTemp('youshu-bench-');
      try {
        final path = '${dir.path}/state.json';
        final key = '${dir.path}/key/k.txt';
        final file = JsonStoreFile(path, keyPath: key);
        await file.saveAsync(state);
        mark('saveAsync(encrypt+write)');
        final loaded = await JsonStoreFile(path, keyPath: key).loadAsync();
        expect(loaded.status, LoadStatus.ok);
        expect(loaded.state!.records.length, n);
        mark('loadAsync(decrypt+parse)');
      } finally {
        try {
          await dir.delete(recursive: true);
        } catch (_) {}
      }
    }, timeout: const Timeout(Duration(minutes: 10)));
  }
}
