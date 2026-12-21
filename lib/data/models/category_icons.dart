import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/models/icon_library.dart'
    show colorIconValue, linearIconValue, kIconLibrary;

/// 分类名称 → 内置图标（assets/icons/cat_*.webp）
///
/// 默认分类在示例数据里是写死图标的，早期有几处和名称对不上
/// （例如「咖啡」用了水果图、「快递」用了办公图）。
/// 这里按名称统一给出最贴切的图标，渲染与迁移都以它为准。
const Map<String, String> kCategoryIconByName = {
  // 餐饮
  '餐饮': 'food', '早餐': 'food', '午餐': 'food', '晚餐': 'food', '咖啡': 'food',
  '夜宵': 'food', '零食': 'food',
  // 交通
  '交通': 'transport', '地铁': 'transport', '公交': 'transport', '打车': 'car',
  '加油': 'car', '停车': 'car', '洗车': 'car', '旅行交通': 'transport', '快递': 'transport',
  // 购物
  '购物': 'shopping', '超市': 'shopping', '日用': 'daily', '服饰': 'clothes',
  '数码': 'digital', '二手转卖': 'shopping',
  // 娱乐
  '娱乐': 'fun', '电影': 'fun', 'KTV': 'fun', '游戏': 'fun', '演唱会': 'fun',
  '会员订阅': 'fun', '玩具': 'fun',
  // 居家
  '居家': 'house', '房租': 'house', '水费': 'house', '电费': 'house', '燃气': 'house',
  '物业费': 'house', '家政': 'daily', '保洁': 'daily', '房屋装修': 'house',
  // 通讯
  '通讯': 'comm', '话费': 'comm', '宽带': 'comm', '流量': 'comm',
  // 医疗
  '医疗': 'medical', '挂号': 'medical', '药品': 'medical', '体检': 'medical',
  '牙科': 'medical', '宠物医疗': 'pet',
  // 教育
  '教育': 'edu', '学费': 'edu', '培训': 'edu', '书籍': 'edu', '考试': 'edu',
  '学习进修': 'edu', '网课': 'edu', '助学': 'edu',
  // 宠物
  '宠物': 'pet', '宠物粮食': 'pet', '宠物用品': 'pet', '宠物美容': 'pet',
  // 旅行
  '旅行': 'travel', '机票': 'travel', '酒店': 'travel', '门票': 'travel',
  // 运动
  '运动': 'sports', '健身': 'sports', '运动装备': 'sports', '球类': 'sports',
  '游泳': 'sports',
  // 人情社交
  '人情社交': 'social', '礼物': 'social', '请客': 'social', '捐款': 'donate',
  '红包': 'redpacket',
  // 美容
  '美容': 'beauty', '护肤': 'beauty', '美发': 'beauty', '美妆': 'beauty',
  '美甲': 'beauty',
  // 烟酒 / 办公 / 投资
  '烟酒': 'smoke', '香烟': 'smoke', '酒水': 'smoke',
  '办公': 'office', '办公用品': 'office', '打印': 'office',
  '投资理财': 'invest', '基金': 'invest', '股票': 'invest', '保险': 'invest',
  '理财': 'invest',
  // 母婴
  '母婴': 'baby', '奶粉': 'baby', '尿布': 'baby', '童装': 'clothes',
  // 水果
  '水果零食': 'fruit', '水果': 'fruit', '坚果': 'fruit',
  // 维修
  '居家维修': 'repair', '家电维修': 'repair', '保养': 'repair',
  // 公益
  '公益捐赠': 'donate',
  // 收入
  '工资': 'salary', '基本工资': 'salary', '加班费': 'salary', '奖金': 'bonus',
  '补贴': 'welfare',
  '退款': 'refund', '购物退款': 'refund', '订单退款': 'refund', '退货款': 'refund',
  '其他': 'other', '意外所得': 'giftmoney',
  '兼职收入': 'parttime', '副业': 'parttime', '零工': 'parttime', '稿费': 'parttime',
  '理财收益': 'invest', '基金收益': 'invest', '股票收益': 'invest', '利息': 'invest',
  '租金收入': 'house', '房屋租金': 'house', '车位租金': 'car',
  '红包礼金': 'redpacket', '礼金': 'giftmoney',
  '报销款': 'claim', '差旅报销': 'claim', '医疗费用报销': 'claim',
  // 转账
  '转账': 'transfer',
};

/// 名称对应的图标 key；没有约定时返回空串。
String categoryIconKeyFor(String name) =>
    kCategoryIconByName[name.trim()] ?? '';

/// 名称对应的默认图标路径（旧版彩色插画 cat_*.webp）。
/// 仅用于迁移识别「用户没换过的旧默认图标」，新装 / 新建一律走 [categoryLinearIconFor]。
String categoryIconFor(String name) {
  final key = categoryIconKeyFor(name);
  return key.isEmpty ? '' : 'assets/icons/cat_$key.webp';
}

/// 少数默认分类名在细分词库里没有精确项，这里补一组贴切的 Emoji，
/// 保证每个内置默认分类都能落到一个语义合适的新线性图标。
const Map<String, String> kExtraDefaultEmoji = <String, String>{
  '转账': '💳',
  '日用': '🧻',
  '家政': '🧹',
  '汽车': '🚗',
  '意外所得': '🎁',
};

/// 名称 → 一级分组 key（词库里没有精确项时，按约定的 icon key 回退）。
String _groupKeyForName(String name) => categoryIconKeyFor(name);

