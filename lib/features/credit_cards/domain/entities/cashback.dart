import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/utils/money.dart';

/// 香港储蓄卡（借记卡 / 扣账卡）基础消费返现规则。
/// 数据来自银行官网公开的回赠：
/// · 汇丰 Mastercard 扣账卡 0.4%（所有合资格签账）
/// · 中银香港 Mastercard 扣账卡 0.5%，人民币消费 0.8%
///   （0.5% 基础 + 0.3% 人民币推广加码；按签账额整数部分计算）
class DebitCashbackRule {
  /// 规则标识：hsbc / boc
  final String bank;

  /// 展示名称
  final String label;

  /// 基础回赠率，0.004 表示 0.4%
  final double rate;

  /// 人民币消费专用回赠率（为空表示与基础一致）
  final double? rmbRate;

  /// 是否按签账金额的整数部分计算（中银条款）
  final bool wholeUnit;

  const DebitCashbackRule(this.bank, this.label, this.rate,
      {this.rmbRate, this.wholeUnit = false});

  /// 计算单笔返现，四舍五入到分
  num compute(num amount, [String currency = '']) {
    final effective = currency == 'CNY' && rmbRate != null ? rmbRate! : rate;
    final base = wholeUnit ? amount.floorToDouble() : amount.toDouble();
    return round2(base * effective);
  }

  /// 展示用百分比，如 0.4%
  String get rateText {
    final pct = rate * 100;
    final text = pct == pct.roundToDouble() ? pct.toInt().toString() : '$pct';
    return '$text%';
  }
}

/// 根据账户与发卡地区匹配香港储蓄卡返现规则；不匹配返回 null。
DebitCashbackRule? hkDebitCashbackRule(Account? account, String region) {
  if (account == null || account.type != 'fund') return null;
  final bank = '${account.raw['bank'] ?? ''}'.toLowerCase();
  final name = '${account.name} ${account.raw['label'] ?? ''}'.toLowerCase();
  bool has(List<String> keys) =>
      keys.any((k) => bank.contains(k) || name.contains(k));

  final hk = region == 'hk' || name.contains('香港') || bank.contains('香港');
  if (!hk) return null;

  if (has(const ['hsbc', '汇丰', '滙豐'])) {
    return const DebitCashbackRule('hsbc', '汇丰', 0.004);
  }
  if (has(const ['中银', '中銀', 'boc', '中国银行', '中國銀行'])) {
    return const DebitCashbackRule('boc', '中银', 0.005,
        rmbRate: 0.008, wholeUnit: true);
  }
  return null;
}
