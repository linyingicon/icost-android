import 'dart:math' as math;

import 'package:youshu_app/data/models/models.dart';

/// 汇丰 Pulse / 汇丰信用卡的「奖赏钱」规则，折算成 Reward+ 积分账户（rc）。
///
/// 口径：
/// · 1 分 = 1 RewardCash ≈ HK$1
/// · 港币 / 人民币按 1:1 折算
/// · 基础 0.4%：每 HK$250 得 1 分，按账单月净消费总额取整
///   （月内零头累计到下笔，月初清零；与汇丰月结单实际口径一致）
/// · 最红自主奖赏：命中选定类别时额外 2%（合计 2.4%），与内地加码同口径
/// · 内地 / 澳门移动支付：2026 年及之前额外 2%（每半年首 HK$80,000 封顶）
/// · 2027 特别奖赏：额外 2.6%，须先在 Reward+ 登记（登记日及之后交易）、
///   每历月合资格签账先满 CNY3,000，超出部分才按 2.6% 计分，每月封顶 100 分
///   （次月重置、不结转）；只认二维码（Reward+ / 云闪付）与 Apple Pay，
///   微信 / 支付宝直接绑卡、实体刷卡与港币本地签账不计
/// · Travel Guru：外币额外按账户配置的百分比（0–6%）
///
/// 2027 新规（2027-01-01 起）：最红自主奖赏仍最高 2.4%（全年首 HK$100,000
/// 合资格签账）；与内地特别奖赏叠加，达标后边际合计最高 5%。

/// 内地 / 澳门合资格二维码 / 流动支付加码：2026 年 2%，2027-01-01 起 2.6%。
const double kRcMainlandRate2026 = 0.02;
const double kRcMainlandRate2027 = 0.026;

/// 2027 特别奖赏：每历月先刷满 CNY3,000，超出部分才按 2.6% 计分。
const double kRcMainland2027MonthlyThreshold = 3000;

/// 2027 特别奖赏：每月封顶 $100「奖赏钱」（次月重置、不结转）。
const double kRcMainland2027MonthlyCapPoints = 100;

/// 指定消费日期适用的内地 / 澳门加码比例（2027-01-01 起 2.6%，此前 2%）。
double rcMainlandRateForDate(DateTime date) =>
    date.year >= 2027 ? kRcMainlandRate2027 : kRcMainlandRate2026;

/// 指定年份适用的内地 / 澳门加码比例（年度汇总文案用）。
double rcMainlandRateForYear(int year) =>
    year >= 2027 ? kRcMainlandRate2027 : kRcMainlandRate2026;

/// 比例转百分比文案：0.02 → '2'，0.026 → '2.6'。
String rcRateText(double rate) {
  final pct = rate * 100;
  return (pct - pct.roundToDouble()).abs() < 1e-9
      ? '${pct.round()}'
      : pct.toStringAsFixed(1);
}

/// 账户年度额度卡的档位标题：2026 年及之前叫「加码」，2027 起为「特别奖赏」。
String rcMainlandTierTitle(int year) {
  final rate = rcRateText(rcMainlandRateForYear(year));
  return year >= 2027 ? '内地 / 澳门特别奖赏 $rate%' : '内地 / 澳门加码 $rate%';
}

/// 2027 特别奖赏只认二维码（Reward+ / 云闪付）与流动电话付款（Apple Pay）：
/// 微信 / 支付宝直接绑卡、实体刷卡等一概不计入门槛也不享 2.6%。
bool rcMainland2027ChannelOk(String channel) =>
    channel == 'applepay' || channel == 'unionpay_qr';

/// 2027 特别奖赏是否已在 Reward+ 登记：登记当日及之后的交易才算。
bool rcMainland2027Registered(Account? rc, String dateYmd) {
  final reg = '${rc?.raw['rcMainland2027RegDate'] ?? ''}'.trim();
  if (reg.isEmpty) return false;
  final d = dateYmd.length >= 10 ? dateYmd.substring(0, 10) : dateYmd;
  if (d.length < 10) return false;
  return d.compareTo(reg) >= 0;
}

/// 2027 内地 / 澳门特别奖赏单笔积分：
/// 每历月合资格签账先扣 CNY3,000 门槛，仅超出部分按 [rate] 计分；
/// 每月累计积分封顶 [capPoints]（100 分），次月重置、不结转。
/// [usedEligible] / [usedPoints] 为同账户、同历月内排在本笔之前的累计值。
double rcMainland2027Points({
  required num eligible,
  required num usedEligible,
  required num usedPoints,
  double rate = kRcMainlandRate2027,
  double threshold = kRcMainland2027MonthlyThreshold,
  double capPoints = kRcMainland2027MonthlyCapPoints,
}) {
  if (eligible <= 0) return 0;
  final before = math.max(0.0, usedEligible - threshold);
  final after = math.max(0.0, usedEligible + eligible - threshold);
  final over = after - before;
  if (over <= 0) return 0;
  final remain = math.max(0.0, capPoints - usedPoints);
  if (remain <= 0) return 0;
  return _round2(math.min(_round2(over * rate), remain));
}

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
  double mainlandRate = kRcMainlandRate2026,
}) {
  final hkd = amount <= 0 ? 0.0 : amount.toDouble();
  final base = ((carryIn + hkd) / 250).floor();
  final overseas = currency != 'HKD';
  final matched =
      yourChoice == 'overseas' ? overseas : yourChoice == categoryKey;
  final choice = matched ? _round2(hkd * 0.02) : 0;
  final mainland = (currency == 'CNY' || currency == 'MOP')
      ? _round2(hkd * mainlandRate)
      : 0.0;
  final travel =
      overseas && travelRate > 0 ? _round2(hkd * travelRate / 100) : 0.0;
  return RcPoints(base.toDouble(), choice.toDouble(), mainland, travel);
}

/// 中国内地餐饮额外 3%：需当月内地累计签账满 HK$1,200，每月上限 80 分。
/// 当前按 3% 延续到 2027-12-31（2027 年细则先如此，后续再按官网条款完善）。
num rcDiningPoints({
  required num amount,
  required String currency,
  required String categoryKey,
  required num monthMainlandSpend,
  required num usedPoints,
  num capPoints = 80,
  num minSpend = 1200,
  String endDate = '2027-12-31',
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
