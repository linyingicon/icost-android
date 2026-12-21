import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Store _store() => Store(IcostState({
      'ledger': '默认账本',
      'accounts': <dynamic>[],
      'categories': <dynamic>[],
      'tags': <dynamic>[],
      'records': <dynamic>[],
      'ledgers': [
        {'id': '默认账本', 'name': '默认账本'},
      ],
      'settings': <String, dynamic>{},
    }));

Account _card(Store s, {int billDay = 5, int dueDay = 10}) =>
    s.addAccount({
      'name': '测试信用卡',
      'type': 'credit',
      'currency': 'CNY',
      'balance': 0,
      'limit': 10000,
      'billDay': billDay,
      'dueDay': dueDay,
      'billInPeriod': false,
    });

Account _fund(Store s) => s.addAccount({
      'name': '储蓄卡',
      'type': 'fund',
      'currency': 'CNY',
      'balance': 10000,
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('P2 D2 历史账单逐期快照', () {
    test('按账单日切分历史各期，账单金额 / 已还 / 待还与当期口径一致', () {
      final s = _store();
      final card = _card(s);
      final fund = _fund(s);
      s.addRecord({
        'type': 'expense',
        'amount': 1000,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': card.id,
        'date': '2026-11-10T12:00',
        'note': '大额消费',
      });
      s.addRecord({
        'type': 'transfer',
        'amount': 400,
        'currency': 'CNY',
        'accountId': fund.id,
        'toAccountId': card.id,
        'toCurrency': 'CNY',
        'date': '2026-12-06T09:00',
        'note': '还款',
      });
      final now = DateTime(2026, 12, 7);
      final hist = s.creditBillHistory(card, now: now, count: 3);
      expect(hist.length, 3);
      final cur = hist.first;
      expect(cur.statementDate, DateTime(2026, 12, 5));
      expect(cur.dueDate, DateTime(2026, 12, 10));
      expect(cur.statementAmount, 1000);
      expect(cur.paidAmount, 400);
      expect(cur.remaining, 600);
      expect(cur.settled, isFalse);

      final st = s.creditStatement(card, now: now)!;
      expect(cur.remaining, st.amount, reason: '最新一期与当期应还口径一致');
      // 上一期（11-05 出账）在 11-10 消费前已无欠款
      expect(hist[1].statementDate, DateTime(2026, 11, 5));
      expect(hist[1].statementAmount, 0);
    });

    test('持久化快照冻结已出账金额：删掉旧流水后历史账单金额不变', () {
      final s = _store();
      final card = _card(s);
      final rec = s.addRecord({
        'type': 'expense',
        'amount': 880,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': card.id,
        'date': '2026-11-10T12:00',
        'note': '历史消费',
      });
      final now = DateTime(2026, 12, 7);
      expect(s.captureCreditBillSnapshots(now: now), 1);
      final raw = card.raw['billSnapshots'];
      expect(raw, isA<List>());
      expect((raw as List).isNotEmpty, isTrue);
      expect(s.creditBillHistory(card, now: now).first.statementAmount, 880);

      s.deleteRecord(rec.id);
      final after = s.creditBillHistory(card, now: now).first;
      expect(after.statementAmount, 880, reason: '已出账快照不随旧流水删除而改变');
    });

    test('无账单日或非信用卡返回空 / capture 跳过', () {
      final s = _store();
      final fund = _fund(s);
      expect(s.creditBillHistory(fund), isEmpty);
      final card = _card(s, billDay: 0);
      expect(s.creditBillHistory(card), isEmpty);
      expect(s.captureCreditBillSnapshots(), 0);
    });
  });
}
