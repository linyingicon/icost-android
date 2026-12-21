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

  group('P2 C4 固定资产/房贷/车贷 assetKind', () {
    test('旧数据无 assetKind 时为空，向前兼容', () {
      final s = _c().store!;
      final a = s.state.accounts.first;
      expect(a.assetKind, '');
    });

    test('设置分项后可查询，非法值回退为空', () {
      final s = _c().store!;
      final a = s.addAccount({
        'name': '自住房',
        'type': 'safe',
        'currency': 'CNY',
        'balance': 1000000,
      });
      s.setAssetKind(a.id, 'fixed');
      expect(s.account(a.id)!.assetKind, 'fixed');
      s.setAssetKind(a.id, 'bogus');
      expect(s.account(a.id)!.assetKind, '');
    });

    test('分项汇总：固定资产按正值、房贷按负债负值', () {
      final s = _c().store!;
      // 清空账户，保证统计干净
      s.state.raw['accounts'] = <dynamic>[];
      final house = s.addAccount({
        'name': '自住房',
        'type': 'safe',
        'currency': 'CNY',
        'balance': 1000000,
      });
      s.setAssetKind(house.id, 'fixed');
      final mortgage = s.addAccount({
        'name': '房贷',
        'type': 'payable',
        'currency': 'CNY',
        'balance': -800000, // 负债负数
      });
      s.setAssetKind(mortgage.id, 'mortgage');
      final car = s.addAccount({
        'name': '车贷',
        'type': 'payable',
        'currency': 'CNY',
        'balance': -100000,
      });
      s.setAssetKind(car.id, 'auto');

      final totals = s.assetKindTotals();
      expect(totals['fixed'], closeTo(1000000, 1e-6));
      expect(totals['mortgage'], closeTo(-800000, 1e-6), reason: '房贷体现为负债');
      expect(totals['auto'], closeTo(-100000, 1e-6));
    });
  });

  group('P2 C5 逐资产估值历史', () {
    test('每次估值生成独立记录，不覆盖历史，按日期升序', () {
      final s = _c().store!;
      final a = s.addAccount({
        'name': '收藏品',
        'type': 'safe',
        'currency': 'CNY',
        'balance': 1000,
      });
      s.addValuation(a.id, 1200, '2026-10-01', note: '估值A');
      s.addValuation(a.id, 1500, '2026-11-01', note: '估值B');
      s.addValuation(a.id, 900, '2026-09-01', note: '更早');

      final hist = s.valuationsOf(a.id);
      expect(hist.length, 3, reason: '三次估值独立保留');
      expect(hist.map((e) => e['date']).toList(),
          ['2026-09-01', '2026-10-01', '2026-11-01'],
          reason: '按日期升序');
      expect(hist.first['value'], 900, reason: '更早的记录未被覆盖');
      expect(hist.first['note'], '更早');
      expect(hist.last['value'], 1500, reason: '最新日期估值');
    });

    test('最新估值同步为账户当前余额', () {
      final s = _c().store!;
      final a = s.addAccount({
        'name': '房产',
        'type': 'safe',
        'currency': 'CNY',
        'balance': 1000,
      });
      s.addValuation(a.id, 2000000, '2026-12-01');
      expect(s.account(a.id)!.balance, 2000000);
      expect(s.valuationsOf(a.id).length, 1);
    });
  });
}
