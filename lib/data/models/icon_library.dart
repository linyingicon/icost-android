import 'package:flutter/material.dart';

import 'package:youshu_app/features/categories/domain/usecases/category_suggestions.dart';

/// 图标选择器数据：对齐「修改类型」页的左分类 + 右细分图标网格。
///
/// 每个细分项同时提供三种可渲染的图标值：
/// - 线性图标：`lbadge:emoji:#底色`（彩色徽章的白描版：emoji 描边线稿 + 底色描边圆角底）
/// - Emoji：`emoji:xxx`
/// - 彩色图标：`cbadge:emoji:#底色`（彩色圆角底 + 彩色 Emoji 徽章）
///
/// 三种值都能被 `common.dart` 的 `icoGlyph` 全 App 正确渲染。
class IconItem {
  final String name;
  final String emoji;
  final String matKey;
  final String colorIcon;

  /// 线性图标：从该项彩色徽章描出的白描版（lbadge:，同 emoji + 同底色描边），
  /// 与彩色 Tab 逐项一一对应，保证两者样式相似、每项各不相同。
  final String linearIcon;

  const IconItem(this.name, this.emoji, this.matKey, this.colorIcon,
      {required this.linearIcon});

  String iconValue(int tab) => switch (tab) {
        0 => linearIcon,
        1 => 'emoji:$emoji',
        _ => colorIcon,
      };
}

class IconGroup {
  final String key;
  final String label;
  final List<IconItem> items;

  const IconGroup(this.key, this.label, this.items);
}

/// Material 线性（outlined）图标表：`mat:` 前缀按名称查表渲染。
const Map<String, IconData> kMaterialIcons = <String, IconData>{
  // 餐饮
  'rice_bowl': Icons.rice_bowl_outlined,
  'ramen_dining': Icons.ramen_dining_outlined,
  'breakfast_dining': Icons.breakfast_dining_outlined,
  'lunch_dining': Icons.lunch_dining_outlined,
  'dinner_dining': Icons.dinner_dining_outlined,
  'brunch_dining': Icons.brunch_dining_outlined,
  'bakery_dining': Icons.bakery_dining_outlined,
  'fastfood': Icons.fastfood_outlined,
  'local_pizza': Icons.local_pizza_outlined,
  'egg': Icons.egg_outlined,
  'kebab_dining': Icons.kebab_dining_outlined,
  'soup_kitchen': Icons.soup_kitchen_outlined,
  'local_cafe': Icons.local_cafe_outlined,
  'coffee': Icons.coffee_outlined,
  'icecream': Icons.icecream_outlined,
  'cake': Icons.cake_outlined,
  'restaurant': Icons.restaurant_outlined,
  'delivery_dining': Icons.delivery_dining_outlined,
  'takeout_dining': Icons.takeout_dining_outlined,
  'food_bank': Icons.food_bank_outlined,
  'water': Icons.water_outlined,
  // 交通
  'directions_bus': Icons.directions_bus_outlined,
  'train': Icons.train_outlined,
  'directions_car': Icons.directions_car_outlined,
  'local_gas_station': Icons.local_gas_station_outlined,
  'electric_car': Icons.electric_car_outlined,
  'flight': Icons.flight_outlined,
  'two_wheeler': Icons.two_wheeler_outlined,
  'directions_bike': Icons.directions_bike_outlined,
  'airport_shuttle': Icons.airport_shuttle_outlined,
  'local_shipping': Icons.local_shipping_outlined,
  // 购物 / 服饰
  'shopping_bag': Icons.shopping_bag_outlined,
  'shopping_cart': Icons.shopping_cart_outlined,
  'local_mall': Icons.local_mall_outlined,
  'checkroom': Icons.checkroom_outlined,
  'card_giftcard': Icons.card_giftcard_outlined,
  // 居家
  'home': Icons.home_outlined,
  'chair': Icons.chair_outlined,
  'bed': Icons.bed_outlined,
  'cleaning_services': Icons.cleaning_services_outlined,
  'shower': Icons.shower_outlined,
  'bathtub': Icons.bathtub_outlined,
  // 医疗 / 教育 / 办公
  'local_hospital': Icons.local_hospital_outlined,
  'health_and_safety': Icons.health_and_safety_outlined,
  'school': Icons.school_outlined,
  'menu_book': Icons.menu_book_outlined,
  'science': Icons.science_outlined,
  'computer': Icons.computer_outlined,
  'work': Icons.work_outlined,
  'business_center': Icons.business_center_outlined,
  // 数码 / 运动 / 宠物 / 美容
  'smartphone': Icons.smartphone_outlined,
  'laptop': Icons.laptop_outlined,
  'tv': Icons.tv_outlined,
  'sports_soccer': Icons.sports_soccer_outlined,
  'pets': Icons.pets_outlined,
  'spa': Icons.spa_outlined,
  // 财务
  'account_balance': Icons.account_balance_outlined,
  'wallet': Icons.wallet_outlined,
  'credit_card': Icons.credit_card_outlined,
  'atm': Icons.atm_outlined,
  'trending_up': Icons.trending_up_outlined,
  'show_chart': Icons.show_chart_outlined,
};

