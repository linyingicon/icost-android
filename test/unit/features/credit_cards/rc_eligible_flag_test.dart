import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/credit_cards/domain/entities/rc_rewards.dart';
import 'package:youshu_app/data/datasources/store.dart';

AppController _c() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  test('卡名不含汇丰关键词：默认不算积分，显式 rcEligible=true 后自动算', () {
    final s = _c().store!;
    // 改名为不含关键词的自定义名
    s.updateAccount('pulse', {'name': '我的红卡'});
    final renamed = s.account('pulse')!;
    expect(isHsbcRewardsCard(renamed), isFalse,
        reason: '名称不含汇丰/hsbc/pulse 且无显式标记时不应识别');

    // 记一笔消费：此时不应算积分
    final r1 = s.addRecord({
      'type': 'expense',
      'amount': 500,
      'currency': 'HKD',
      'catId': 'dining',
      'accountId': 'pulse',
      'date': '2026-12-10T12:00',
      'tagIds': <String>[],
    });
    expect(r1.raw['rcAccountId'], isNull, reason: '未标记时不应累计积分');

    // 用户显式开启积分开关
    s.updateAccount('pulse', {'rcEligible': true});
    expect(isHsbcRewardsCard(s.account('pulse')!), isTrue,
        reason: '显式开关优先于名称识别');

    // 再记一笔：应自动算积分
    final r2 = s.addRecord({
      'type': 'expense',
      'amount': 500,
      'currency': 'HKD',
      'catId': 'dining',
      'accountId': 'pulse',
      'date': '2026-12-11T12:00',
      'tagIds': <String>[],
    });
    expect(r2.raw['rcAccountId'], 'rc', reason: '开启后应自动挂到积分账户');
    expect((r2.raw['rcPostPoints'] as num?) ?? 0, greaterThan(0),
        reason: '开启后应算出积分');
  });

  test('卡名含汇丰关键词但显式 rcEligible=false：强制不算积分', () {
    final s = _c().store!;
    expect(isHsbcRewardsCard(s.account('pulse')!), isTrue);
    s.updateAccount('pulse', {'rcEligible': false});
    expect(isHsbcRewardsCard(s.account('pulse')!), isFalse,
        reason: '显式关闭应覆盖名称识别');

    final r = s.addRecord({
      'type': 'expense',
      'amount': 500,
      'currency': 'HKD',
      'catId': 'dining',
      'accountId': 'pulse',
      'date': '2026-12-12T12:00',
      'tagIds': <String>[],
    });
    expect(r.raw['rcAccountId'], isNull, reason: '关闭后不应累计积分');
  });
}
