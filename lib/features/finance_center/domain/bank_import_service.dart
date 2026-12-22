/// 银行账单智能导入增强服务：批量智能分类、原子导入（失败回滚不污染账本）、
/// 导入批次记录与按批次撤销。
library;

import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/domain/smart_bookkeeping.dart';
import 'package:youshu_app/features/import_export/domain/usecases/csv_import.dart';

/// 导入结果（原子操作：要么全部成功，要么一笔都不写入）。
class BankImportOutcome {
  final bool ok;
  final int importedCount;
  final List<String> recordIds;
  final Map<String, dynamic>? batch;
  final String message;

  const BankImportOutcome({
    required this.ok,
    required this.importedCount,
    required this.recordIds,
    required this.batch,
    required this.message,
  });

  const BankImportOutcome.failed(String reason)
      : ok = false,
        importedCount = 0,
        recordIds = const [],
        batch = null,
        message = reason;
}

class BankImportService {
  BankImportService._();

  /// 批量智能分类：返回 指纹 → 分类 id。优先用已存在分类，否则回退 其他 / 工资。
  static Map<String, String> suggestCategories(
    Store store,
    List<CsvBill> bills,
  ) {
    final out = <String, String>{};
    for (final b in bills) {
      out[CsvBills.fingerprint(b)] = resolveCategory(store, b);
    }
    return out;
  }

  /// 单笔账单的智能分类：类型 + 原始分类文本 + 备注关键词。
  static String resolveCategory(
    Store store,
    CsvBill b, {
    String? override,
  }) {
    final raw = (override ?? '').trim();
    if (raw.isNotEmpty && store.category(raw) != null) return raw;
    final hint = b.categoryHint.trim();
    if (hint.isNotEmpty) {
      for (final c in store.state.categories) {
        if (c.type == b.type && (c.name == hint || c.id == hint)) return c.id;
      }
    }
    var guess = CsvBills.guessCategory('${b.categoryHint} ${b.note}');
    if (b.type == 'income' && (guess == 'other' || guess.isEmpty)) {
      guess = 'salary';
    }
    final resolved = SmartBookkeeping.resolveCategoryId(store, guess, type: b.type);
    if (store.category(resolved) != null) return resolved;
    return b.type == 'income' ? 'salary' : 'other';
  }

  /// 按支付方式 / 账户文本匹配账户，找不到时回退默认账户，再回退第一个账户。
  static String? matchAccount(Store store, CsvBill b) {
    final hint = b.accountHint.trim();
    if (hint.isNotEmpty) {
      for (final a in store.state.accounts) {
        if (a.name == hint || a.name.contains(hint) || hint.contains(a.name)) {
          return a.id;
        }
      }
    }
    final pref = b.type == 'income'
        ? '${store.state.settings.raw['priorityIncomeAccount'] ?? ''}'
        : '${store.state.settings.raw['priorityExpenseAccount'] ?? ''}';
    if (store.account(pref) != null) return pref;
    return store.state.accounts.isEmpty ? null : store.state.accounts.first.id;
  }

  /// 原子导入：先校验全部账单，再写入；任何一笔失败都会回滚已写入的账单，
  /// 不产生半成品数据，也不写入导入批次。
  static BankImportOutcome importBills(
    Store store, {
    required List<CsvBill> bills,
    String format = '通用 CSV',
    String source = 'csv',
    Map<String, String>? categoryOverrides,
    Map<String, String>? accountOverrides,
    List<String>? existingFingerprints,
  }) {
    if (bills.isEmpty) return const BankImportOutcome.failed('没有可导入的账单');
    // 1) 预校验：类型 / 金额 / 日期
    for (final b in bills) {
      if (b.type != 'expense' && b.type != 'income') {
        return BankImportOutcome.failed('存在无效收支类型：${b.type}');
      }
      if (!(b.amount > 0) || !b.amount.isFinite) {
        return const BankImportOutcome.failed('存在无效金额，已取消本次导入');
      }
      if (b.date.length < 10) {
        return const BankImportOutcome.failed('存在缺少日期的账单，已取消本次导入');
      }
    }
    // 2) 批内 / 库内去重（以「日期|金额|备注」指纹）
    final existing = <String>{...?existingFingerprints};
    final importedIds = <String>[];
    try {
      for (final b in bills) {
        final fp = CsvBills.fingerprint(b);
        if (existing.contains(fp)) continue;
        final catId = resolveCategory(
          store,
          b,
          override: categoryOverrides?[fp],
        );
        final accId = accountOverrides?[fp] ?? matchAccount(store, b);
        final rec = store.addRecord(<String, dynamic>{
          'type': b.type,
          'amount': b.amount,
          'currency': b.currency,
          'catId': catId,
          'accountId': accId,
          'note': b.note,
          'date': b.date,
          'tagIds': <String>[],
          'extra': <String, dynamic>{
            if (b.categoryHint.isNotEmpty) 'bankCategoryHint': b.categoryHint,
            if (b.accountHint.isNotEmpty) 'bankAccountHint': b.accountHint,
            'importSource': source,
          },
        });
        importedIds.add(rec.id);
        existing.add(fp);
      }
      if (importedIds.isEmpty) {
        return const BankImportOutcome.failed('所选账单均已存在，未导入任何记录');
      }
      // 3) 记录导入批次（供撤销与审计）
      final batch = store.addImportBatch(<String, dynamic>{
        'source': source,
        'format': format,
        'count': importedIds.length,
        'recordIds': importedIds,
      });
      return BankImportOutcome(
        ok: true,
        importedCount: importedIds.length,
        recordIds: importedIds,
        batch: batch,
        message: '成功导入 ${importedIds.length} 笔账单',
      );
    } catch (e) {
      // 4) 回滚：删除已写入的账单，确保不污染账本
      for (final id in importedIds) {
        try {
          store.deleteRecord(id);
        } catch (_) {}
      }
      return BankImportOutcome.failed('导入失败，已回滚全部记录：$e');
    }
  }

  /// 按导入批次撤销：删除该批次写入的账单，并把批次标记为已撤销。
  /// 返回实际移除的账单数（已撤销的批次返回 0）。
  static int undoBatch(Store store, String batchId) {
    Map<String, dynamic>? batch;
    for (final b in store.importBatches) {
      if ('${b['id']}' == batchId) {
        batch = b;
        break;
      }
    }
    if (batch == null || batch['undone'] == true) return 0;
    var removed = 0;
    final ids = batch['recordIds'];
    if (ids is List) {
      for (final e in ids) {
        try {
          if (store.deleteRecord('$e')) removed++;
        } catch (_) {}
      }
    }
    store.markImportBatchUndone(batchId);
    return removed;
  }

  /// 撤销指定账单集合（未记录的临时导入场景，保持与旧版行为兼容）。
  static int undoRecords(Store store, List<String> recordIds) {
    var removed = 0;
    for (final id in recordIds) {
      try {
        if (store.deleteRecord(id)) removed++;
      } catch (_) {}
    }
    return removed;
  }
}
