import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/category_icons.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/records/presentation/widgets/record_face.dart';

IcostState _state() => IcostState.fromJson(jsonDecode('''
{
  "ledger": "默认账本",
  "accounts": [{"id": "a1", "name": "现金", "type": "fund", "balance": 1000}],
  "categories": [
    {"id": "c1", "name": "餐饮", "type": "expense", "icon": "assets/icons/cat_food.webp", "color": "#E5484D"},
    {"id": "other", "name": "其他", "type": "income", "icon": "assets/icons/cat_other.webp", "color": "#34A853"},
    {"id": "coffee", "name": "咖啡", "type": "expense", "icon": "assets/icons/cat_fruit.webp", "color": "#C2410C"}
  ],
  "records": [],
  "settings": {}
}
''') as Map<String, dynamic>);

void main() {
  test('余额调整 / 账户创建 的名称、图标、颜色统一', () {
    final store = Store(_state());
    final adjust =
        store.addBalanceAdjustment(store.account('a1')!, 'CNY', 1200)!;
    store.addAccount(
        {'name': '零钱袋', 'type': 'fund', 'balance': 0, 'openingRecord': true});
    final create = store.state.records.firstWhere((r) => r.note == '账户创建');
    final f1 = recordFace(store, adjust);
    final f2 = recordFace(store, create);
    expect(f1.name, '余额调整');
    expect(f1.icon, startsWith('lbadge:'));
    expect(f1.isSystem, isTrue);
    expect(f2.name, '账户创建');
    expect(f2.icon, 'lbadge:🎁:#FCE8E6');
    expect(f2.isSystem, isTrue);
  });

  test('系统/从属账单统一线性图标，不再留旧版彩色插画', () {
    final st = _state();
    final store = Store(st);
    final raw = st.raw['records'] as List;
    // 转账主单
    raw.add({
      'id': 't1',
      'type': 'transfer',
      'amount': 100,
      'accountId': 'a1',
      'toAccountId': 'a1',
      'date': '2026-12-22',
      'note': '转账',
    });
    // 换汇损益从属账单
    raw.add({
      'id': 'fx1',
      'type': 'income',
      'amount': 14.72,
      'accountId': 'a1',
      'date': '2026-12-22',
      'note': '换汇收益',
      'companionOf': 't1',
      'fxPnl': true,
    });
    // 手续费从属账单
    raw.add({
      'id': 'fee1',
      'type': 'expense',
      'amount': 2,
      'accountId': 'a1',
      'date': '2026-12-22',
      'note': '手续费',
      'companionOf': 't1',
    });
    // RC 积分
    raw.add({
      'id': 'rc1',
      'type': 'income',
      'amount': 100,
      'accountId': 'a1',
      'date': '2026-12-22',
      'note': 'RC 积分入账',
      'rcCreditRecord': true,
    });
    // 股票当日盈亏
    raw.add({
      'id': 'pnl1',
      'type': 'income',
      'amount': 8,
      'accountId': 'a1',
      'date': '2026-12-22',
      'note': '股票当日盈亏',
      'stockPnl': true,
    });

    Record byId(String id) =>
        store.records.firstWhere((r) => r.id == id, orElse: () => throw 'missing $id');
    for (final id in ['t1', 'fx1', 'fee1', 'rc1', 'pnl1']) {
      final face = recordFace(store, byId(id));
      expect(face.icon, startsWith('lbadge:'),
          reason: '$id 应使用线性图标，实际 ${face.icon}');
      expect(face.icon, isNot(contains('.webp')));
    }
    expect(recordFace(store, byId('t1')).icon, 'lbadge:💳:#D9E9FB');
    expect(recordFace(store, byId('fx1')).icon, 'lbadge:💰:#E7F4CE');
    expect(recordFace(store, byId('fee1')).icon, 'lbadge:🧾:#E3E7F7');
  });

  test('分类图标按名称修正为新线性图标（咖啡不再用水果图）', () {
    final st = _state();
    expect(normalizeCategoryIcons(st), isTrue);
    final coffee = st.categories.firstWhere((c) => c.name == '咖啡');
    expect(coffee.icon, startsWith('lbadge:'));
    // 已经正确时不再重复修改
    expect(normalizeCategoryIcons(st), isFalse);
  });
}