/// 名称对应的「新线性图标」值（图标选择器「线性图标」Tab 的 lbadge 格式）。
/// 按该分类自身的 Emoji + 名称稳定底色生成，与选择器里逐项渲染完全一致：
/// 同组不同分类因 Emoji / 底色不同而图标各异，不再整组共用一张插画。
///
/// 返回空串表示该名称无法映射（用户自定义且无约定），调用方应保留原图标。
String categoryLinearIconFor(String name) {
  final n = name.trim();
  if (n.isEmpty) return '';

  // 1) 细分词库精确匹配：拿到该项自身 Emoji 与所属分组 key
  for (final g in kIconLibrary) {
    for (final it in g.items) {
      if (it.name == n) {
        return linearIconValue(colorIconValue(n, it.emoji, g.key), g.key);
      }
    }
  }
  // 2) 少量内置名补 Emoji
  final extra = kExtraDefaultEmoji[n];
  if (extra != null) {
    final key = _groupKeyForName(n).isEmpty ? 'other' : _groupKeyForName(n);
    return linearIconValue(colorIconValue(n, extra, key), key);
  }
  // 3) 按约定 key 回退到该分组首个细分项的 Emoji（如「交通」→ 公交 🚌）
  final key = _groupKeyForName(n);
  if (key.isNotEmpty) {
    for (final g in kIconLibrary) {
      if (g.key != key || g.items.isEmpty) continue;
      return linearIconValue(colorIconValue(n, g.items.first.emoji, key), key);
    }
  }
  return '';
}

/// 把已有分类里「名称与图标对不上」的图标改正，返回是否改过。
/// 只处理名称在约定表里的分类，用户自定义名称不受影响。
bool normalizeCategoryIcons(IcostState state) {
  final list = state.raw['categories'];
  if (list is! List) return false;
  var changed = false;
  for (final e in list) {
    if (e is! Map) continue;
    final want = categoryLinearIconFor('${e['name'] ?? ''}');
    if (want.isEmpty || '${e['icon'] ?? ''}' == want) continue;
    e['icon'] = want;
    changed = true;
  }
  return changed;
}

/// 一次性迁移：把仍是旧版彩色插画（cat_*.webp）的内置默认分类图标升级为新线性图标。
/// 只处理「当前图标恰好是该分类的旧默认彩色插画」的项——说明是系统默认、用户没换过；
/// 用户手动选的其它图标（含 emoji / 彩色徽章 / 自己挑的线性线稿）一律不动。
/// 返回是否改过。
bool linearizeDefaultCategoryIcons(IcostState state) {
  final list = state.raw['categories'];
  if (list is! List) return false;
  var changed = false;
  for (final e in list) {
    if (e is! Map) continue;
    final name = '${e['name'] ?? ''}';
    final cur = '${e['icon'] ?? ''}';
    // 仅当当前正是该分类的旧默认彩色插画时才升级；其余视为用户自选，保留。
    final oldDefault = categoryIconFor(name);
    if (oldDefault.isEmpty || cur != oldDefault) continue;
    final linear = categoryLinearIconFor(name);
    if (linear.isEmpty || linear == cur) continue;
    e['icon'] = linear;
    changed = true;
  }
  return changed;
}

/// 按名称自动生成语义贴切的线性徽章图标（lbadge:emoji:底色）。
/// 先按内置分类词库匹配；未命中时按名称关键词选 Emoji，最后回退票据图标。
/// 用于分类缺失的自动流水，避免统一落到默认「餐饮」分类上。
String autoCategoryIconFor(String name) {
  final n = name.trim();
  if (n.isEmpty) return '';
  final known = categoryLinearIconFor(n);
  if (known.isNotEmpty) return known;
  const rules = <List<String>>[
    ['⚡', '充电', '电费', '电动车'],
    ['↩️', '退回', '退款', '返还', '撤销'],
    ['💳', '押金', '充值', '转账', '还款', '提现', '银行卡'],
    ['💰', '卖券', '收款', '收入', '工资', '奖金', '返现', '红包', '理财', '基金', '股票', '利息'],
    ['🧾', '报销', '手续费', '账单', '支出'],
    [
      '🍽️',
      '餐饮',
      '早餐',
      '午餐',
      '晚餐',
      '夜宵',
      '饭',
      '咖啡',
      '奶茶',
      '外卖',
      '零食',
      '水果',
      '火锅',
      '烧烤',
      '面包'
    ],
    ['🚗', '交通', '地铁', '公交', '打车', '停车', '加油', '机票', '高铁', '火车', '单车', '汽车'],
    ['🛍️', '购物', '超市', '服饰', '数码', '日用', '淘宝', '京东', '网购', '鞋', '包'],
    ['🏠', '房租', '物业', '水电', '燃气', '居家', '住房', '家具', '家电'],
    ['🏥', '医疗', '医院', '药', '体检', '挂号'],
    ['📚', '教育', '书', '课程', '培训', '考试', '学费'],
    ['📱', '通讯', '话费', '宽带', '流量'],
    ['🎬', '娱乐', '电影', '游戏', 'KTV', '演唱会', '会员'],
    ['🐾', '宠物', '猫', '狗'],
    ['🏃', '运动', '健身', '球'],
    ['✈️', '旅行', '旅游', '酒店', '民宿', '门票'],
    ['🛡️', '保险', '社保', '公积金'],
    ['🎁', '礼物', '礼金', '人情', '红包'],
    ['👶', '母婴', '奶粉', '尿布', '童装'],
    ['💄', '美妆', '美容', '护肤', '美发'],
    ['📞', '电话', '通讯'],
  ];
  var emoji = '🧾';
  for (final rule in rules) {
    for (var i = 1; i < rule.length; i++) {
      if (n.contains(rule[i])) {
        emoji = rule[0];
        break;
      }
    }
    if (emoji != '🧾') break;
  }
  final color = colorIconValue(n, emoji, 'generic');
  return linearIconValue(color, 'generic');
}
