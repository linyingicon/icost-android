import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/core/utils/money.dart' as data_money;

void main() {
  group('金额精度（整数分 Money）', () {
    test('0.1 + 0.2 精确等于 0.3（无浮点漂移）', () {
      final sum = Money.fromYuan(0.1) + Money.fromYuan(0.2);
      expect(sum, Money.fromYuan(0.3));
      expect(sum.cents, 30);
      expect(sum.toFixed2(), '0.30');
    });

    test('大量累加保持精确', () {
      var total = Money.zero;
      for (var i = 0; i < 1000; i++) {
        total += Money.fromYuan(0.01);
      }
      expect(total.cents, 1000);
      expect(total.yuan, closeTo(10.0, 1e-9));
    });

    test('按汇率换算走整数分取整', () {
      final hkd = Money.fromYuan(100);
      final cny = hkd.applyRate(0.9123);
      expect(cny.cents, 9123);
      expect(cny.toFixed2(), '91.23');
    });

    test('均分与非法因子安全处理', () {
      expect(Money.fromYuan(10).divideBy(3).cents, 333);
      expect(Money.fromYuan(10).divideBy(0), Money.zero);
      expect(Money.fromYuan(10).multiply(double.nan), Money.zero);
      expect(Money.fromYuan(10).multiply(double.infinity), Money.zero);
    });

    test('负值与 JS 取整口径一致', () {
      // JS Math.round(-2.5) === -2（向 +∞ 取半），与 Dart round() 不同
      expect(jsRoundImpl(-2.5), -2);
      expect(data_money.jsRound(-2.5), -2);
      expect(data_money.round2(123.456), 123.46);
      expect(data_money.round2(-123.456), -123.46);
      expect(Money.fromYuan(-12.345).isNegative, isTrue);
    });

    test('NaN / Infinity 输入回落为 0', () {
      expect(Money.fromYuan(double.nan), Money.zero);
      expect(Money.fromYuan(double.infinity), Money.zero);
    });
  });
}