IconData? materialIcon(String key) => kMaterialIcons[key];

/// 一级分类 key → 分组中文标签（左侧标签栏）。
const Map<String, String> kIconGroupLabels = <String, String>{
  'food': '餐饮',
  'transport': '交通',
  'shopping': '购物',
  'daily': '日常',
  'fun': '娱乐',
  'house': '居家',
  'comm': '通讯',
  'medical': '医疗',
  'edu': '教育',
  'beauty': '美妆',
  'clothes': '服饰',
  'travel': '旅行',
  'fruit': '水果',
  'veggie': '蔬菜',
  'pet': '宠物',
  'digital': '数码',
  'sports': '运动',
  'baby': '母婴',
  'car': '汽车',
  'smoke': '烟酒',
  'office': '办公',
  'repair': '维修',
  'social': '社交',
  'redpacket': '红包',
  'giftmoney': '礼金',
  'donate': '捐赠',
  'other': '其他',
  'salary': '工资',
  'bonus': '奖金',
  'parttime': '兼职',
  'invest': '理财',
  'welfare': '福利',
  'refund': '退款',
  'claim': '报销',
};

/// 一级分类 key → 兜底线性图标。
const Map<String, String> kGroupDefaultMat = <String, String>{
  'food': 'restaurant',
  'transport': 'directions_car',
  'shopping': 'shopping_bag',
  'daily': 'local_mall',
  'fun': 'sports_soccer',
  'house': 'home',
  'comm': 'smartphone',
  'medical': 'local_hospital',
  'edu': 'school',
  'beauty': 'spa',
  'clothes': 'checkroom',
  'travel': 'flight',
  'fruit': 'restaurant',
  'veggie': 'restaurant',
  'pet': 'pets',
  'digital': 'smartphone',
  'sports': 'sports_soccer',
  'baby': 'spa',
  'car': 'directions_car',
  'smoke': 'local_cafe',
  'office': 'work',
  'repair': 'home',
  'social': 'card_giftcard',
  'redpacket': 'card_giftcard',
  'giftmoney': 'card_giftcard',
  'donate': 'card_giftcard',
  'other': 'restaurant',
  'salary': 'account_balance',
  'bonus': 'account_balance',
  'parttime': 'work',
  'invest': 'trending_up',
  'welfare': 'account_balance',
  'refund': 'wallet',
  'claim': 'wallet',
};

