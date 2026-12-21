part of 'store.dart';

/// P2 F1 / F2：自动化规则表与执行日志。
///
/// 规则列表保存在 `state.raw['automationRules']`，执行日志保存在
/// `state.raw['automationRuns']`（payload 内 JSON，随备份/同步走，
/// 不改 SQLite 表结构，旧数据无字段时按空列表兼容）。
extension StoreAutomationRules on Store {
  List<Map<String, dynamic>> _ruleMaps() {
    final v = state.raw['automationRules'];
    if (v is! List) return <Map<String, dynamic>>[];
    return <Map<String, dynamic>>[
      for (final e in v)
        if (e is Map) Map<String, dynamic>.from(e)
    ];
  }

  /// 全部规则：按优先级从高到低排序（同优先级保持添加顺序）。
  List<AutomationRule> automationRules() {
    final list = <({int idx, AutomationRule r})>[];
    final maps = _ruleMaps();
    for (var i = 0; i < maps.length; i++) {
      list.add((idx: i, r: AutomationRule(maps[i])));
    }
    list.sort((a, b) {
      final p = b.r.priority.compareTo(a.r.priority);
      return p != 0 ? p : a.idx.compareTo(b.idx);
    });
    return [for (final e in list) e.r];
  }

  /// 新增 / 更新规则（同 id 覆盖）；priority 缺省时排在最后。
  void setAutomationRule(Map<String, dynamic> rule) {
    final list = _ruleMaps();
    var id = '${rule['id'] ?? ''}'.trim();
    if (id.isEmpty) {
      id = 'ar${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    }
    final existIdx = list.indexWhere((e) => '${e['id']}' == id);
    final merged = <String, dynamic>{
      if (existIdx >= 0) ...list[existIdx],
      ...rule,
      'id': id,
    };
    if (merged['priority'] == null) {
      var minP = 100;
      for (final m in list) {
        final p = int.tryParse('${m['priority'] ?? 100}') ?? 100;
        if (p < minP) minP = p;
      }
      merged['priority'] = list.isEmpty ? 100 : minP - 10;
    }
    if (merged['enabled'] == null) merged['enabled'] = true;
    if (merged['name'] == null) merged['name'] = '';
    merged['conditions'] = merged['conditions'] is Map
        ? Map<String, dynamic>.from(merged['conditions'] as Map)
        : <String, dynamic>{};
    merged['actions'] = merged['actions'] is Map
        ? Map<String, dynamic>.from(merged['actions'] as Map)
        : <String, dynamic>{};
    if (existIdx >= 0) {
      list[existIdx] = merged;
    } else {
      list.add(merged);
    }
    state.raw['automationRules'] = list;
  }

  void removeAutomationRule(String id) {
    final list = _ruleMaps().where((e) => '${e['id']}' != id).toList();
    state.raw['automationRules'] = list;
  }

  void setAutomationRuleEnabled(String id, bool enabled) {
    final list = _ruleMaps();
    for (final m in list) {
      if ('${m['id']}' == id) m['enabled'] = enabled;
    }
    state.raw['automationRules'] = list;
  }

  /// 调整规则顺序（up=true 上移 = 优先级更高）。重排后按新顺序重写 priority。
  bool moveAutomationRule(String id, {required bool up}) {
    final sorted = automationRules().map((r) => r.toJson()).toList();
    final idx = sorted.indexWhere((m) => '${m['id']}' == id);
    if (idx < 0) return false;
    final target = up ? idx - 1 : idx + 1;
    if (target < 0 || target >= sorted.length) return false;
    final tmp = sorted[idx];
    sorted[idx] = sorted[target];
    sorted[target] = tmp;
    final n = sorted.length;
    for (var i = 0; i < n; i++) {
      sorted[i]['priority'] = (n - i) * 10;
    }
    state.raw['automationRules'] = sorted;
    return true;
  }

  /// 执行日志（新→旧）；持久化在 state.raw['automationRuns']，最多保留 200 条。
  List<Map<String, dynamic>> automationRuns() {
    final v = state.raw['automationRuns'];
    if (v is! List) return const [];
    return [for (final e in v) if (e is Map) Map<String, dynamic>.from(e)];
  }

  void clearAutomationRuns() {
    state.raw['automationRuns'] = <dynamic>[];
  }

  /// 对一笔刚构建、尚未落库的账单执行全部启用的自动化规则（按优先级）。
  /// 直接修改 [rec] 的分类 / 标签 / 排除统计标记，并写入执行日志。
  /// 返回命中规则数。
  int applyAutomationRules(Map<String, dynamic> rec) {
    final rules = automationRules().where((r) => r.enabled).toList();
    if (rules.isEmpty) return 0;
    final record = Record(rec);
    final validTags = {for (final t in state.tags) t.id};
    final validCats = {for (final c in state.categories) c.id};
    final matched = <AutomationRule>[];
    final summaries = <String>[];
    for (final rule in rules) {
      if (!rule.matches(record)) continue;
      final acts = rule.actions;
      final before = <String, dynamic>{
        'catId': rec['catId'],
        'tagIds': rec['tagIds'],
        'excludeFromStats': rec['excludeFromStats'],
        'excludeFromBudget': rec['excludeFromBudget'],
      };
      final newCat = '${acts['setCategoryId'] ?? ''}'.trim();
      if (newCat.isNotEmpty && validCats.contains(newCat)) {
        rec['catId'] = newCat;
      }
      final wantTags = <String>[];
      if (acts['addTagIds'] is List) {
        for (final t in acts['addTagIds'] as List) {
          final id = '$t'.trim();
          if (id.isNotEmpty && validTags.contains(id)) wantTags.add(id);
        }
      }
      final single = '${acts['tagId'] ?? ''}'.trim();
      if (single.isNotEmpty &&
          validTags.contains(single) &&
          !wantTags.contains(single)) {
        wantTags.add(single);
      }
      if (wantTags.isNotEmpty) {
        final cur = <String>[];
        if (rec['tagIds'] is List) {
          for (final t in rec['tagIds'] as List) {
            cur.add('$t');
          }
        }
        for (final t in wantTags) {
          if (!cur.contains(t)) cur.add(t);
        }
        rec['tagIds'] = cur;
      }
      if (acts['excludeFromStats'] is bool) {
        rec['excludeFromStats'] = acts['excludeFromStats'] == true;
      }
      if (acts['excludeFromBudget'] is bool) {
        rec['excludeFromBudget'] = acts['excludeFromBudget'] == true;
      }
      final changed = rec['catId'] != before['catId'] ||
          '${rec['tagIds']}' != '${before['tagIds']}' ||
          rec['excludeFromStats'] != before['excludeFromStats'] ||
          rec['excludeFromBudget'] != before['excludeFromBudget'];
      matched.add(rule);
      summaries.add('${rule.name}（${rule.actionSummary}'
          '${changed ? '' : ' · 无变化'}）');
    }
    if (matched.isEmpty) return 0;

    final runs = automationRuns().map((e) => Map<String, dynamic>.from(e)).toList();
    final now = DateTime.now();
    String p(int v) => v.toString().padLeft(2, '0');
    final at =
        '${now.year}-${p(now.month)}-${p(now.day)} ${p(now.hour)}:${p(now.minute)}:${p(now.second)}';
    for (final rule in matched) {
      runs.insert(0, <String, dynamic>{
        'id': 'run${now.microsecondsSinceEpoch.toRadixString(36)}${runs.length}',
        'ruleId': rule.id,
        'ruleName': rule.name,
        'recordId': rec['id'],
        'note': rec['note'] ?? '',
        'type': rec['type'] ?? 'expense',
        'amount': rec['amount'] ?? 0,
        'actions': rule.actionSummary,
        'at': at,
      });
    }
    while (runs.length > 200) {
      runs.removeLast();
    }
    state.raw['automationRuns'] = runs;
    return matched.length;
  }
}
