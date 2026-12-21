import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Store _store() => Store(IcostState({
      'ledger': '默认账本',
      'accounts': [
        {
          'id': 'a1',
          'name': '储蓄卡',
          'type': 'fund',
          'currency': 'CNY',
          'balance': 5000
        }
      ],
      'categories': [
        {'id': 'food', 'name': '餐饮', 'type': 'expense'},
        {'id': 'other', 'name': '其他', 'type': 'expense'},
      ],
      'tags': <dynamic>[],
      'records': <dynamic>[],
      'ledgers': [
        {'id': '默认账本', 'name': '默认账本'}
      ],
      'settings': <String, dynamic>{},
    }));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('P2 F1 自动化规则表', () {
    test('按优先级执行：改分类 / 加标签 / 排除统计，并持久化执行日志', () {
      final s = _store();
      final tag = s.addTag('咖啡')!;
      s.setAutomationRule({
        'id': 'r1',
        'name': '咖啡归类',
        'priority': 100,
        'conditions': {'type': 'expense', 'noteKeywords': '咖啡,星巴克'},
        'actions': {
          'setCategoryId': 'food',
          'addTagIds': [tag.id],
        },
      });
      s.setAutomationRule({
        'id': 'r2',
        'name': '大额排除统计',
        'priority': 90,
        'conditions': {'minAmount': '30'},
        'actions': {'excludeFromStats': true},
      });
      final rec = s.addRecord({
        'type': 'expense',
        'amount': 35,
        'currency': 'CNY',
        'catId': 'other',
        'accountId': 'a1',
        'note': '星巴克咖啡',
        'date': '2026-12-01T09:00',
      });
      expect(rec.catId, 'food');
      expect(rec.raw['tagIds'], contains(tag.id));
      expect(rec.raw['excludeFromStats'], isTrue);
      expect(s.automationRules().map((r) => r.id).toList(), ['r1', 'r2']);

      final runs = s.automationRuns();
      expect(runs.length, 2);
      expect(runs.map((e) => e['ruleName']).toSet(), {'咖啡归类', '大额排除统计'});
      expect(runs.first['recordId'], rec.id);
      expect(runs.every((e) => '${e['at']}'.isNotEmpty), isTrue);
    });

    test('停用规则不执行；条件不命中不执行也不记日志', () {
      final s = _store();
      s.setAutomationRule({
        'id': 'r1',
        'name': '停用规则',
        'enabled': false,
        'conditions': {'noteKeywords': '咖啡'},
        'actions': {'excludeFromStats': true},
      });
      final rec = s.addRecord({
        'type': 'expense',
        'amount': 20,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'a1',
        'note': '咖啡',
        'date': '2026-12-01T09:00',
      });
      expect(rec.raw['excludeFromStats'], isFalse);
      expect(s.automationRuns(), isEmpty);

      s.setAutomationRule({'id': 'r1', 'enabled': true});
      final rec2 = s.addRecord({
        'type': 'expense',
        'amount': 20,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'a1',
        'note': '午餐',
        'date': '2026-12-02T09:00',
      });
      expect(rec2.raw['excludeFromStats'], isFalse, reason: '关键词未命中');
      expect(s.automationRuns(), isEmpty);
    });

    test('规则上移 / 下移重排优先级并可删除', () {
      final s = _store();
      s.setAutomationRule({'id': 'r1', 'name': 'A', 'priority': 100});
      s.setAutomationRule({'id': 'r2', 'name': 'B', 'priority': 50});
      expect(s.moveAutomationRule('r2', up: true), isTrue);
      expect(s.automationRules().map((r) => r.id).toList(), ['r2', 'r1']);
      expect(s.automationRules().first.priority,
          greaterThan(s.automationRules().last.priority));
      expect(s.moveAutomationRule('r2', up: true), isFalse, reason: '已在最前');
      s.removeAutomationRule('r1');
      expect(s.automationRules().map((r) => r.id).toList(), ['r2']);
    });

    test('执行日志最多保留 200 条，可清空', () {
      final s = _store();
      s.setAutomationRule({
        'id': 'r1',
        'name': '全部排除',
        'conditions': {},
        'actions': {'excludeFromStats': true},
      });
      for (var i = 0; i < 205; i++) {
        s.addRecord({
          'type': 'expense',
          'amount': 1,
          'currency': 'CNY',
          'catId': 'food',
          'accountId': 'a1',
          'note': '记录$i',
          'date': '2026-12-01T09:00',
        });
      }
      expect(s.automationRuns().length, 200);
      s.clearAutomationRuns();
      expect(s.automationRuns(), isEmpty);
    });
  });
}
