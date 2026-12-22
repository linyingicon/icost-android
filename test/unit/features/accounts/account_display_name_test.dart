import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';

void main() {
  Account account(Map<String, dynamic> patch) {
    return Account({
      'id': 'a1',
      'name': '招商银行',
      'type': 'credit',
      ...patch,
    });
  }

  group('Account.displayName', () {
    test('信用卡展示清洗后的卡号后四位', () {
      final a = account({
        'name': '招行信用卡',
        'cardNo': '6225 0000 0000 8888',
      });

      expect(a.cardNo, '6225000000008888');
      expect(a.cardLast4, '8888');
      expect(a.displayName, '招行信用卡（8888）');
    });

    test('储蓄卡同样展示后四位', () {
      final a = account({
        'type': 'fund',
        'name': '招行储蓄卡',
        'cardNo': '6222 0000 1111 2222',
      });

      expect(a.displayName, '招行储蓄卡（2222）');
    });

    test('名称中已包含尾号时不重复追加', () {
      final a = account({
        'name': '招行信用卡 8888',
        'cardNo': '6225000000008888',
      });

      expect(a.displayName, '招行信用卡 8888');
    });

    test('非银行卡或卡号不足四位时保持原名称', () {
      expect(account({'type': 'fund', 'name': '现金钱包'}).displayName, '现金钱包');
      expect(
        account({
          'type': 'credit',
          'name': '测试卡',
          'cardNo': '123',
        }).displayName,
        '测试卡',
      );
    });

    test('记账 chip 短名称保留尾号', () {
      final a = account({
        'name': '招商银行招商银行招商银行信用卡',
        'cardNo': '6225000000008888',
      });

      expect(a.chipDisplayName, '招商银行招商… 8888');
    });
  });
}
