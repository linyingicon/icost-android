import 'dart:math' as math;

import 'package:youshu_app/data/models/models.dart';

/// 汇丰 Pulse / 汇丰信用卡的「奖赏钱」规则，折算成 Reward+ 积分账户（rc）。
///
/// 口径：
/// · 1 分 = 1 RewardCash ≈ HK$1
/// · 港币 / 人民币按 1:1 折算
/// · 基础 0.4%：每 HK$250 得 1 分，按账单月净消费总额取整
///   （月内零头累计到下笔，月初清零；与汇丰月结单实际口径一致）
/// · 最红自主奖赏：命中选定类别时额外 2%（合计 2.4%），与内地 2% 同口径
/// · 内地 / 澳门移动支付：额外 2%（按人民币 / 澳门币交易识别）
/// · Travel Guru：外币额外按账户配置的百分比（0–6%）
class RcPoints {
  final num base;
  final num choice;
  final num mainland;
  final num travel;

  /// 中国内地餐饮额外 3%（每月上限 $80）
  final num dining;

  const RcPoints(this.base, this.choice, this.mainland, this.travel,
      [this.dining = 0]);

  num get total => base + choice + mainland + travel + dining;
}

/// 是否参与汇丰 Reward+ 奖赏钱积分计算（Pulse 或其他汇丰信用卡）。
/// 现在的控制入口是 Reward+ 账户编辑页的「积分来源账户」勾选；
/// 这里仍读取遗留的 rcEligible 字段（老数据兼容，界面已不再提供该开关）。
/// 未设置时沿用名称关键词的自动识别。
bool isHsbcRewardsCard(Account? a) {
  if (a == null || a.type != 'credit') return false;
  final explicit = a.raw['rcEligible'];
  if (explicit is bool) return explicit;
  final name = a.name.toLowerCase();
  return name.contains('pulse') ||
      name.contains('汇丰') ||
      name.contains('滙豐') ||
      name.contains('hsbc');
}

/// 类别归属：用于判断是否命中「最红自主奖赏」所选类别
String rcCategoryKey(String categoryName) {
  final n = categoryName;
  if (RegExp(r'餐饮|美食|早餐|午餐|晚餐|餐厅|咖啡|外卖').hasMatch(n)) {
    return 'dining';
  }
  if (RegExp(r'家居|房租|租金|水电|物业').hasMatch(n)) return 'home';
  if (RegExp(r'购物|网购|数码|服饰').hasMatch(n)) return 'shopping';
  if (RegExp(r'娱乐|健身|电影|生活|旅游|旅行').hasMatch(n)) return 'lifestyle';
  return '';
}

/// 计算单笔积分；amount 为折算成港币后的金额。
/// [carryIn] 为同一账单月内、此前累计未凑整的签账零头（港币等值），
/// 基础分按「本月累计签账 + carryIn」每满 HK$250 得 1 分，零头留给本笔之后继续凑整。
/// 月初 carryIn 归零（由调用方按月份分组保证），与汇丰月结单「按整月净消费取整」一致。
RcPoints computeRcPoints({
  required num amount,
  required String currency,
  required String categoryKey,
  required String yourChoice,
  required double travelRate,
  num carryIn = 0,
}) {
  final hkd = amount <= 0 ? 0.0 : amount.toDouble();
  final base = ((carryIn + hkd) / 250).floor();
  final overseas = currency != 'HKD';
  final matched =
      yourChoice == 'overseas' ? overseas : yourChoice == categoryKey;
  final choice = matched ? _round2(hkd * 0.02) : 0;
  final mainland =
      (currency == 'CNY' || currency == 'MOP') ? _round2(hkd * 0.02) : 0.0;
  final travel =
      overseas && travelRate > 0 ? _round2(hkd * travelRate / 100) : 0.0;
  return RcPoints(base.toDouble(), choice.toDouble(), mainland, travel);
}

/// 中国内地餐饮额外 3%：需当月内地累计签账满 HK$1,200，每月上限 80 分，
/// 推广期至 2026-12-31（以官网当期条款为准）。
num rcDiningPoints({
  required num amount,
  required String currency,
  required String categoryKey,
  required num monthMainlandSpend,
  required num usedPoints,
  num capPoints = 80,
  num minSpend = 1200,
  String endDate = '2026-12-31',
  String date = '',
}) {
  if (currency != 'CNY' || categoryKey != 'dining') return 0;
  if (date.isNotEmpty && date.compareTo(endDate) > 0) return 0;
  if (monthMainlandSpend < minSpend) return 0;
  final remaining = capPoints - usedPoints;
  if (remaining <= 0) return 0;
  return _round2(math.min(amount * 0.03, remaining));
}

double _round2(num v) => (v * 100).roundToDouble() / 100;

/// 精确积分 → 真正能进 Reward+ 余额的整数分。
///
/// 汇丰按整数分记账：一笔消费算出来的 296.6 分只入 296 分，
/// 剩下的 0.6 分作为零头结转到下一笔一起凑整。所有「到账 / 可入账」
/// 口径都必须过这一层，避免 215.6 / 174.00 这种半截分落账。
double rcIntegralPoints(num exact) {
  if (exact <= 0) return 0;
  return (exact.toDouble() + 1e-9).floorToDouble();
}

/// 积分到账日：工作日次日；周末消费等到下一个工作日再加一天。
String rcPostDay(DateTime date) {
  bool weekend(DateTime d) =>
      d.weekday == DateTime.saturday || d.weekday == DateTime.sunday;
  var d = DateTime(date.year, date.month, date.day);
  final fromWeekend = weekend(d);
  d = d.add(const Duration(days: 1));
  while (weekend(d)) {
    d = d.add(const Duration(days: 1));
  }
  if (fromWeekend) d = d.add(const Duration(days: 1));
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '${d.year}-$m-$day';
}
