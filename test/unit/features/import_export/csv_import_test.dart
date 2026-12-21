import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/features/import_export/domain/usecases/csv_import.dart';

void main() {
  group('CSV 账单解析', () {
    test('识别微信账单表头并解析收支', () {
      final csv = [
        '交易时间,交易类型,交易对方,商品,收/支,金额(元),支付方式,当前状态',
        '2026-11-26 08:12,商户消费,肯德基,早餐,支出,¥32.50,零钱,支付成功',
        '2026-11-10 10:00,转账,公司,11月工资,收入,¥28500.00,银行卡,已存入零钱',
      ].join('\r\n');
      final r = CsvBills.parse(csv);
      expect(r.format, '微信支付');
      expect(r.bills.length, 2);
      expect(r.bills[0].type, 'expense');
      expect(r.bills[0].amount, 32.5);
      expect(r.bills[0].date, '2026-11-26T08:12');
      expect(r.bills[1].type, 'income');
      expect(r.bills[1].amount, 28500.0);
    });

    test('识别支付宝账单表头', () {
      final csv = [
        '交易号,商家订单号,交易创建时间,付款时间,类型,交易对方,商品名称,金额(元),收/支',
        'T1,O1,2026-11-20 21:03,2026-11-20 21:04,商户消费,Amazon,耳机,25.60,支出',
      ].join('\n');
      final r = CsvBills.parse(csv);
      expect(r.format, '支付宝');
      expect(r.bills.length, 1);
      expect(r.bills[0].note, '耳机');
      expect(r.bills[0].amount, 25.6);
    });

    test('金额解析处理货币符号与千分位', () {
      expect(CsvBills.parseAmount('¥1,234.56'), 1234.56);
      expect(CsvBills.parseAmount('-88.00'), 88.0);
      expect(CsvBills.parseAmount('HK\$1,200'), 1200.0);
    });

    test('收支类型推断', () {
      expect(CsvBills.parseType('收入', '100'), 'income');
      expect(CsvBills.parseType('支出', '-100'), 'expense');
      expect(CsvBills.parseType('', '-50'), 'expense');
      expect(CsvBills.parseType('', '50'), 'expense');
    });

    test('日期归一化', () {
      expect(CsvBills.parseDate('2026-11-26 08:12'), '2026-11-26T08:12');
      expect(CsvBills.parseDate('2026/1/5 9:05'), '2026-01-05T09:05');
      expect(CsvBills.parseDate('20261126'), '2026-11-26T00:00');
    });

    test('重复账单标记', () {
      final csv = [
        '交易时间,商品,收/支,金额(元)',
        '2026-11-26 08:12,早餐,支出,32.50',
        '2026-11-26 08:12,午餐,支出,18.00',
      ].join('\n');
      final existing = ['2026-11-26|32.50|早餐'];
      final r = CsvBills.parse(csv, existingFingerprints: existing);
      expect(r.bills[0].duplicate, true);
      expect(r.bills[0].selected, false);
      expect(r.bills[1].duplicate, false);
      expect(r.bills[1].selected, true);
    });

    test('分类关键词匹配', () {
      expect(CsvBills.guessCategory('星巴克咖啡'), 'food');
      expect(CsvBills.guessCategory('地铁乘车码'), 'transport');
      expect(CsvBills.guessCategory('房租'), 'house');
      expect(CsvBills.guessCategory('工资'), 'salary');
    });
  });
}
