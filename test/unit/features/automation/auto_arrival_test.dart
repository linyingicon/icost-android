import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/models.dart';

AppController _controller() {
  final d = jsonDecode(File('test/fixtures/state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Map<String, dynamic> rawById(IcostState st, String id) =>
    (st.raw['records'] as List).cast<Map<String, dynamic>>().firstWhere(
          (m) => '${m['id']}' == id,
          orElse: () => throw StateError('no record $id'),
        );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('到期勾选自动入账：四种到账类型按原金额入账且只入一次', () {
    final c = _controller();
    final s = c.store!;
    final ledger = s.state.ledger;
    final today = DateTime(2026, 12, 8);
    final past = '2026-12-01'; // 已到期

    var seq = 0;
    Map<String, dynamic> addRaw(Map<String, dynamic> extra) {
      final row = <String, dynamic>{
        'id': 'auto_arrival_${seq++}',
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

    // 1) 退款：标记待退款 + 到期 + 勾选自动
    final refund = addRaw({
      'note': '自动退款',
      'refundStatus': 'pending',
      'refundExpectedAt': past,
      'autoArrive': true,
    });
    // 2) 报销：标记待报销 + 到期 + 勾选自动
    final claim = addRaw({
      'note': '自动报销',
      'claimStatus': 'pending',
      'claimExpectedAt': past,
      'claimAccountId': 'cmb',
      'autoArrive': true,
    });
    // 3) 转账在途：到期 + 勾选自动
    final transfer = addRaw({
      'type': 'transfer',
      'note': '自动转账',
      'amount': 200,
      'toAccountId': 'hsbc',
      'toCurrency': 'HKD',
      'toAmount': 200,
      'pendingTransfer': true,
      'transferExpectedAt': past,
      'excludeFromStats': true,
      'excludeFromBudget': true,
      'autoArrive': true,
    });
    // 4) 收支延迟到账：到期 + 勾选自动
    final settlement = addRaw({
      'type': 'income',
      'note': '自动入账收入',
      'amount': 150,
      'pendingSettlement': true,
      'settlementExpectedAt': past,
      'settlementAccountId': 'cmb',
      'settlementArrivedAmount': 0,
      'autoArrive': true,
    });

    final n = s.runAutoArrivals(at: today);
    expect(n, 4, reason: '四笔到期自动入账应全部处理');

    // 退款：已标记已退款、待到账清除、生成退款收入
    expect(rawById(s.state, refund['id'] as String)['refunded'], true);
    expect(rawById(s.state, refund['id'] as String)['refundStatus'], '');
    expect(
        s.state.records.any((r) =>
            r.type == 'income' &&
            r.note.contains('自动退款') &&
            r.raw['linkId'] == refund['id']),
        true,
        reason: '应生成一笔退款收入');

    // 报销：已完成、生成报销收入
    expect(rawById(s.state, claim['id'] as String)['claimStatus'], 'done');
    expect(
        s.state.records.any((r) =>
            r.type == 'income' &&
            r.note.contains('自动报销') &&
            r.raw['linkId'] == claim['id']),
        true,
        reason: '应生成一笔报销收入');

    // 转账：待到账清除、已全额到账
    final tRaw = rawById(s.state, transfer['id'] as String);
    expect(tRaw['pendingTransfer'], false);
    expect(tRaw['transferArrivedAt'] != null, true);

    // 收支：待到账清除、金额全额计入
    final stRaw = rawById(s.state, settlement['id'] as String);
    expect(stRaw['pendingSettlement'], false);
    expect(stRaw['settlementArrivedAmount'], 150);

    // 四笔的 autoArrive 标记都应清除，避免重复
    for (final row in [refund, claim, transfer, settlement]) {
      expect(rawById(s.state, row['id'] as String).containsKey('autoArrive'),
          false,
          reason: '${row['note']} 的自动标记应清除');
    }

    // 再跑一次不应重复入账
    final n2 = s.runAutoArrivals(at: today);
    expect(n2, 0, reason: '已入账的记录不应重复处理');
    final incomeCount = s.state.records
        .where((r) =>
            r.raw['linkId'] == refund['id'] || r.raw['linkId'] == claim['id'])
        .length;
    expect(incomeCount, 2, reason: '退款/报销收入各只有一笔');
  });

  test('未到期不自动入账；到期但曾无 autoArrive 标记的也自动入账', () {
    final c = _controller();
    final s = c.store!;
    final ledger = s.state.ledger;
    final today = DateTime(2026, 12, 8);

    Map<String, dynamic> addRaw(Map<String, dynamic> extra) {
      final row = <String, dynamic>{
        'id': 'aa_${extra['note']}',
        'type': 'expense',
        'amount': 100.0,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'cmb',
        'date': '2026-11-01T12:00',
        'tagIds': <String>[],
        'ledger': ledger,
        ...extra,
      };
      (s.state.raw['records'] as List).insert(0, row);
      return row;
    }

    // 未来到期 + 勾选自动
    addRaw({
      'note': 'future',
      'refundStatus': 'pending',
      'refundExpectedAt': '2026-12-20',
      'autoArrive': true,
    });
    // 已到期、老数据没有 autoArrive 标记（新规则：只要设了到期日就自动入账）
    addRaw({
      'note': 'no_flag',
      'refundStatus': 'pending',
      'refundExpectedAt': '2026-12-01',
    });

    final n = s.runAutoArrivals(at: today);
    expect(n, 1, reason: '到期的应自动入账，未到期的不入账');
    expect(rawById(s.state, 'aa_future')['refundStatus'], 'pending');
    expect(rawById(s.state, 'aa_no_flag')['refunded'], true);
  });
}
