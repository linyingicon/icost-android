import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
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

  num rcBal() => store.accTotalIn(store.account('rc')!, 'CNY');

  /// 构造一条 pending 的 RC 积分记录
  Record _seedPending({num points = 100, String postDate = '2026-12-20'}) {
    final raw = <String, dynamic>{
      'id': 'rc_dup_rec',
      'type': 'expense',
      'amount': 500,
      'currency': 'HKD',
      'catId': 'food',
      'accountId': 'pulse',
      'note': '重复入账测试',
      'date': '2026-11-27T19:00',
      'rcAccountId': 'rc',
      'rcPoints': points,
      'rcPostDate': postDate,
      'rcStatus': 'pending',
      'rcSubCurrency': 'CNY',
      'tagIds': <String>[],
      'ledger': store.state.ledger,
    };
    (store.state.raw['records'] as List).insert(0, raw);
    return Record(raw);
  }

  Record _byId(String id) => store.state.records.firstWhere((r) => r.id == id);

  test('手动到账一部分后自动到期：只加剩余，不重复入账', () {
    _seedPending(points: 100);
    final before = rcBal();

    // 手动到账 40（余额 +40）
    expect(store.postRcPointsNow('rc_dup_rec', points: 40), isTrue);
    expect(rcBal(), closeTo(before + 40, 1e-9));
    var r = _byId('rc_dup_rec');
    expect(r.rcStatus, 'pending');
    expect(r.rcArrivedPoints, closeTo(40, 1e-9));

    // 自动到账应只加剩余 60，而不是全额 100
    final posted = store.postPendingRcPoints(at: DateTime(2026, 12, 21));
    expect(posted, 1);
    expect(rcBal(), closeTo(before + 100, 1e-9), reason: '总共只应到账 100，不能重复加');
    r = _byId('rc_dup_rec');
    expect(r.rcStatus, 'posted');
    expect(r.rcArrivedPoints, closeTo(100, 1e-9));
    expect(r.rcPostLogs.length, 2, reason: '手动 + 自动各一条明细');
  });

  test('已全额手动到账后自动到期：不再重复加余额', () {
    _seedPending(points: 100);
    final before = rcBal();
    expect(store.postRcPointsNow('rc_dup_rec', points: 100), isTrue);
    expect(_byId('rc_dup_rec').rcStatus, 'posted');

    // 自动到期时该记录已 posted，不会被扫描到
    store.postPendingRcPoints(at: DateTime(2026, 12, 21));
    expect(rcBal(), closeTo(before + 100, 1e-9));
  });

  test('历史重复数据：规则同步自动核销多入账积分（幂等）', () {
    // 模拟旧 bug 留下的痕迹：手动到账 40 + 自动全额 100 都加进了余额，
    // rcArrivedPoints 被覆盖成 100，明细合计 140。
    final raw = <String, dynamic>{
      'id': 'rc_dup_hist',
      'type': 'expense',
      'amount': 500,
      'currency': 'HKD',
      'catId': 'food',
      'accountId': 'pulse',
      'note': '历史重复',
      'date': '2026-11-27T19:00',
      'rcAccountId': 'rc',
      'rcPoints': 100,
      'rcPostDate': '2026-12-20',
      'rcStatus': 'posted',
      'rcArrivedPoints': 100,
      'rcPostedAt': '2026-12-05T10:00',
      'rcPostLogs': [
        {'at': '2026-12-01T10:00', 'points': 40},
        {'at': '2026-12-05T10:00', 'points': 100},
      ],
      'rcSubCurrency': 'CNY',
      'tagIds': <String>[],
      'ledger': store.state.ledger,
    };
    (store.state.raw['records'] as List).insert(0, raw);
    // 余额里被重复加了 40（应为 +100，实际 +140）
    store.account('rc')!.subs.firstWhere((s) => s.code == 'CNY').balance += 40;
    final before = rcBal();

    final changed = store.normalizeRulesToCurrent();
    expect(changed, isTrue, reason: '应检测到重复并修正');
    // 扣回多入账的 40
    expect(rcBal(), closeTo(before - 40, 1e-9));

    final r = _byId('rc_dup_hist');
    // 明细合计回到 rcArrivedPoints（100）
    final sum = r.rcPostLogs
        .fold<num>(0, (a, l) => a + (num.tryParse('${l['points'] ?? 0}') ?? 0));
    expect(sum, closeTo(r.rcArrivedPoints, 1e-9), reason: '守恒且有核销留痕');

    // 再同步一次不应重复扣
    final before2 = rcBal();
    store.normalizeRulesToCurrent();
    expect(rcBal(), closeTo(before2, 1e-9), reason: '幂等');
  });

  test('正常分批到账不被误判为重复', () {
    _seedPending(points: 100);
    store.postRcPointsNow('rc_dup_rec', points: 40);
    store.postRcPointsNow('rc_dup_rec', points: 60);
    final r = _byId('rc_dup_rec');
    expect(r.rcArrivedPoints, closeTo(100, 1e-9));
    final before = rcBal();
    store.normalizeRulesToCurrent();
    expect(rcBal(), closeTo(before, 1e-9), reason: '明细守恒不应扣减');
  });
}
