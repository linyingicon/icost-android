import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

AppController _c() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Record _spend(Store s, String accountId, String date, {double amount = 500}) =>
    s.addRecord({
      'type': 'expense',
      'amount': amount,
      'currency': 'HKD',
      'catId': 'dining',
      'accountId': accountId,
      'date': date,
      'tagIds': <String>[],
    });

void main() {
  test('Reward+ 勾选来源账户后：只有被勾选的卡消费计入积分', () {
    final s = _c().store!;
    // 在 Reward+ 编辑界面只勾选 pulse（汇丰 Pulse），不勾选 cncbi
    s.updateAccount('rc', {
      'rcSourceAccountIds': ['pulse']
    });

    final byPulse = _spend(s, 'pulse', '2026-12-10T12:00');
    final byCncbi = _spend(s, 'cncbi', '2026-12-10T13:00');

    expect(byPulse.raw['rcAccountId'], 'rc', reason: '被勾选的卡应计入积分');
    expect((byPulse.raw['rcPostPoints'] as num?) ?? 0, greaterThan(0));
    expect(byCncbi.raw['rcAccountId'], isNull, reason: '未被勾选的卡即使名称含信用卡也不应计入');
  });

  test('来源账户配置优先于卡名：改名不含汇丰的卡，勾选后仍计入积分', () {
    final s = _c().store!;
    // cncbi 名称本不含汇丰关键词；改名后也不含，但显式勾选来源账户
    s.updateAccount('cncbi', {'name': '我的信银卡'});
    s.updateAccount('rc', {
      'rcSourceAccountIds': ['cncbi']
    });

    final r = _spend(s, 'cncbi', '2026-12-10T12:00');
    expect(r.raw['rcAccountId'], 'rc', reason: '显式来源账户配置应优先于卡名识别');
    expect((r.raw['rcPostPoints'] as num?) ?? 0, greaterThan(0));
  });

  test('未配置来源账户时回退卡名识别：汇丰 Pulse 仍自动计入', () {
    final s = _c().store!;
    // 未设置 rcSourceAccountIds（保持原样）
    expect(s.account('rc')!.raw.containsKey('rcSourceAccountIds'), isFalse);

    final byPulse = _spend(s, 'pulse', '2026-12-10T12:00');
    final byCncbi = _spend(s, 'cncbi', '2026-12-10T13:00');

    expect(byPulse.raw['rcAccountId'], 'rc', reason: '名称含汇丰应自动计入');
    expect(byCncbi.raw['rcAccountId'], isNull, reason: '信银卡不应计入');
  });

  test('保存来源账户配置后：历史未到账消费被重算（新纳入的补算）', () {
    final s = _c().store!;
    // 先记一笔 cncbi 消费：默认不算积分（名称不含汇丰）
    final before = _spend(s, 'cncbi', '2026-12-09T12:00');
    expect(before.raw['rcAccountId'], isNull, reason: '配置前不应算分');

    // 用户在 Reward+ 编辑界面勾选 cncbi 作为来源账户并保存
    s.updateAccount('rc', {
      'rcSourceAccountIds': ['cncbi']
    });

    // 历史未到账消费应被补算
    final after = s.records.firstWhere((r) => r.id == before.id);
    expect(after.raw['rcAccountId'], 'rc', reason: '配置保存后历史消费应补算积分');
    expect((after.raw['rcPostPoints'] as num?) ?? 0, greaterThan(0));
  });

  test('移出来源账户后：历史未到账消费的积分被清掉', () {
    final s = _c().store!;
    // 先勾选 pulse 并记一笔
    s.updateAccount('rc', {
      'rcSourceAccountIds': ['pulse']
    });
    final r = _spend(s, 'pulse', '2026-12-10T12:00');
    expect(r.raw['rcAccountId'], 'rc');

    // 从来源账户中移除 pulse（改为勾选 cncbi）
    s.updateAccount('rc', {
      'rcSourceAccountIds': ['cncbi']
    });

    final after = s.records.firstWhere((e) => e.id == r.id);
    expect(after.raw['rcAccountId'], isNull, reason: '移出来源后积分应清掉');
    expect(after.raw['rcPostPoints'], isNull);
  });

  test('已到账积分不受来源账户变更影响', () {
    final s = _c().store!;
    s.updateAccount('rc', {
      'rcSourceAccountIds': ['pulse']
    });
    final r = _spend(s, 'pulse', '2026-12-10T12:00');
    expect(r.raw['rcAccountId'], 'rc');
    final postedPoints = r.raw['rcPostPoints'];

    // 模拟这笔积分已到账
    r.raw['rcStatus'] = 'posted';
    r.raw['rcArrivedPoints'] = postedPoints;

    // 移出来源账户
    s.updateAccount('rc', {
      'rcSourceAccountIds': ['cncbi']
    });

    final after = s.records.firstWhere((e) => e.id == r.id);
    expect(after.raw['rcAccountId'], 'rc', reason: '已到账记录不应被动');
    expect(after.raw['rcPostPoints'], postedPoints);
  });
}
