/// 恢复前差异预览（P2 E2）：比较当前数据与备份，给出逐条级差异汇总。
///
/// 纯 Dart 实现：输入当前 `state.toJson()` 与备份解析结果，按 id 比较
/// 账单 / 账户 / 分类 / 标签的新增、缺失、变更数量，并给出样本行，
/// 供恢复确认弹层在覆盖前明确告知用户会新增什么、会丢掉什么。
library;

import 'dart:convert';

class _CollectionDiff {
  final int currentCount;
  final int backupCount;
  final List<String> added;
  final List<String> removed;
  final List<String> changed;

  const _CollectionDiff({
    required this.currentCount,
    required this.backupCount,
    required this.added,
    required this.removed,
    required this.changed,
  });

  int get same => (backupCount - added.length - changed.length).clamp(0, 1 << 30);
}

class BackupDiff {
  final _CollectionDiff records;
  final _CollectionDiff accounts;
  final _CollectionDiff categories;
  final _CollectionDiff tags;

  const BackupDiff({
    required this.records,
    required this.accounts,
    required this.categories,
    required this.tags,
  });

  int get addedRecords => records.added.length;
  int get removedRecords => records.removed.length;
  int get changedRecords => records.changed.length;
  bool get identical =>
      addedRecords == 0 &&
      removedRecords == 0 &&
      changedRecords == 0 &&
      accounts.added.isEmpty &&
      accounts.removed.isEmpty &&
      accounts.changed.isEmpty &&
      categories.added.isEmpty &&
      categories.removed.isEmpty &&
      categories.changed.isEmpty &&
      tags.added.isEmpty &&
      tags.removed.isEmpty &&
      tags.changed.isEmpty;

  /// 面向确认弹层的简要差异说明（多行）。
  String get summary {
    final lines = <String>[];
    lines.add('账单：当前 ${records.currentCount} 条 → 备份 ${records.backupCount} 条'
        '（备份新增 ${records.added.length} · 备份缺失 ${records.removed.length} · 内容变更 ${records.changed.length}）');
    if (accounts.added.isNotEmpty ||
        accounts.removed.isNotEmpty ||
        accounts.changed.isNotEmpty) {
      lines.add('账户：备份新增 ${accounts.added.length} · 备份缺失 ${accounts.removed.length} · 变更 ${accounts.changed.length}');
    }
    if (categories.added.isNotEmpty ||
        categories.removed.isNotEmpty ||
        categories.changed.isNotEmpty) {
      lines.add('分类：备份新增 ${categories.added.length} · 备份缺失 ${categories.removed.length} · 变更 ${categories.changed.length}');
    }
    if (tags.added.isNotEmpty ||
        tags.removed.isNotEmpty ||
        tags.changed.isNotEmpty) {
      lines.add('标签：备份新增 ${tags.added.length} · 备份缺失 ${tags.removed.length} · 变更 ${tags.changed.length}');
    }
    if (records.added.isNotEmpty) {
      lines.add('将恢复的账单示例：${records.added.take(3).join('；')}'
          '${records.added.length > 3 ? ' 等' : ''}');
    }
    if (records.removed.isNotEmpty) {
      lines.add('将不再保留的账单示例：${records.removed.take(3).join('；')}'
          '${records.removed.length > 3 ? ' 等' : ''}');
    }
    if (records.changed.isNotEmpty) {
      lines.add('内容将变化的账单示例：${records.changed.take(3).join('；')}'
          '${records.changed.length > 3 ? ' 等' : ''}');
    }
    return lines.join('\n');
  }

  /// 比较两份状态 raw map。
  static BackupDiff compare(
      Map<String, dynamic> current, Map<String, dynamic> backup) {
    List<Map<String, dynamic>> maps(dynamic v) {
      if (v is! List) return const [];
      return [
        for (final e in v)
          if (e is Map) Map<String, dynamic>.from(e)
      ];
    }

    String recLabel(Map<String, dynamic> r) {
      final date = '${r['date'] ?? ''}';
      final d = date.length >= 10 ? date.substring(0, 10) : date;
      final amount = r['amount'] is num
          ? (r['amount'] as num).toStringAsFixed(2)
          : '${r['amount'] ?? ''}';
      final note = '${r['note'] ?? ''}';
      return '$d ${note.isEmpty ? '（无备注）' : note} $amount';
    }

    String nameLabel(Map<String, dynamic> m) =>
        '${m['name'] ?? m['title'] ?? m['id'] ?? ''}';

    _CollectionDiff diffOf(
        String key, String Function(Map<String, dynamic>) label) {
      final cur = maps(current[key]);
      final bak = maps(backup[key]);
      final curById = {for (final m in cur) '${m['id'] ?? ''}': m};
      final bakById = {for (final m in bak) '${m['id'] ?? ''}': m};
      final added = <String>[];
      final removed = <String>[];
      final changed = <String>[];
      for (final e in bakById.entries) {
        final old = curById[e.key];
        if (old == null) {
          added.add(label(e.value));
        } else if (jsonEncode(old) != jsonEncode(e.value)) {
          changed.add(label(e.value));
        }
      }
      for (final e in curById.entries) {
        if (!bakById.containsKey(e.key)) removed.add(label(e.value));
      }
      return _CollectionDiff(
        currentCount: cur.length,
        backupCount: bak.length,
        added: added,
        removed: removed,
        changed: changed,
      );
    }

    return BackupDiff(
      records: diffOf('records', recLabel),
      accounts: diffOf('accounts', nameLabel),
      categories: diffOf('categories', nameLabel),
      tags: diffOf('tags', nameLabel),
    );
  }
}
