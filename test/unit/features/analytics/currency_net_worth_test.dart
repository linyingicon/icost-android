import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('多币种净资产：按币种聚合余额并折合本位币', () {
    final s = _c().store!;
    final base = s.baseCurrency();
    // 取一个计入净资产的账户，改为纯 HKD 单币种余额 200，汇率 HKD=0.9
    final acc = s.state.accounts.firstWhere(
        (a) => !a.hidden && a.includeInNet != false && a.type != 'rc');
    final oldTotal =
        s.currencyNetWorth().fold<double>(0, (t, p) => t + p.baseValue);
    final oldBalBase = s.accTotalBase(acc);

    final beforeByCode = {for (final p in s.currencyNetWorth()) p.code: p};
    final oldHkdBal = beforeByCode['HKD']?.balance ?? 0;
    final oldHkdBase = beforeByCode['HKD']?.baseValue ?? 0;

    acc.raw['subs'] = [
      {'code': 'HKD', 'balance': 200},
    ];
    acc.raw['rates'] = <String, dynamic>{'HKD': 0.9, base: 1.0};

    final list = s.currencyNetWorth();
    final byCode = {for (final p in list) p.code: p};
    final hkd = byCode['HKD'];
    expect(hkd, isNotNull, reason: '应聚合出 HKD 仓位');
    // HKD 仓位余额应增加 200
    expect(hkd!.balance - oldHkdBal, closeTo(200, 0.01),
        reason: 'HKD 余额应增加 200');
    // HKD 200 * rate(HKD)/rate(base) = 200 * 0.9 / 1.0 = 180
    expect(hkd.baseValue - oldHkdBase, closeTo(180, 0.01),
        reason: '折合本位币应增加 180');

    // 总折合额变化 = 新仓位 180 - 旧账户折合额
    final newTotal =
        s.currencyNetWorth().fold<double>(0, (t, p) => t + p.baseValue);
    expect(newTotal, closeTo(oldTotal - oldBalBase + 180, 0.05),
        reason: '总折合额应等于原总额减去旧账户折合再加 180');
    // 列表按折合绝对值从大到小排序
    for (var i = 1; i < list.length; i++) {
      expect(list[i - 1].baseValue.abs() >= list[i].baseValue.abs(), isTrue);
    }
  });

  test('多币种净资产：跳过隐藏 / 不计净资产 / 积分账户', () {
    final s = _c().store!;
    final before =
        s.currencyNetWorth().fold<double>(0, (t, p) => t + p.baseValue);
    // 隐藏一个账户后折合总额应减少
    final acc = s.state.accounts.firstWhere((a) =>
        !a.hidden &&
        a.includeInNet != false &&
        a.type != 'rc' &&
        s.accTotalBase(a) > 0);
    acc.raw['hidden'] = true;
    final after =
        s.currencyNetWorth().fold<double>(0, (t, p) => t + p.baseValue);
    expect(after, lessThan(before - 0.01), reason: '隐藏账户后净资产应减少');
  });
}
