/// 信用卡「同银行共享额度」辅助逻辑（纯 Dart，便于单测）。
///
/// 场景：已有一张中信银行信用卡，再添加第二张中信卡时，询问是否共享
/// 额度 / 账单日 / 还款日。选「共享」则带出现有卡的信息并加入同一个
/// limitGroup；选「不共享」则留空手填，各自独立。
library;

import 'package:youshu_app/data/models/models.dart';

/// 从银行选择器的 preset 中取银行名（如「中信银行」）。
/// preset 优先用 label；没有 label 时从 name 去掉「信用卡 / 储蓄卡」后缀。
String bankNameFromPreset(Map<String, String>? preset) {
  if (preset == null) return '';
  final label = (preset['label'] ?? '').trim();
  if (label.isNotEmpty) return label;
  final name = (preset['name'] ?? '').trim();
  return name.replaceAll(RegExp(r'(信用卡|储蓄卡)\s*$'), '').trim();
}

/// 判断一张信用卡是否属于指定银行：名字或 typeName 含银行名。
bool isSameBank(Account card, String bankName) {
  if (bankName.trim().isEmpty) return false;
  final b = bankName.trim();
  final name = '${card.name} ${card.raw['typeName'] ?? ''}';
  return name.contains(b);
}

/// 在已有账户中找同银行的信用卡（可排除某张，避免编辑时匹配到自己）。
/// 返回第一张（最早的）匹配卡，作为「带出额度/账单日/还款日」的来源。
Account? findSameBankCreditCard(
  Iterable<Account> accounts,
  String bankName, {
  String? excludeId,
}) {
  if (bankName.trim().isEmpty) return null;
  for (final a in accounts) {
    if (a.type != 'credit') continue;
    if (excludeId != null && a.id == excludeId) continue;
    if (isSameBank(a, bankName)) return a;
  }
  return null;
}

/// 同银行的所有信用卡（含隐藏卡，额度共享与隐藏无关）。
List<Account> sameBankCreditCards(
  Iterable<Account> accounts,
  String bankName, {
  String? excludeId,
}) {
  if (bankName.trim().isEmpty) return const [];
  return accounts.where((a) {
    if (a.type != 'credit') return false;
    if (excludeId != null && a.id == excludeId) return false;
    return isSameBank(a, bankName);
  }).toList();
}

/// 共享额度组名：直接用银行名，用户在账户详情能看到「共享额度 · 中信银行」。
/// 若该银行已有卡设过自定义组名，则沿用那个组名，保证新旧卡真正进同一组。
String shareGroupFor(
  Iterable<Account> accounts,
  String bankName, {
  String? excludeId,
}) {
  // 优先复用同银行已有卡上已设置的共享组名
  for (final a
      in sameBankCreditCards(accounts, bankName, excludeId: excludeId)) {
    final g = a.limitGroup.trim();
    if (g.isNotEmpty) return g;
  }
  return bankName.trim();
}

/// 选共享保存新卡后，返回需要被并入新卡共享组的已有同银行信用卡 id。
/// 新卡自身（newCardId）会被排除，group 为空时不联动。
List<String> accountsToRegroup(
  Iterable<Account> accounts,
  String bankName,
  String newCardId,
) {
  if (bankName.trim().isEmpty) return const [];
  return accounts
      .where((a) =>
          a.id != newCardId && a.type == 'credit' && isSameBank(a, bankName))
      .map((a) => a.id)
      .toList();
}

/// 从来源卡提取要带出的共享信息。
class CreditShareInfo {
  final String group;
  final num limit;
  final num billDay;
  final num dueDay;

  const CreditShareInfo({
    required this.group,
    required this.limit,
    required this.billDay,
    required this.dueDay,
  });

  factory CreditShareInfo.fromCard(Account card, String group) {
    // 额度可能存顶层 limit（老卡）或 limits 按币种（新卡），取主币种那份
    num limit = card.topLevelLimit ?? 0;
    if (limit == 0) {
      final limits = card.limits;
      if (limits != null && limits.isNotEmpty) {
        limit = limits[card.currency] ?? limits.values.first;
      }
    }
    return CreditShareInfo(
      group: group,
      limit: limit,
      billDay: card.billDay,
      dueDay: card.dueDay,
    );
  }
}
