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

  /// 构造一条已到账的 RC 积分记录（模拟截图那笔 295.60 分）
  Map<String, dynamic> _seedPostedRc(
      {String id = 'rc_edit', num arrived = 295.6, String sub = 'CNY'}) {
    final raw = <String, dynamic>{
      'id': id,
      'type': 'expense',
      'amount': 4915,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'pulse',
      'note': '核对平台到账积分',
      'date': '2026-12-04T21:53',
      'rcAccountId': 'rc',
      'rcPoints': 295.6,
      'rcArrivedPoints': arrived,
      'rcPostDate': '2026-12-31',
      'rcPostedAt': '2026-12-20T10:00',
      'rcStatus': 'posted',
      'rcSubCurrency': sub,
      'rcPostLogs': [
        {'at': '2026-12-20T10:00', 'points': arrived}
      ],
      'tagIds': <String>[],
      'ledger': store.state.ledger,
    };
    (store.state.raw['records'] as List).insert(0, raw);
    return raw;
  }

  num _rcBalance() => store.account('rc')!.balance;

  test('改已到账积分：调高时积分账户余额同步增加差额', () {
    _seedPostedRc(arrived: 295.6);
    final before = _rcBalance();

    final ok = store.setRcArrivedPoints('rc_edit', 300.0);
    expect(ok, isTrue);

    final r = store.state.records.firstWhere((x) => x.id == 'rc_edit');
    expect(r.rcArrivedPoints, closeTo(300.0, 1e-9));
    expect(_rcBalance(), closeTo(before + 4.4, 1e-9));
    // 订单本金不变
    expect(r.amount, closeTo(4915, 1e-9));
    expect(r.accountId, 'pulse');
  });

  test('改已到账积分：调低时积分账户余额同步减少差额（可比到帐多扣回）', () {
    _seedPostedRc(arrived: 295.6);
    final before = _rcBalance();

    expect(store.setRcArrivedPoints('rc_edit', 280.0), isTrue);

    final r = store.state.records.firstWhere((x) => x.id == 'rc_edit');
    expect(r.rcArrivedPoints, closeTo(280.0, 1e-9));
    expect(_rcBalance(), closeTo(before - 15.6, 1e-9));
  });

  test('改已到账积分：追加一条更正明细，合计仍等于已到账积分', () {
    _seedPostedRc(arrived: 295.6);

    expect(store.setRcArrivedPoints('rc_edit', 300.0), isTrue);

    final r = store.state.records.firstWhere((x) => x.id == 'rc_edit');
    expect(r.rcPostLogs.length, 2);
    final adjust = r.rcPostLogs.last;
    expect(adjust['adjust'], isTrue);
    expect(adjust['points'], closeTo(4.4, 1e-9));
    expect(adjust['to'], closeTo(300.0, 1e-9));
    final sum = r.rcPostLogs
        .fold<num>(0, (s, l) => s + (num.tryParse('${l['points'] ?? 0}') ?? 0));
    expect(sum, closeTo(r.rcArrivedPoints, 1e-9));
  });

  test('改已到账积分：负数差值的更正明细为负，合计仍守恒', () {
    _seedPostedRc(arrived: 295.6);

    expect(store.setRcArrivedPoints('rc_edit', 280.0), isTrue);

    final r = store.state.records.firstWhere((x) => x.id == 'rc_edit');
    expect(r.rcPostLogs.last['points'], closeTo(-15.6, 1e-9));
    final sum = r.rcPostLogs
        .fold<num>(0, (s, l) => s + (num.tryParse('${l['points'] ?? 0}') ?? 0));
    expect(sum, closeTo(280.0, 1e-9));
  });

  test('改已到账积分：无变化时不新增明细也不动余额', () {
    _seedPostedRc(arrived: 295.6);
    final before = _rcBalance();

    expect(store.setRcArrivedPoints('rc_edit', 295.6), isTrue);

    final r = store.state.records.firstWhere((x) => x.id == 'rc_edit');
    expect(r.rcPostLogs.length, 1);
    expect(_rcBalance(), closeTo(before, 1e-9));
  });

  test('改已到账积分：待到账记录也可以修改累计到账积分', () {
    store = Store(IcostState.fromJson(_fixture()));
    final raw = <String, dynamic>{
      'id': 'rc_pending',
      'type': 'expense',
      'amount': 400,
      'currency': 'HKD',
      'catId': 'food',
      'accountId': 'pulse',
      'note': '待到账',
      'date': '2026-12-06T12:00',
      'rcAccountId': 'rc',
      'rcPoints': 100,
      'rcStatus': 'pending',
      'rcSubCurrency': 'CNY',
      'tagIds': <String>[],
      'ledger': store.state.ledger,
    };
    (store.state.raw['records'] as List).insert(0, raw);
    final before = _rcBalance();

    expect(store.setRcArrivedPoints('rc_pending', 90), isTrue);
    final r = store.state.records.firstWhere((x) => x.id == 'rc_pending');
    expect(r.rcArrivedPoints, closeTo(90, 1e-9));
    expect(r.rcStatus, 'pending');
    expect(_rcBalance(), closeTo(before + 90, 1e-9));
  });

  test('改已到账积分：改少后自动退回待到账', () {
    _seedPostedRc(arrived: 295.6);
    final before = _rcBalance();

    expect(store.setRcArrivedPoints('rc_edit', 200), isTrue);

    final r = store.state.records.firstWhere((x) => x.id == 'rc_edit');
    expect(r.rcArrivedPoints, closeTo(200, 1e-9));
    expect(r.rcStatus, 'pending');
    expect(r.raw['rcPostedAt'], isNull);
    expect(_rcBalance(), closeTo(before - 95.6, 1e-9));
    // 回到待到账列表，不再出现在已到账历史里
    expect(store.pendingRcPoints().any((x) => x.id == 'rc_edit'), isTrue);
    expect(store.completedArrivals().any((x) => x.id == 'rc_edit'), isFalse);
  });

  test('改已到账积分为 0：清空明细、保留预计积分账单并退回待到账', () {
    _seedPostedRc(arrived: 295.6);
    // 先同步生成展示用的积分入账账单
    expect(store.setRcArrivedPoints('rc_edit', 295.6), isTrue);
    expect(
        store.state.records
            .where((x) => '${x.raw['rcCreditOf'] ?? ''}' == 'rc_edit')
            .length,
        1);
    final before = _rcBalance();

    expect(store.setRcArrivedPoints('rc_edit', 0), isTrue);

    final r = store.state.records.firstWhere((x) => x.id == 'rc_edit');
    expect(r.rcArrivedPoints, closeTo(0, 1e-9));
    expect(r.rcStatus, 'pending');
    expect(r.rcPostLogs, isEmpty);
    final credits = store.state.records
        .where((x) => '${x.raw['rcCreditOf'] ?? ''}' == 'rc_edit')
        .toList();
    expect(credits.length, 1);
    expect(credits.first.raw['rcPendingRecord'], isTrue);
    expect(credits.first.amount, closeTo(295.6, 1e-9));
    expect(_rcBalance(), closeTo(before - 295.6, 1e-9));
  });

  test('改已到账积分：负数目标值被拒绝', () {
    _seedPostedRc(arrived: 295.6);
    expect(store.setRcArrivedPoints('rc_edit', -1), isFalse);
  });
}
