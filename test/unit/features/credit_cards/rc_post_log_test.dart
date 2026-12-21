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

  /// 直接构造一条 pending 的 RC 积分记录（绕过 addRecord 的积分规则重算）
  Record _seedPendingRc({num points = 100}) {
    final raw = <String, dynamic>{
      'id': 'rc_test_rec',
      'type': 'expense',
      'amount': 500,
      'currency': 'HKD',
      'catId': 'food',
      'accountId': 'pulse',
      'note': 'RC积分测试',
      'date': '2026-11-27T19:00',
      'rcAccountId': 'rc',
      'rcPoints': points,
      'rcPostDate': '2026-12-20',
      'rcStatus': 'pending',
      'rcSubCurrency': 'HKD',
      'tagIds': <String>[],
      'ledger': store.state.ledger,
    };
    (store.state.raw['records'] as List).insert(0, raw);
    return Record(raw);
  }

  test('RC积分手动到账：产生一条到账明细', () {
    _seedPendingRc(points: 100);
    expect(store.pendingRcPoints().length, 1);

    expect(store.postRcPointsNow('rc_test_rec'), isTrue);

    final updated =
        store.state.records.firstWhere((r) => r.id == 'rc_test_rec');
    expect(updated.rcStatus, 'posted');
    expect(updated.rcPostLogs.length, 1);
    expect(updated.rcPostLogs.first['points'], closeTo(100, 1e-9));
    expect('${updated.rcPostLogs.first['at']}'.isNotEmpty, isTrue);
  });

  test('RC积分分批到账：产生多条明细', () {
    _seedPendingRc(points: 100);
    expect(store.postRcPointsNow('rc_test_rec', points: 40), isTrue);

    var updated = store.state.records.firstWhere((r) => r.id == 'rc_test_rec');
    expect(updated.rcPostLogs.length, 1);
    expect(updated.rcPostLogs.first['points'], closeTo(40, 1e-9));
    expect(updated.rcStatus, 'pending', reason: '未全额到账仍为 pending');

    expect(store.postRcPointsNow('rc_test_rec', points: 60), isTrue);
    updated = store.state.records.firstWhere((r) => r.id == 'rc_test_rec');
    expect(updated.rcPostLogs.length, 2);
    expect(updated.rcPostLogs[1]['points'], closeTo(60, 1e-9));
    expect(updated.rcStatus, 'posted');
  });

  test('RC积分自动到期入账：也产生到账明细', () {
    _seedPendingRc(points: 80);
    final posted = store.postPendingRcPoints(at: DateTime(2026, 12, 21));
    expect(posted, 1);
    final updated =
        store.state.records.firstWhere((r) => r.id == 'rc_test_rec');
    expect(updated.rcPostLogs.length, 1);
    expect(updated.rcPostLogs.first['points'], closeTo(80, 1e-9));
  });

  test('老数据：已入账但没有明细，规则同步后补一条到账明细', () {
    // 模拟截图里那种账单：rcStatus=posted，rcPoints>0，但完全没有 rcPostLogs
    final raw = <String, dynamic>{
      'id': 'rc_legacy_posted',
      'type': 'expense',
      'amount': 4915,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'pulse',
      'note': '美团百惠',
      'date': '2026-12-04T21:53',
      'rcAccountId': 'rc',
      'rcPoints': 295.6,
      'rcArrivedPoints': 295.6,
      'rcPostDate': '2026-12-31',
      'rcStatus': 'posted',
      'rcSubCurrency': 'CNY',
      'tagIds': <String>[],
      'ledger': store.state.ledger,
    };
    (store.state.raw['records'] as List).insert(0, raw);
    expect(Record(raw).rcPostLogs.isEmpty, isTrue);

    final changed = store.normalizeRulesToCurrent();
    expect(changed, isTrue);

    final updated =
        store.state.records.firstWhere((r) => r.id == 'rc_legacy_posted');
    expect(updated.rcPostLogs.length, 1);
    expect(updated.rcPostLogs.first['points'], closeTo(295.6, 1e-9));
    // 补齐的明细时间是入账/预计日，而非空字符串
    expect('${updated.rcPostLogs.first['at']}'.isNotEmpty, isTrue);
    // 幂等：第二次不再改动
    expect(store.normalizeRulesToCurrent(), isFalse);
  });
}
