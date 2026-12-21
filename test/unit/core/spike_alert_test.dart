import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/features/assets/domain/entities/allocation.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/analytics/domain/usecases/spike_alert.dart';
import 'package:youshu_app/data/datasources/store.dart';

/// 干净的空状态：只放一个账户和一个餐饮分类，避免样例数据干扰。
Store _cleanStore() {
  final st = IcostState({
    'ledger': '默认账本',
    'accounts': <dynamic>[
      {
        'id': 'cash',
        'name': '现金',
        'type': 'fund',
        'currency': 'CNY',
        'balance': 10000
      },
    ],
    'categories': [
      {'id': 'food', 'name': '餐饮'},
      {'id': 'shop', 'name': '购物'},
    ],
    'records': [],
    'ledgers': [
      {'id': '默认账本', 'name': '默认账本'},
    ],
  });
  return Store(st);
}

void main() {
  group('消费异常检测', () {
    test('无支出时返回空', () {
      final s = _cleanStore();
      expect(SpikeDetector.detect(s, month: '2026-12'), isEmpty);
    });

    test('历史样本不足不误报', () {
      final s = _cleanStore();
      // 只有本月一笔，历史无数据
      s.addRecord({
        'type': 'expense',
        'amount': 5000,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'cash',
        'date': '2026-12-10',
        'ledger': '默认账本',
      });
      final r = SpikeDetector.detect(s, month: '2026-12');
      expect(r, isEmpty, reason: '历史无 2 个月样本，不应报警');
    });

    test('检测出突增分类并按超出比例排序', () {
      final s = _cleanStore();
      // 过去 3 个月每月 100，本月 500（5 倍）
      for (final m in ['2026-09', '2026-10', '2026-11']) {
        s.addRecord({
          'type': 'expense',
          'amount': 100,
          'currency': 'CNY',
          'catId': 'food',
          'accountId': 'cash',
          'date': '$m-10',
          'ledger': '默认账本',
        });
      }
      s.addRecord({
        'type': 'expense',
        'amount': 500,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'cash',
        'date': '2026-12-10',
        'ledger': '默认账本',
      });
      final r = SpikeDetector.detect(s, month: '2026-12', minAverage: 50);
      expect(r, isNotEmpty, reason: '应检出餐饮支出突增');
      expect(r.first.catId, 'food');
      expect(r.first.ratio, closeTo(5, 0.01));
      expect(r.first.excess, closeTo(4, 0.01));
    });

    test('未超阈值不报警', () {
      final s = _cleanStore();
      for (final m in ['2026-09', '2026-10', '2026-11']) {
        s.addRecord({
          'type': 'expense',
          'amount': 100,
          'currency': 'CNY',
          'catId': 'food',
          'accountId': 'cash',
          'date': '$m-10',
          'ledger': '默认账本',
        });
      }
      s.addRecord({
        'type': 'expense',
        'amount': 130,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'cash',
        'date': '2026-12-10',
        'ledger': '默认账本',
      });
      // 只增 30%，低于默认 50% 阈值
      expect(
          SpikeDetector.detect(s, month: '2026-12', minAverage: 50), isEmpty);
    });

    test('月份推移正确', () {
      expect(SpikeDetector.shiftMonth('2026-01', -1), '2025-12');
      expect(SpikeDetector.shiftMonth('2026-12', 1), '2027-01');
    });
  });

  group('资产配置', () {
    test('能聚合账户并给出占比', () {
      final s = _cleanStore();
      (s.state.raw['accounts'] as List).add(<String, dynamic>{
        'id': 'inv',
        'name': '理财',
        'type': 'invest',
        'currency': 'CNY',
        'balance': 5000,
      });
      final r = AssetAllocation.compute(s);
      expect(r.slices.map((x) => x.key), containsAll(['fund', 'invest']));
      expect(r.total, closeTo(15000, 0.01));
      final sum = r.slices.fold<double>(0, (a, x) => a + x.value / r.total);
      expect(sum, closeTo(1, 0.001));
    });

    test('净资产=总资产-总负债', () {
      final s = _cleanStore();
      final r = AssetAllocation.compute(s);
      expect(r.net, closeTo(r.assets - r.debts, 0.01));
    });

    test('单一资产占比过高给出再平衡建议', () {
      final s = _cleanStore();
      final r = AssetAllocation.compute(s);
      final advice = AssetAllocation.advice(r);
      expect(advice, isNotEmpty);
      expect(advice.any((a) => a.contains('资金账户')), isTrue);
    });
  });
}
