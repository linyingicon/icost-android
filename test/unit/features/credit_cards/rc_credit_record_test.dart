import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Map<String, dynamic> _fixture() =>
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  late Store store;

  setUp(() {
    store = Store(IcostState.fromJson(_fixture()));
  });

  /// 直接构造一条 pending 的 RC 积分消费（绕过 addRecord 的积分规则重算）
  Record _seedPendingRc({String id = 'rc_rec', num points = 100}) {
    final raw = <String, dynamic>{
      'id': id,
      'type': 'expense',
      'amount': 4915,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'pulse',
      'note': '美团百惠',
      'date': '2026-11-27T19:00',
      'rcAccountId': 'rc',
      'rcPoints': points,
      'rcPostDate': '2026-12-20',
      'rcStatus': 'pending',
      'rcSubCurrency': 'CNY',
      'tagIds': <String>[],
      'ledger': store.state.ledger,
    };
    (store.state.raw['records'] as List).insert(0, raw);
    return Record(raw);
  }

  Record? _creditFor(String srcId) {
    for (final r in store.state.records) {
      if (r.raw['rcCreditRecord'] == true &&
          '${r.raw['rcCreditOf'] ?? ''}' == srcId) {
        return r;
      }
    }
    return null;
  }

  num _rcBalance() => store.account('rc')!.balance;

  test('到期入账：生成一条挂 RC 账户的积分账单', () {
    _seedPendingRc(points: 100);
    final before = _rcBalance();

    expect(store.postPendingRcPoints(at: DateTime(2026, 12, 21)), 1);

    final r = _creditFor('rc_rec');
    expect(r, isNotNull);
    expect(r!.type, 'income');
    expect(r.accountId, 'rc');
    expect(r.amount, closeTo(100, 1e-9));
    expect(r.raw['noBalance'], isTrue);
    expect(r.excludeFromStats, isTrue);
    expect(r.excludeFromBudget, isTrue);
    expect(store.isSystemRecord(r), isTrue);
    // 余额只加了一次（积分账单 noBalance 不重复加）
    expect(_rcBalance(), closeTo(before + 100, 1e-9));
  });

  test('分批到账：外面流水显示已入账积分，随到账累进', () {
    _seedPendingRc(points: 100);
    expect(store.postRcPointsNow('rc_rec', points: 40), isTrue);
    var r = _creditFor('rc_rec');
    expect(r, isNotNull);
    // 登记入账后外面要能看到已到账的部分（40），未入账的 60 从「预计到账」查看
    expect(r!.amount, closeTo(40, 1e-9));
    expect(r.raw['rcPendingRecord'], isFalse);
    expect(r.note, 'RC 积分入账');

    expect(store.postRcPointsNow('rc_rec', points: 60), isTrue);
    r = _creditFor('rc_rec');
    expect(r!.amount, closeTo(100, 1e-9));
    expect(
        store.state.records
            .where((x) =>
                x.raw['rcCreditRecord'] == true &&
                '${x.raw['rcCreditOf'] ?? ''}' == 'rc_rec')
            .length,
        1);
  });

  test('改已到账积分：外面流水显示改后已入账的积分', () {
    _seedPendingRc(points: 100);
    store.postPendingRcPoints(at: DateTime(2026, 12, 21));
    expect(_creditFor('rc_rec')!.amount, closeTo(100, 1e-9));

    // 全额入账改成 90：仍显示已到账的 90，剩余 10 回到待到账明细
    expect(store.setRcArrivedPoints('rc_rec', 90), isTrue);
    expect(_creditFor('rc_rec')!.amount, closeTo(90, 1e-9));
    expect(_creditFor('rc_rec')!.raw['rcPendingRecord'], isFalse);
  });

  test('改已到账积分为 0：保留预计积分账单、余额扣回并恢复待到账', () {
    _seedPendingRc(points: 100);
    final before = _rcBalance();
    store.postPendingRcPoints(at: DateTime(2026, 12, 21));
    expect(_creditFor('rc_rec'), isNotNull);

    expect(store.setRcArrivedPoints('rc_rec', 0), isTrue);

    final credit = _creditFor('rc_rec');
    expect(credit, isNotNull);
    expect(credit!.raw['rcPendingRecord'], isTrue);
    expect(credit.amount, closeTo(100, 1e-9));
    final r = store.state.records.firstWhere((x) => x.id == 'rc_rec');
    expect(r.rcArrivedPoints, closeTo(0, 1e-9));
    expect(r.rcStatus, 'pending');
    expect(_rcBalance(), closeTo(before, 1e-9));
    expect(store.pendingRcPoints().any((x) => x.id == 'rc_rec'), isTrue);
  });

  test('历史补齐：已入账消费补生成积分账单，且幂等', () {
    // 模拟老数据：已入账但没有任何 RC 账单
    final raw = <String, dynamic>{
      'id': 'rc_legacy',
      'type': 'expense',
      'amount': 4915,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'pulse',
      'note': '历史消费',
      'date': '2026-11-01T19:00',
      'rcAccountId': 'rc',
      'rcPoints': 295.6,
      'rcArrivedPoints': 295.6,
      'rcPostDate': '2026-11-20',
      'rcPostedAt': '2026-11-20T10:00',
      'rcStatus': 'posted',
      'rcSubCurrency': 'CNY',
      'tagIds': <String>[],
      'ledger': store.state.ledger,
    };
    (store.state.raw['records'] as List).insert(0, raw);
    expect(_creditFor('rc_legacy'), isNull);

    expect(store.normalizeRulesToCurrent(), isTrue);
    final r = _creditFor('rc_legacy');
    expect(r, isNotNull);
    expect(r!.amount, closeTo(295.6, 1e-9));
    expect('${r.date}', '2026-11-20T10:00');
    // 幂等
    expect(store.normalizeRulesToCurrent(), isFalse);
  });

  test('旧版 RC 积分账单缺 rcCreditOf：迁移重建关联后可正常修改积分', () {
    // 模拟旧版本数据：一条源消费 + 一条旧的 RC 积分展示账单（缺 rcCreditOf）
    final raw = <String, dynamic>{
      'id': 'rc_oldlink',
      'type': 'expense',
      'amount': 4915,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'pulse',
      'note': '历史消费',
      'date': '2026-11-01T19:00',
      'rcAccountId': 'rc',
      'rcPoints': 295.6,
      'rcArrivedPoints': 295.6,
      'rcPostDate': '2026-11-20',
      'rcPostedAt': '2026-11-20T10:00',
      'rcStatus': 'posted',
      'rcSubCurrency': 'CNY',
      'tagIds': <String>[],
      'ledger': store.state.ledger,
    };
    (store.state.raw['records'] as List).insert(0, raw);
    // 旧 RC 展示账单：没有 rcCreditOf，详情页「修改积分」会提示找不到源单
    (store.state.raw['records'] as List).insert(0, <String, dynamic>{
      'id': 'rc_old_credit',
      'type': 'income',
      'amount': 295.6,
      'currency': 'CNY',
      'catId': 'rc',
      'accountId': 'rc',
      'note': 'RC 积分入账',
      'date': '2026-11-20T10:00',
      'excludeFromStats': true,
      'excludeFromBudget': true,
      'noBalance': true,
      'rcCreditRecord': true,
      // 关键：缺 rcCreditOf
    });

    // 迁移前：RC 账单确实缺关联
    final before =
        store.state.records.firstWhere((r) => r.id == 'rc_old_credit');
    expect('${before.raw['rcCreditOf'] ?? ''}', isEmpty);

    // 迁移：清掉旧孤立账单并从源单重建带关联的 RC 账单
    expect(store.relinkLegacyRcCreditRecords(), isTrue);
    final credits = store.state.records
        .where((r) => r.raw['rcCreditRecord'] == true)
        .toList();
    expect(credits.length, 1);
    expect('${credits.first.raw['rcCreditOf'] ?? ''}', 'rc_oldlink');
    expect(credits.first.amount, closeTo(295.6, 1e-9));

    // 迁移后：能按源单 id 正常修改积分（详情页「修改积分」走的正是这条路径）
    expect(store.setRcArrivedPoints('rc_oldlink', 300.0), isTrue);
    final src = store.state.records.firstWhere((r) => r.id == 'rc_oldlink');
    expect(src.rcArrivedPoints, closeTo(300.0, 1e-9));
    final afterCredit =
        store.state.records.firstWhere((r) => r.raw['rcCreditRecord'] == true);
    expect(afterCredit.amount, closeTo(300.0, 1e-9));

    // 幂等
    expect(store.relinkLegacyRcCreditRecords(), isFalse);
  });

  test('删除原消费：级联删除积分账单，且积分余额已扣回', () {
    _seedPendingRc(points: 100);
    final before = _rcBalance();
    store.postPendingRcPoints(at: DateTime(2026, 12, 21));
    expect(_creditFor('rc_rec'), isNotNull);
    expect(_rcBalance(), closeTo(before + 100, 1e-9));

    store.deleteRecord('rc_rec');

    expect(_creditFor('rc_rec'), isNull);
    expect(_rcBalance(), closeTo(before, 1e-9));
  });

  test('积分账单不计入收支统计', () {
    _seedPendingRc(points: 100);
    store.postPendingRcPoints(at: DateTime(2026, 12, 21));
    final creditId = _creditFor('rc_rec')!.id;

    final statIds = store
        .statRecords(store.currentLedgerRecords())
        .map((r) => r.id)
        .toSet();
    expect(statIds.contains(creditId), isFalse);
  });

  test('无 RC 资格的普通消费不会生成积分账单', () {
    final raw = <String, dynamic>{
      'id': 'normal_expense',
      'type': 'expense',
      'amount': 100,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'pulse', // 信用卡 pulse 但有 rcAccountId 才生成
      'note': '普通消费',
      'date': '2026-11-27T19:00',
      'tagIds': <String>[],
      'ledger': store.state.ledger,
    };
    (store.state.raw['records'] as List).insert(0, raw);
    store.normalizeRulesToCurrent();
    expect(_creditFor('normal_expense'), isNull);
  });

  test('批量迁移：多条展示账单按源单更新，失效的批量删除且幂等', () {
    // 3 条已入账 RC 消费，走批量索引路径生成 / 更新展示账单
    for (var i = 1; i <= 3; i++) {
      (store.state.raw['records'] as List).insert(0, <String, dynamic>{
        'id': 'rc_batch_$i',
        'type': 'expense',
        'amount': 4915,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'pulse',
        'note': '消费 $i',
        'date': '2026-11-0${i}T19:00',
        'rcAccountId': 'rc',
        'rcPoints': 100.0 * i,
        'rcArrivedPoints': 100.0 * i,
        'rcPostedAt': '2026-11-20T10:00',
        'rcStatus': 'posted',
        'rcSubCurrency': 'CNY',
        'tagIds': <String>[],
        'ledger': store.state.ledger,
      });
    }
    expect(store.normalizeRulesToCurrent(), isTrue);
    for (var i = 1; i <= 3; i++) {
      final c = _creditFor('rc_batch_$i');
      expect(c, isNotNull, reason: 'rc_batch_$i 应生成展示账单');
      expect(c!.amount, closeTo(100.0 * i, 1e-9));
      expect(c.raw['rcCreditOf'], 'rc_batch_$i');
    }
    // 每条源单只保留一条展示账单（索引 putIfAbsent 的幂等语义）
    expect(
        store.state.records
            .where((r) => r.raw['rcCreditRecord'] == true)
            .length,
        3);
    expect(store.normalizeRulesToCurrent(), isFalse);

    // 让中间一条失效：批量索引应只删它的展示账单，其余两条保留
    final list = store.state.raw['records'] as List;
    final idx =
        list.indexWhere((e) => e is Map && '${e['id']}' == 'rc_batch_2');
    (list[idx] as Map).remove('rcAccountId');
    store.markRecordsChanged();
    expect(store.normalizeRulesToCurrent(), isTrue);
    expect(_creditFor('rc_batch_2'), isNull);
    expect(_creditFor('rc_batch_1'), isNotNull);
    expect(_creditFor('rc_batch_3'), isNotNull);
  });
}
