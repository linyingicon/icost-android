import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/migrations/boot_migration.dart';
import 'package:youshu_app/data/models/models.dart';

Map<String, dynamic> _fixture() =>
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>;

/// 构造升级前旧语义下的「延迟到账支出」原始记录：当初记账时未扣余额。
Map<String, dynamic> _legacyExpense(
  String id,
  double amount, {
  String accountId = 'alipay',
  String currency = 'CNY',
  String expectedAt = '2026-12-20',
  double? arrived,
  List? batches,
}) =>
    {
      'id': id,
      'type': 'expense',
      'amount': amount,
      'currency': currency,
      'catId': 'food',
      'accountId': accountId,
      'date': '2026-11-27T19:00',
      'pendingSettlement': true,
      'settlementExpectedAt': expectedAt,
      'settlementAccountId': accountId,
      if (arrived != null) 'settlementArrivedAmount': arrived,
      if (batches != null) 'arrivalBatches': batches,
    };

void main() {
  test('迁移一次性补扣历史遗留待到账支出到原卡，且幂等', () {
    final d = _fixture();
    (d['records'] as List).add(_legacyExpense('legacy_e1', 100));
    final s = Store(IcostState.fromJson(d));
    final before = s.account('alipay')!.subs.first.balance;

    expect(s.backfillLegacySettlementDebits(), 1);
    expect(s.account('alipay')!.subs.first.balance, closeTo(before - 100, 1e-9));
    final raw = s.records.firstWhere((r) => r.id == 'legacy_e1').raw;
    expect(raw['settlementDebited'], isTrue);
    expect(raw['pendingSettlement'], isTrue, reason: '补扣不应改变待到账状态');
    expect(raw['amount'], 100, reason: '原金额保持不变');

    // 重复执行不重复扣
    expect(s.backfillLegacySettlementDebits(), 0);
    expect(s.account('alipay')!.subs.first.balance, closeTo(before - 100, 1e-9));
  });

  test('部分到账的旧支出只补扣未到账差额，不重复扣已到账部分', () {
    final d = _fixture();
    (d['records'] as List).add(_legacyExpense('legacy_partial', 200, arrived: 80));
    final s = Store(IcostState.fromJson(d));
    final before = s.account('alipay')!.subs.first.balance;

    expect(s.backfillLegacySettlementDebits(), 1);
    expect(s.account('alipay')!.subs.first.balance, closeTo(before - 120, 1e-9));

    // 后续登记剩余到账：支出到账只确认留痕，不再扣款
    expect(s.confirmSettlementArrival('legacy_partial', amount: 120), isTrue);
    expect(s.account('alipay')!.subs.first.balance, closeTo(before - 120, 1e-9));
  });

  test('分批到账明细的旧支出按汇总已到账额补扣差额', () {
    final d = _fixture();
    (d['records'] as List).add(_legacyExpense(
      'legacy_batches',
      300,
      batches: [
        {'amount': 50, 'accountId': 'alipay', 'currency': 'CNY'},
        {'amount': 70, 'accountId': 'alipay', 'currency': 'CNY'},
      ],
    ));
    final s = Store(IcostState.fromJson(d));
    final before = s.account('alipay')!.subs.first.balance;

    expect(s.backfillLegacySettlementDebits(), 1);
    expect(s.account('alipay')!.subs.first.balance, closeTo(before - 180, 1e-9));
  });

  test('启动迁移入口：补扣先于自动到账，重复启动完全幂等', () {
    final d = _fixture();
    // 到期日已过，若补扣排在 runAutoArrivals 之后就会被自动到账清标而漏扣
    (d['records'] as List).add(
        _legacyExpense('legacy_due', 150, expectedAt: '2026-01-01'));
    final r1 = runBootMigrationsEntry(Map<String, dynamic>.from(d));
    final st1 = r1['state'] as IcostState;
    final s1 = Store(st1);
    final e1 = s1.records.firstWhere((r) => r.id == 'legacy_due');
    expect(e1.raw['settlementDebited'], isTrue);
    expect(s1.records.where((r) => r.id == 'legacy_due').length, 1);
    // 到期自动到账后支出分支不再扣款，但迁移已先补扣 150
    expect('${e1.raw['pendingSettlement']}', isNot('true'));
    final s1Json = jsonEncode(st1.toJson());

    // 以迁移后的状态再次启动：总开关 + 记录级标记双重幂等
    final d2 = jsonDecode(s1Json) as Map<String, dynamic>;
    final r2 = runBootMigrationsEntry(d2);
    final s2 = Store(r2['state'] as IcostState);
    expect(
      s2.account('alipay')!.subs.first.balance,
      closeTo(s1.account('alipay')!.subs.first.balance, 1e-9),
      reason: '重复启动不应再次补扣',
    );
    expect(s2.records.firstWhere((r) => r.id == 'legacy_due').raw['settlementDebited'],
        isTrue);
  });

  test('新语义下新记的延迟到账支出不会被重复补扣', () {
    final d = _fixture();
    final s = Store(IcostState.fromJson(d));
    final before = s.account('alipay')!.subs.first.balance;
    s.addRecord({
      'type': 'expense',
      'amount': 90,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'alipay',
      'date': '2026-11-27T19:00',
      'pendingSettlement': true,
      'settlementExpectedAt': '2026-12-20',
      'settlementAccountId': 'alipay',
    });
    expect(s.account('alipay')!.subs.first.balance, closeTo(before - 90, 1e-9));
    // 新数据进入启动迁移，总开关打开且补扣 0 笔
    expect(s.backfillLegacySettlementDebits(), 0);
    expect(s.account('alipay')!.subs.first.balance, closeTo(before - 90, 1e-9));
  });
}