/// 细分项名称 → 线性图标 key（按关键词匹配，匹配不到回退到分组默认）。
String _matKeyFor(String name, String groupKey) {
  final n = name.replaceAll(' ', '');
  final rules = <List<String>>[
    ['米饭', 'rice_bowl'], ['米粉', 'ramen_dining'], ['拉面', 'ramen_dining'],
    ['面条', 'ramen_dining'], ['泡面', 'ramen_dining'], ['面食', 'ramen_dining'],
    ['元宵', 'bakery_dining'], ['汤圆', 'bakery_dining'], ['饺子', 'bakery_dining'],
    ['包子', 'bakery_dining'], ['馒头', 'bakery_dining'], ['饭团', 'bakery_dining'],
    ['三明治', 'bakery_dining'], ['面包', 'bakery_dining'], ['牛角', 'bakery_dining'],
    ['鸡蛋', 'egg'], ['煎蛋', 'egg'], ['早餐', 'breakfast_dining'],
    ['午餐', 'lunch_dining'], ['晚餐', 'dinner_dining'], ['夜宵', 'dinner_dining'],
    ['汉堡', 'fastfood'], ['薯条', 'fastfood'], ['爆米花', 'fastfood'],
    ['炸鸡', 'fastfood'], ['快餐', 'fastfood'], ['披萨', 'local_pizza'],
    ['火锅', 'soup_kitchen'], ['烧烤', 'kebab_dining'], ['自助', 'food_bank'],
    ['咖啡', 'local_cafe'], ['奶茶', 'local_cafe'], ['牛奶', 'local_cafe'],
    ['酸奶', 'local_cafe'], ['豆浆', 'local_cafe'], ['可乐', 'water'],
    ['果汁', 'water'], ['酒', 'local_cafe'], ['甜品', 'icecream'],
    ['蛋糕', 'cake'], ['冰淇淋', 'icecream'], ['外卖', 'delivery_dining'],
    ['公交', 'directions_bus'], ['班车', 'directions_bus'],
    ['校车', 'directions_bus'],
    ['地铁', 'train'], ['高铁', 'train'], ['火车', 'train'],
    ['打车', 'directions_car'], ['网约车', 'directions_car'],
    ['出租', 'directions_car'],
    ['代驾', 'directions_car'], ['拼车', 'directions_car'],
    ['租车', 'directions_car'],
    ['加油', 'local_gas_station'], ['充电', 'electric_car'],
    ['停车', 'directions_car'],
    ['飞机', 'flight'], ['机票', 'flight'], ['自行车', 'directions_bike'],
    ['单车', 'directions_bike'], ['电动车', 'two_wheeler'], ['快递', 'local_shipping'],
    ['货运', 'local_shipping'], ['搬家', 'local_shipping'],
    ['服饰', 'checkroom'], ['上衣', 'checkroom'], ['裤子', 'checkroom'],
    ['裙子', 'checkroom'], ['外套', 'checkroom'], ['鞋', 'shopping_bag'],
    ['包包', 'shopping_bag'], ['手机', 'smartphone'], ['数码', 'smartphone'],
    ['电脑', 'laptop'], ['家电', 'tv'], ['家具', 'chair'], ['床品', 'bed'],
    ['房租', 'home'], ['房贷', 'home'], ['水费', 'water'],
    ['清洁', 'cleaning_services'], ['保洁', 'cleaning_services'], ['洗车', 'shower'],
    ['医药', 'local_hospital'], ['医院', 'local_hospital'],
    ['医疗', 'health_and_safety'],
    ['图书', 'menu_book'], ['文具', 'menu_book'], ['培训', 'school'],
    ['运动', 'sports_soccer'], ['健身', 'sports_soccer'], ['宠物', 'pets'],
    ['美妆', 'spa'], ['护肤', 'spa'], ['工资', 'account_balance'],
    ['奖金', 'account_balance'], ['理财', 'trending_up'], ['投资', 'trending_up'],
    ['红包', 'card_giftcard'], ['礼金', 'card_giftcard'], ['礼物', 'card_giftcard'],
    // —— 扩充：覆盖更多细分项，让线性图标也贴合文案 ————
    ['粥', 'soup_kitchen'], ['汤', 'soup_kitchen'], ['米粉', 'ramen_dining'],
    ['寿司', 'restaurant'], ['刺身', 'restaurant'], ['披萨', 'local_pizza'],
    ['甜', 'icecream'], ['冰', 'icecream'], ['水果', 'restaurant'],
    ['蔬菜', 'restaurant'], ['香烟', 'local_cafe'], ['酒', 'local_cafe'],
    ['酒店', 'home'], ['民宿', 'home'], ['旅游', 'flight'], ['门票', 'card_giftcard'],
    ['电影', 'tv'], ['游戏', 'sports_soccer'], ['书', 'menu_book'],
    ['阅读', 'menu_book'],
    ['宠物', 'pets'], ['猫', 'pets'], ['狗', 'pets'], ['母婴', 'spa'], ['奶粉', 'spa'],
    ['化妆', 'spa'], ['美妆', 'spa'], ['护肤', 'spa'], ['理发', 'spa'],
    ['转账', 'account_balance'], ['充值', 'account_balance'], ['提现', 'atm'],
    ['报销', 'wallet'], ['退款', 'wallet'], ['工资', 'account_balance'],
    ['兼职', 'work'], ['副业', 'work'], ['奖金', 'account_balance'],
    ['公积金', 'account_balance'], ['保险', 'health_and_safety'],
  ];
  for (final rule in rules) {
    if (n.contains(rule[0])) return rule[1];
  }
  return kGroupDefaultMat[groupKey] ?? 'restaurant';
}

/// 35 张一级分类彩色插画资产齐备（含工资/奖金/理财/报销等收入类），
/// 因此彩色 Tab 的每个二级分类都能落到一张真正的彩色图片。
const Set<String> kColorArtKeys = <String>{
  'food',
  'transport',
  'shopping',
  'daily',
  'fun',
  'house',
  'comm',
  'medical',
  'edu',
  'beauty',
  'clothes',
  'travel',
  'fruit',
  'veggie',
  'pet',
  'digital',
  'sports',
  'baby',
  'car',
  'smoke',
  'office',
  'repair',
  'social',
  'redpacket',
  'giftmoney',
  'donate',
  'other',
  'salary',
  'bonus',
  'parttime',
  'invest',
  'welfare',
  'refund',
  'claim',
  'transfer',
};

