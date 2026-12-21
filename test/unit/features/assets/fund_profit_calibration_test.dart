import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/features/investments/data/stock.dart';

void main() {
  group('calibratedCostFromProfit 按平台持有收益反推成本', () {
    test('亏损场景：份额729.82/净值2.1271/平台收益-117.60 → 成本约2.288236', () {
      final cost = calibratedCostFromProfit(
        shares: 729.82,
        price: 2.1271,
        platformProfit: -117.60,
      );
      expect(cost, isNotNull);
      // (729.82×2.1271 − (−117.60)) / 729.82 = 2.288236...
      expect(cost, closeTo(2.288236, 0.000001));
    });

    test('校准后 App 盈亏口径与平台持有收益一致（两位小数）', () {
      const shares = 729.82;
      const price = 2.1271;
      const platformProfit = -117.60;
      final cost = calibratedCostFromProfit(
        shares: shares,
        price: price,
        platformProfit: platformProfit,
      )!;
      // App 盈亏 = 市值 − 成本 = shares×price − shares×cost
      final appProfit = shares * price - shares * cost;
      expect(appProfit, closeTo(platformProfit, 0.005),
          reason: '校准后 App 盈亏应与平台持有收益一致（精确到分）');
      // 收益率也应与平台 -7.04% 一致
      final appCostTotal = shares * cost;
      final ratio = appProfit / appCostTotal * 100;
      expect(ratio, closeTo(-7.04, 0.01));
    });

    test('盈利场景：平台收益为正也能反推', () {
      final cost = calibratedCostFromProfit(
        shares: 1000,
        price: 1.20,
        platformProfit: 50.0,
      );
      expect(cost, isNotNull);
      // (1200 − 50)/1000 = 1.15
      expect(cost, closeTo(1.15, 0.000001));
      final appProfit = 1000 * 1.20 - 1000 * cost!;
      expect(appProfit, closeTo(50.0, 0.005));
    });

    test('无效参数返回 null：份额/净值为 0、成本反推为负', () {
      expect(
          calibratedCostFromProfit(
              shares: 0, price: 2.1271, platformProfit: -117.60),
          isNull);
      expect(
          calibratedCostFromProfit(
              shares: 729.82, price: 0, platformProfit: -117.60),
          isNull);
      // 平台盈利超过市值 → 反推成本为负，拒绝
      expect(
          calibratedCostFromProfit(
              shares: 100, price: 1.0, platformProfit: 200.0),
          isNull);
    });

    test('成本保留 6 位，不因四舍五入产生分位误差', () {
      final cost = calibratedCostFromProfit(
        shares: 729.82,
        price: 2.1271,
        platformProfit: -117.60,
      )!;
      // 6 位小数：乘以 1e6 应为整数
      expect((cost * 1000000).round() / 1000000, closeTo(cost, 0.0000001));
    });
  });
}
