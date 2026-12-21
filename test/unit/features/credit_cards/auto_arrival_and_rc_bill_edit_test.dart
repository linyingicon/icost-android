import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Map<String, dynamic> _fixture() =>
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>;

AppController _controller() {
  final c = AppController();
  c.replaceState(IcostState.fromJson(_fixture()));
  return c;
}

Map<String, dynamic> _rawById(IcostState st, String id) =>
    (st.raw['records'] as List).cast<Map<String, dynamic>>().firstWhere(
          (m) => '${m['id']}' == id,
          orElse: () => throw StateError('no record $id'),
        );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('到期自动入账：四种类型不勾选 autoArrive 也按原金额自动入账', () {
    final s = _controller().store!;
    final ledger = s.state.ledger;
    final today = DateTime(2026, 12, 8);
    final past = '2026-12-01';
    var seq = 0;

    Map<String, dynamic> add(Map<String, dynamic> extra) {
      final row = <String, dynamic>{
        'id': 'auto_nonflag_${seq++}',
        'type': 'expense',
        'amount': 100.0,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'cmb',
        'note': '',
        'date': '2026-11-01T12:00',
        'photo': null,
        'fee': 0,
        'discount': 0,
        'tagIds': <String>[],
        'ledger': ledger,
        'excludeFromStats': false,
        'excludeFromBudget': false,
        ...extra,
      };
      (s.state.raw['records'] as List).insert(0, row);
      return row;
    }

    final refund = add({
      'note': '自动退款无标记',
      'refundStatus': 'pending',
      'refundExpectedAt': past,
    });
    final claim = add({
      'note': '自动报销无标记',
      'claimStatus': 'pending',
      'claimExpectedAt': past,
      'claimAccountId': 'cmb',
    });
    final transfer = add({
      'type': 'transfer',
      'note': '自动转账无标记',
      'amount': 200,
      'toAccountId': 'hsbc',
      'toCurrency': 'HKD',
      'toAmount': 200,
      'pendingTransfer': true,
      'transferExpectedAt': past,
      'excludeFromStats': true,
      'excludeFromBudget': true,
    });
    final settlement = add({
      'type': 'income',
      'note': '自动入账收入无标记',
      'amount': 150,
      'pendingSettlement': true,
      'settlementExpectedAt': past,
      'settlementAccountId': 'cmb',
      'settlementArrivedAmount': 0,
    });

    final n = s.runAutoArrivals(at: today);
    expect(n, 4, reason: '四种到期的延迟到账应全部自动入账，无需勾选开关');

    expect(_rawById(s.state, refund['id'] as String)['refunded'], true);
    expect(_rawById(s.state, claim['id'] as String)['claimStatus'], 'done');
    expect(
        _rawById(s.state, transfer['id'] as String)['pendingTransfer'], false);
    expect(_rawById(s.state, settlement['id'] as String)['pendingSettlement'],
        false);

    // 再跑一次不重复
    expect(s.runAutoArrivals(at: today), 0);
  });

  test('RC 积分不被延迟自动到账逻辑处理（RC 一律手动）', () {
    final s = _controller().store!;
    final ledger = s.state.ledger;
    (s.state.raw['records'] as List).insert(0, <String, dynamic>{
      'id': 'rc_manual_auto',
      'type': 'expense',
      'amount': 100,
      'currency': 'HKD',
      'catId': 'food',
      'accountId': 'pulse',
      'note': '港币消费积分',
      'date': '2026-11-01T12:00',
      'rcAccountId': 'rc',
      'rcPoints': 100,
      'rcStatus': 'pending',
      'rcSubCurrency': 'HKD',
      'tagIds': <String>[],
      'ledger': ledger,
    });
    final n = s.runAutoArrivals(at: DateTime(2026, 12, 8));
    expect(n, 0, reason: 'RC 积分不应被 runAutoArrivals 自动入账');
    expect(_rawById(s.state, 'rc_manual_auto')['rcStatus'], 'pending');
  });

  test('RC 积分账单删除语义：已到账积分全部退回未到账', () {
    final s = _controller().store!;
    (s.state.raw['records'] as List).insert(0, <String, dynamic>{
      'id': 'rc_del_src',
      'type': 'expense',
      'amount': 500,
      'currency': 'HKD',
      'catId': 'food',
      'accountId': 'pulse',
      'note': '删除后退回',
      'date': '2026-11-27T19:00',
      'rcAccountId': 'rc',
      'rcPoints': 300,
      'rcStatus': 'posted',
      'rcArrivedPoints': 300,
      'rcSubCurrency': 'HKD',
      'rcPostLogs': [
        {'at': '2026-12-01T10:00', 'points': 300},
      ],
      'tagIds': <String>[],
      'ledger': s.state.ledger,
    });
    s.relinkLegacyRcCreditRecords();

    final src = s.state.records.firstWhere((r) => r.id == 'rc_del_src');
    // 删除等价：把已到账积分归零
    expect(s.setRcArrivedPoints(src.id, 0), isTrue);
    final after = s.state.records.firstWhere((r) => r.id == 'rc_del_src');
    expect(after.rcArrivedPoints, closeTo(0, 1e-9));
    expect(after.rcStatus, 'pending');
    // 差额 300 回到未到账待到账列表
    final pending =
        s.pendingRcPoints().where((r) => r.id == 'rc_del_src').toList();
    expect(pending, isNotEmpty);
    expect(pending.first.rcPostPoints - pending.first.rcArrivedPoints,
        closeTo(300, 1e-9));
  });
}
