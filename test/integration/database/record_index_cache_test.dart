import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Store _store() => Store(IcostState.fromJson(
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('索引缓存：编辑账单后能读到新金额，不返回旧快照', () {
    final s = _store();
    final r = s.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-01T10:00',
    });
    expect(s.index.byId[r.id]!.amount, closeTo(100, 1e-9));

    final cur = s.state.records.firstWhere((x) => x.id == r.id);
    s.updateRecord(r.id, {...cur.raw, 'amount': 250});
    // 缓存必须已经感知到替换（不能返回编辑前的旧 Record）
    expect(s.index.byId[r.id]!.amount, closeTo(250, 1e-9));
  });

  test('索引缓存：改日期后月份分组跟着更新', () {
    final s = _store();
    final r = s.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-01T10:00',
    });
    expect(s.index.monthRecords('2026-12').any((x) => x.id == r.id), isTrue);

    final cur = s.state.records.firstWhere((x) => x.id == r.id);
    s.updateRecord(r.id, {...cur.raw, 'date': '2026-11-05T10:00'});
    // 换月后旧月份分组里不应再有它
    expect(s.index.monthRecords('2026-12').any((x) => x.id == r.id), isFalse);
    expect(s.index.monthRecords('2026-11').any((x) => x.id == r.id), isTrue);
  });

  test('索引缓存：切换账本后当前账本分组跟着变化', () {
    final s = _store();
    final r = s.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-01T10:00',
    });
    expect(s.currentLedgerRecords().any((x) => x.id == r.id), isTrue);

    s.state.raw['ledger'] = '另一个账本';
    expect(s.currentLedgerRecords().any((x) => x.id == r.id), isFalse);
  });

  test('索引缓存：待到账状态就地翻转后统计口径立刻生效', () {
    final s = _store();
    final main = s.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-01T10:00',
      'pendingSettlement': true,
      // 待到账必须给出预计到账日期，否则不会标记为延迟到账
      'settlementExpectedAt': '2026-12-05',
    });
    // 从属账单由 App 内部生成（addRecord 不接受 companionOf），这里直接构造
    final extraRaw = <String, dynamic>{
      'id': 'companion-extra-1',
      'type': 'expense',
      'amount': 8.8,
      'currency': 'HKD',
      'catId': 'food',
      'accountId': 'pulse',
      'date': '2026-12-01T10:01',
      'ledger': s.state.ledger,
      'excludeFromStats': false,
      'excludeFromBudget': false,
      'companionOf': main.id,
    };
    (s.state.raw['records'] as List).add(extraRaw);

    // 主单待到账时，从属账单不计入统计
    expect(s.pendingParentIds().contains(main.id), isTrue);
    expect(s.statRecords([Record(extraRaw)]).isEmpty, isTrue);

    // 主单通过正式到账入口就地翻转状态（不改列表结构），统计口径要立刻跟上
    final ok = s.confirmSettlementArrival(main.id, amount: 100);
    expect(ok, isTrue);
    expect(s.pendingParentIds().contains(main.id), isFalse);
    expect(s.statRecords([Record(extraRaw)]).length, 1);
  });

  test('索引缓存：RC 积分重算后按账户分组跟着更新', () {
    final s = _store();
    final r = s.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-01T10:00',
    });
    // 先建立一次缓存
    expect(s.index.records.any((x) => x.id == r.id), isTrue);
    // 直接改 rcAccountId（模拟重算改归属）并经正式失效入口，分组必须刷新
    r.raw['rcAccountId'] = 'rc-test-group';
    s.markRecordsChanged();
    expect(s.index.rcAccountRecords('rc-test-group').any((x) => x.id == r.id),
        isTrue);
  });

  test('索引缓存：删除账单后索引同步移除', () {
    final s = _store();
    final r = s.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'HKD',
      'accountId': 'pulse',
      'catId': 'food',
      'date': '2026-12-01T10:00',
    });
    expect(s.index.byId.containsKey(r.id), isTrue);
    s.deleteRecord(r.id);
    expect(s.index.byId.containsKey(r.id), isFalse);
    expect(s.index.records.any((x) => x.id == r.id), isFalse);
  });

  test('索引缓存：多次访问复用同一份索引对象，不重复重建', () {
    final s = _store();
    final a = s.index;
    final b = s.index;
    expect(identical(a, b), isTrue);
  });
}
