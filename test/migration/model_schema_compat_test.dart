import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/migrations/schema.dart';

void main() {
  group('数据模型版本与旧 JSON 兼容（P1-03）', () {
    test('旧版 JSON（无 modelSchemaVersion / 无 benefits / 未知字段）可读且不丢字段', () {
      final st = IcostState.fromJson(<String, dynamic>{
        'version': 1,
        'ledger': '旧账本',
        'records': [
          {
            'id': 'r1',
            'type': 'expense',
            'amount': 'NaN',
            'accountId': 'a1',
            'date': '2024-01-01'
          },
          {
            'id': 'r2',
            'type': 'income',
            'amount': 'Infinity',
            'date': '2024-01-02'
          },
        ],
        'accounts': [
          {'id': 'a1', 'name': '旧卡', 'type': 'fund', 'balance': '12.5'},
        ],
        'categories': [],
        'futureField': {'keep': true},
        'benefitExtraV9': 'keep-me',
      });
      expect(st.modelSchemaVersion, 0);
      expect(st.benefits, isEmpty);
      expect(st.records, hasLength(2));
      // 脏数值兜底为 0，页面不崩
      expect(st.records[0].amount, 0);
      expect(st.records[1].amount, 0);
      expect(st.accounts.single.balance, 12.5);
      expect(st.raw['futureField'], {'keep': true});
      expect(st.raw['benefitExtraV9'], 'keep-me');
      expect(st.toJson()['futureField'], {'keep': true});
    });

    test('ModelSchemaUpgrader.ensure 幂等且不删除历史字段', () {
      final st = IcostState.fromJson(<String, dynamic>{
        'version': 1,
        'custom': ['a', 'b'],
        'records': [],
      });
      expect(ModelSchemaUpgrader.ensure(st), isTrue);
      expect(st.modelSchemaVersion, kModelSchemaVersion);
      expect(st.raw['custom'], ['a', 'b']);
      expect(ModelSchemaUpgrader.ensure(st), isFalse, reason: '二次执行不应再改动');
      expect(st.raw['custom'], ['a', 'b']);
    });

    test('记录 / 账户非法数值统一回落为 0', () {
      expect(Record({'amount': 'abc'}).amount, 0);
      expect(Record({'amount': double.nan}).amount, 0);
      expect(Record({'amount': double.infinity}).amount, 0);
      expect(Account({'id': 'a', 'name': 'n'}).balance, 0);
      expect(Record({}).type, 'expense');
      expect(Record({}).currency, 'CNY');
    });

    test('空 Map JSON 视为合法可读状态（全部默认值）', () {
      expect(isReadableStateJson(<String, dynamic>{}), isTrue);
      expect(isReadableStateJson('not-map'), isFalse);
      final st = IcostState.fromJson(<String, dynamic>{});
      expect(st.ledger, '默认账本');
      expect(st.records, isEmpty);
      expect(st.accounts, isEmpty);
    });
  });
}
