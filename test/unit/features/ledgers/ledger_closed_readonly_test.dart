import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Store _store() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c.store!;
}

Map<String, dynamic> insertRaw(Store s, Map<String, dynamic> extra) {
  final row = <String, dynamic>{
    'id': 'lc_${DateTime.now().microsecondsSinceEpoch}',
    'type': 'expense',
    'amount': 100.0,
    'currency': 'CNY',
    'catId': 'food',
    'accountId': 'cmb',
    'date': '2026-11-01T12:00',
    'tagIds': <String>[],
    'ledger': s.state.ledger,
    ...extra,
  };
  (s.state.raw['records'] as List).insert(0, row);
  return row;
}

Map<String, dynamic> rawById(Store s, String id) =>
    (s.state.raw['records'] as List).cast<Map<String, dynamic>>().firstWhere(
          (m) => '${m['id']}' == id,
          orElse: () => throw StateError('no record $id'),
        );

void closeLedger(Store s, String name) {
  for (final l in s.state.ledgers) {
    if (l.name == name) l.raw['closed'] = true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('封账判断：空名视为当前账本，未知账本不封账', () {
    final s = _store();
    final cur = s.state.ledger;
    closeLedger(s, cur);
    expect(s.ledgerIsClosed(''), isTrue);
    expect(s.ledgerIsClosed(cur), isTrue);
    expect(s.ledgerIsClosed('不存在的账本'), isFalse);
  });

  test('封账账本只读：不能编辑、删除其中的账单', () {
    final s = _store();
    closeLedger(s, s.state.ledger);
    final row = insertRaw(s, {'note': '封账内账单'});
    final id = '${row['id']}';

    expect(s.updateRecord(id, {'note': '改一下'}), isNull, reason: '封账账本内账单不可编辑');
    expect(s.deleteRecord(id), isFalse, reason: '封账账本内账单不可删除');
    expect(s.state.records.any((r) => r.id == id), isTrue);
  });

  test('未封账账本可正常编辑、删除', () {
    final s = _store();
    final row = insertRaw(s, {'note': '正常账单'});
    final id = '${row['id']}';
    expect(s.updateRecord(id, {'note': '改好了'}), isNotNull);
    expect(rawById(s, id)['note'], '改好了');
    expect(s.deleteRecord(id), isTrue);
    expect(s.state.records.any((r) => r.id == id), isFalse);
  });

  test('封账账本只读：到期的延迟到账不自动入账，余额不变', () {
    final s = _store();
    final acc = s.account('cmb')!;
    final before = s.accTotalBase(acc);
    final row = insertRaw(s, {
      'refundStatus': 'pending',
      'refundExpectedAt': '2026-12-01',
    });
    closeLedger(s, s.state.ledger);

    final n = s.runAutoArrivals(at: DateTime(2026, 12, 8));
    expect(n, 0, reason: '封账账本的待到账记录不应自动入账');
    expect(rawById(s, '${row['id']}')['refunded'], isNot(true));
    expect(s.accTotalBase(acc), closeTo(before, 0.01));
  });
}
