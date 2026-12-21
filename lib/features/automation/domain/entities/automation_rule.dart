/// P2 F1：自动化规则实体（优先级 / 启停 / 条件 / 动作）。
///
/// 规则存在 payload `automationRules` 列表中，每条：
/// `{id, name, priority, enabled, conditions:{...}, actions:{...}}`。
/// 条件：
/// - `type`: 'expense' / 'income' / 'transfer'，空 = 不限
/// - `noteKeywords`: 逗号分隔，备注包含任意一个即命中（空 = 不限）
/// - `minAmount` / `maxAmount`: 金额区间（含端点，空 = 不限）
/// - `accountId`: 付款 / 转入账户匹配
/// - `categoryId`: 分类匹配
/// 动作：
/// - `setCategoryId`: 改分类
/// - `addTagIds`（或 `tagId`）: 追加标签
/// - `excludeFromStats`: 是否排除统计
/// - `excludeFromBudget`: 是否排除预算
library;

import 'package:youshu_app/data/models/models.dart';

class AutomationRule {
  final Map<String, dynamic> raw;
  AutomationRule(this.raw);

  factory AutomationRule.fromJson(Map<String, dynamic> j) =>
      AutomationRule(Map<String, dynamic>.from(j));

  String get id => '${raw['id'] ?? ''}';
  String get name {
    final n = '${raw['name'] ?? ''}'.trim();
    return n.isEmpty ? '未命名规则' : n;
  }

  int get priority => raw['priority'] is num
      ? (raw['priority'] as num).toInt()
      : int.tryParse('${raw['priority'] ?? 100}') ?? 100;
  bool get enabled => raw['enabled'] != false;

  Map<String, dynamic> get conditions {
    final v = raw['conditions'];
    if (v is Map<String, dynamic>) return v;
    if (v is Map) return Map<String, dynamic>.from(v);
    return const {};
  }

  Map<String, dynamic> get actions {
    final v = raw['actions'];
    if (v is Map<String, dynamic>) return v;
    if (v is Map) return Map<String, dynamic>.from(v);
    return const {};
  }

  List<String> get noteKeywords => '${conditions['noteKeywords'] ?? ''}'
      .split(RegExp(r'[,，;；]'))
      .map((s) => s.trim().toLowerCase())
      .where((s) => s.isNotEmpty)
      .toList();

  num? _num(dynamic v) {
    if (v == null || '$v'.trim().isEmpty) return null;
    final n = v is num ? v : num.tryParse('$v');
    return n;
  }

  /// 条件是否命中该笔账单（账单须已有 id / 金额 / 备注 / 账户等字段）。
  bool matches(Record r) {
    final c = conditions;
    final type = '${c['type'] ?? ''}'.trim();
    if (type.isNotEmpty && type != 'all' && type != r.type) return false;
    final kws = noteKeywords;
    if (kws.isNotEmpty) {
      final note = r.note.toLowerCase();
      if (!kws.any(note.contains)) return false;
    }
    final minV = _num(c['minAmount']);
    final maxV = _num(c['maxAmount']);
    final amount = r.amount.toDouble();
    if (minV != null && amount < minV) return false;
    if (maxV != null && maxV > 0 && amount > maxV) return false;
    final acc = '${c['accountId'] ?? ''}'.trim();
    if (acc.isNotEmpty && r.accountId != acc && r.toAccountId != acc) {
      return false;
    }
    final cat = '${c['categoryId'] ?? ''}'.trim();
    if (cat.isNotEmpty && r.catId != cat) return false;
    return true;
  }

  /// 动作的可读摘要（执行日志 / 规则列表展示）。
  String get actionSummary {
    final a = actions;
    final parts = <String>[];
    final cat = '${a['setCategoryId'] ?? ''}'.trim();
    if (cat.isNotEmpty) parts.add('分类→$cat');
    final tags = <String>[];
    if (a['addTagIds'] is List) {
      for (final t in a['addTagIds'] as List) {
        if ('$t'.trim().isNotEmpty) tags.add('$t');
      }
    }
    final single = '${a['tagId'] ?? ''}'.trim();
    if (single.isNotEmpty && !tags.contains(single)) tags.add(single);
    if (tags.isNotEmpty) parts.add('标签→${tags.join('/')}');
    if (a['excludeFromStats'] is bool) {
      parts.add(a['excludeFromStats'] == true ? '排除统计' : '计入统计');
    }
    if (a['excludeFromBudget'] is bool) {
      parts.add(a['excludeFromBudget'] == true ? '排除预算' : '计入预算');
    }
    return parts.isEmpty ? '无动作' : parts.join('，');
  }

  Map<String, dynamic> toJson() => Map<String, dynamic>.from(raw);
}
