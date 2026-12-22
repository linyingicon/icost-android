import 'package:youshu_app/data/models/category_icons.dart'
    show autoCategoryIconFor, categoryLinearIconFor;
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

/// 一条账单在列表 / 详情里的统一「面貌」：名称、图标资源、颜色。
///
/// 「余额调整」「账户创建」是系统生成的账单，账单页、账户详情、账单详情
/// 三处必须长一样，所以统一从这里取，不再各页各写一套判断。
/// 储蓄卡 / 现金账户（fund、recharge 等非负债账户）转入信用卡的转账，
/// 本质是信用卡还款，统一按「还款」显示。
/// 信用卡 → 信用卡、信用卡 → 储蓄卡（溢缴款转出）都不算还款。
bool isRepaymentTransfer(Store store, Record r) {
  if (r.type != 'transfer') return false;
  final to = store.account(r.toAccountId);
  if (to == null || to.type != 'credit') return false;
  final from = store.account(r.accountId);
  // 转出方是信用卡（或负债账户）时不算还款，避免卡间互转被误判
  if (from != null && (from.type == 'credit' || from.type == 'payable')) {
    return false;
  }
  return true;
}

class RecordFace {
  const RecordFace({
    required this.name,
    required this.icon,
    required this.color,
    this.isSystem = false,
  });

  final String name;
  final String icon; // lbadge:<emoji>:<底色>，与分类线性图标同风格；可为空
  final String color; // #RRGGBB
  final bool isSystem;
}

RecordFace recordFace(Store store, Record r) {
  // RC 积分：待到账显示预计值，到账后显示入账记录。
  if (r.raw['rcCreditRecord'] == true) {
    final pending = r.raw['rcPendingRecord'] == true;
    return RecordFace(
      name: pending ? 'RC 预计积分' : 'RC 积分入账',
      icon: 'lbadge:🎁:#FCE8E6',
      color: '#E0473C',
      isSystem: true,
    );
  }
  // 股票当日盈亏：系统自动生成，名称固定、不允许编辑
  // （addRecord 会把 extra 里的键直接写到记录顶层，这里两种位置都兼容）
  if (r.raw['stockPnl'] == true || r.extra['stockPnl'] == true) {
    return RecordFace(
      name: r.note.isEmpty ? '股票当日盈亏' : r.note,
      icon: 'lbadge:📈:#E8EDF8',
      color: '#3F4F7A',
      isSystem: true,
    );
  }
  // 手续费 / 优惠 / 换汇损益：由主账单拆分出的独立账单，统一名称与线性图标，
  // 避免落到默认分类上显示成「餐饮」，也不再留旧版彩色插画。
  if (r.raw['companionOf'] != null) {
    final isFee = r.note == '手续费';
    final isFxPnl = r.raw['fxPnl'] == true;
    return RecordFace(
      name: r.note.isEmpty ? (isFee ? '手续费' : '优惠') : r.note,
      icon: isFxPnl
          ? 'lbadge:💰:#E7F4CE'
          : (isFee ? 'lbadge:🧾:#E3E7F7' : 'lbadge:🎟️:#D6F0F0'),
      color: isFee ? '#7C8DB5' : '#1E9E63',
    );
  }
  // 权益转卖流水：押金充值/退回（周转）、充电自付、卖券收款。
  // 名称用生成时写入的 benefitLabel，图标按角色取 App 的 lbadge 图标，
  // 这样权益流水混在账单里一眼可辨，且不依赖 state.categories 里的分类。
  if (r.isBenefitFlow) {
    final role = r.benefitRole;
    final label = r.benefitLabel.isNotEmpty
        ? r.benefitLabel
        : (role == 'sale'
            ? '卖券收款'
            : (role == 'purchase'
                ? '购买券包'
                : (role == 'self_use' ? '自用消费' : '权益')));
    String icon;
    String color;
    switch (role) {
      case 'purchase':
        icon = 'lbadge:🧾:#E3E7F7';
        color = '#5C6BC0';
        break;
      case 'self_use':
        icon = 'lbadge:🎫:#FDE8D8';
        color = '#E8833A';
        break;
      case 'deposit_out':
        icon = 'lbadge:💳:#D9E9FB';
        color = '#7C8DB5';
        break;
      case 'deposit_in':
        icon = 'lbadge:↩️:#D6F0F0';
        color = '#7C8DB5';
        break;
      case 'charge':
        icon = 'lbadge:⚡:#F0DBFA';
        color = '#E8833A';
        break;
      case 'sale':
      default:
        icon = 'lbadge:💰:#E7F4CE';
        color = '#1E9E63';
        break;
    }
    return RecordFace(name: label, icon: icon, color: color);
  }
  if (store.isSystemRecord(r)) {
    final isAdjust = r.note != '账户创建';
    Category? other;
    for (final c in store.state.categories) {
      if (c.type == 'income' && (c.id == 'other' || c.name == '其他')) {
        other = c;
        break;
      }
    }
    final otherIcon = other?.icon ?? '';
    // 分类表若仍是旧版 cat_*.webp 插画，系统账单不跟着沿用，统一走线性图标
    final adjustIcon = otherIcon.isEmpty || otherIcon.endsWith('.webp')
        ? categoryLinearIconFor('其他')
        : otherIcon;
    return RecordFace(
      name: isAdjust ? '余额调整' : '账户创建',
      icon: isAdjust ? adjustIcon : 'lbadge:🎁:#FCE8E6',
      color: (isAdjust && other != null && other.color.isNotEmpty)
          ? other.color
          : '#34A853',
      isSystem: true,
    );
  }
  if (r.type == 'transfer') {
    // 储蓄卡/现金账户 → 信用卡：本质是还款，统一显示为「还款」。
    // 信用卡 → 信用卡、信用卡 → 储蓄卡仍是普通转账，不在此列。
    if (isRepaymentTransfer(store, r)) {
      return const RecordFace(
          name: '还款', icon: 'lbadge:💳:#D9E9FB', color: '#7C8DB5');
    }
    return const RecordFace(
        name: '转账', icon: 'lbadge:💳:#D9E9FB', color: '#7C8DB5');
  }
  // 分类必须精确命中：store.category() 找不到时会兜底第一个分类（通常为餐饮），
  // 导致系统自动生成的报销、权益押金/充电/卖券等流水图标和名称全变成餐饮。
  final cat = r.catId.isEmpty ? null : store.state.categoryById[r.catId];
  if (cat != null) {
    return RecordFace(
      name: cat.name,
      icon: cat.icon,
      color: cat.color.isNotEmpty ? cat.color : '#7C8DB5',
    );
  }
  final rawName = r.note.trim();
  final shortName = rawName.isEmpty
      ? (r.type == 'income'
          ? '收入'
          : r.type == 'transfer'
              ? '转账'
              : '支出')
      : rawName.split(' · ').first.trim();
  final name =
      shortName.isEmpty ? (r.type == 'income' ? '收入' : '支出') : shortName;
  return RecordFace(
    name: name,
    icon: autoCategoryIconFor(name),
    color: r.type == 'income'
        ? '#1E9E63'
        : r.type == 'transfer'
            ? '#7C8DB5'
            : '#E8833A',
  );
}