/// 彩色徽章底色：一组柔和、彼此可区分的浅色，按名称稳定分配。
/// 同一分组下不同二级分类会落到不同底色，配合各自的彩色 Emoji，
/// 保证「彩色图标」Tab 每一项都各不相同（原来整组共用一张 cat_*.webp）。
const List<String> kColorBadgeBg = <String>[
  '#FFE0E0',
  '#FFEAD0',
  '#FFF3CE',
  '#E7F4CE',
  '#D8F0E2',
  '#D6F0F0',
  '#D9E9FB',
  '#E2DDFB',
  '#F0DBFA',
  '#FBDCEC',
  '#F2E4D8',
  '#E4E9EE',
];

/// 由名称稳定算出徽章底色下标（同一名称每次都得到同一颜色）。
int _badgeBgIndex(String name) {
  var h = 0;
  for (final r in name.runes) {
    h = (h * 31 + r) & 0x7fffffff;
  }
  return h % kColorBadgeBg.length;
}

/// 细分项的「彩色图标值」：彩色圆角底 + 该项自身的彩色 Emoji。
/// 项目只有 35 张一级分类插画，无法给上百个二级分类各配一张真插画，
/// 旧做法让整组共用一张（早餐/午餐/晚餐都是饭碗），看起来「都一样」。
/// 改为按名称取不同底色的徽章，既保证每项不同、又是彩色，
/// 同时和纯 Emoji Tab（裸字符无底）明显区分。
String colorIconValue(String name, String emoji, String groupKey) {
  final bg = kColorBadgeBg[_badgeBgIndex(name)];
  return 'cbadge:$emoji:$bg';
}

/// 细分项的「线性图标值」：直接从彩色徽章描出（线性 ↔ 彩色逐项一一对应）。
/// - 彩色值 `cbadge:<emoji>:<底色>` → 线性值 `lbadge:<emoji>:<底色>`：
///   同一 Emoji 的描边线稿（`emojiLineAsset`，从彩色图描出的白色线稿）
///   + 同一底色加深的描边圆角底，就是彩色徽章的「白描版」；
/// - 旧值兜底：彩色仍是 cat_*.webp 插画时，用它的描边线稿 cat_*_line.webp。
/// 每一项描的都是自己的 Emoji，不再整组共用一张线稿（解决重复问题）。
String linearIconValue(String colorValue, String groupKey) {
  if (colorValue.startsWith('cbadge:')) {
    final parts = colorValue.split(':');
    final emoji = parts.length > 1 ? parts[1] : '';
    final bg = parts.length > 2 ? parts[2] : '#E8EAF0';
    return 'lbadge:$emoji:$bg';
  }
  final m = RegExp(r'cat_(\w+)\.webp$').firstMatch(colorValue);
  if (m != null) return 'assets/icons/cat_${m.group(1)}_line.webp';
  final key = kColorArtKeys.contains(groupKey) ? groupKey : 'other';
  return 'assets/icons/cat_${key}_line.webp';
}

/// Emoji → 描线资产路径：该 Emoji 彩色图描出的白色线稿（透明底）。
/// 文件名 = 码点小写十六进制用 - 连接（如 🍜 → 1f35c.webp，
/// 🍽️ → 1f37d-fe0f.webp），与生成脚本的命名规则一致。
String emojiLineAsset(String emoji) {
  final cps = emoji.runes.map((r) => r.toRadixString(16)).join('-');
  return 'assets/icons/elin/$cps.webp';
}

/// 构建完整图标库（按现有二级分类词库，一级分类为分组）。
List<IconGroup> buildIconLibrary() {
  final groups = <IconGroup>[];
  for (final entry in kCategorySuggestions.entries) {
    final key = entry.key;
    final label = kIconGroupLabels[key] ?? key;
    final items = entry.value.map((s) {
      final color = colorIconValue(s.name, s.emoji, key);
      return IconItem(s.name, s.emoji, _matKeyFor(s.name, key), color,
          linearIcon: linearIconValue(color, key));
    }).toList();
    groups.add(IconGroup(key, label, items));
  }
  // 通用项作为最后一个分组，保证任何分类都能找到图标
  final common = kGenericSuggestions.map((s) {
    final color = colorIconValue(s.name, s.emoji, 'other');
    return IconItem(s.name, s.emoji, _matKeyFor(s.name, 'other'), color,
        linearIcon: linearIconValue(color, 'other'));
  }).toList();
  groups.add(IconGroup('generic', '通用', common));
  return groups;
}

/// 全局共享图标库（构建一次，选择页复用）。
final List<IconGroup> kIconLibrary = buildIconLibrary();
