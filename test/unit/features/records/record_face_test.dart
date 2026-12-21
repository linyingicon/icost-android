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
    expect(f1.icon, 'assets/icons/cat_other.webp');
    expect(f1.isSystem, isTrue);
    expect(f2.name, '账户创建');
    expect(f2.icon, 'assets/icons/cat_giftmoney.webp');
    expect(f2.isSystem, isTrue);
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
