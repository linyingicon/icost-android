part of 'store.dart';

extension StoreLedgers on Store {
  Ledger? addLedger(String name) {
    final nm = name.trim();
    if (nm.isEmpty) return null;
    if (state.ledgers.any((l) => l.name == nm)) return null;
    final raw = <String, dynamic>{
      'id': 'l${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
      'name': nm,
      'icon': 'svg:book'
    };
    final list =
        state.raw['ledgers'] as List? ?? (state.raw['ledgers'] = <dynamic>[]);
    list.add(raw);
    return Ledger(raw);
  }

  void renameLedger(String id, String name) {
    markRecordsChanged();
    final nm = name.trim();
    if (nm.isEmpty) return;
    for (final l in state.ledgers) {
      if (l.id != id) continue;
      final old = l.name;
      l.raw['name'] = nm;
      for (final r in records) {
        if (_recordLedger(r) == old) r.raw['ledger'] = nm;
      }
      // 账户的账本归属也要跟着改名，否则旧名不在账本列表里，
      // accountInLedger 会把它当成「全部账本可见」，账本隔离失效。
      for (final a in state.accounts) {
        if (a.ledgerOf == old) a.raw['ledger'] = nm;
      }
      // 分期计划与周期账单也带账本归属：不跟着改名的话，
      // 自动生成的账单会落进已改名的旧账本，在任何账本视图里都查不到。
      _movePlanLedger(old, nm);
      if (state.ledger == old) state.raw['ledger'] = nm;
      markRecordsChanged();
      return;
    }
  }

  bool deleteLedger(String id) {
    markRecordsChanged();
    if (state.ledgers.length <= 1) return false;
    final l = state.ledgers.where((x) => x.id == id).firstOrNull;
    if (l == null) return false;
    final fallback = state.ledgers.firstWhere((x) => x.id != id);
    for (final r in records) {
      if (_recordLedger(r) == l.name) r.raw['ledger'] = fallback.name;
    }
    // 账户归属同步迁移到兜底账本，避免旧账本名残留导致账户全账本可见
    for (final a in state.accounts) {
      if (a.ledgerOf == l.name) a.raw['ledger'] = fallback.name;
    }
    _movePlanLedger(l.name, fallback.name);
    (state.raw['ledgers'] as List)
        .removeWhere((e) => e is Map && '${e['id']}' == id);
    if (state.ledger == l.name) state.raw['ledger'] = fallback.name;
    markRecordsChanged();
    return true;
  }

  /// 把「周期规则 / 分期计划」上指向 [from] 账本的归属改到 [to]。
  /// 账单（records）由调用方单独迁移，这里只管计划类数据。
  void _movePlanLedger(String from, String to) {
    for (final key in ['periodic', 'periodicBills']) {
      final list = state.raw[key];
      if (list is! List) continue;
      for (final p in list) {
        if (p is Map && '${p['ledger'] ?? ''}' == from) p['ledger'] = to;
      }
    }
  }

  void setLedger(String name) => state.raw['ledger'] = name;

  /// 封账 / 解封（对齐 Web Store.setLedgerClosed）：至少保留一个未封账账本
  bool setLedgerClosed(String id, bool closed) {
    final l = state.ledgers.where((x) => x.id == id).firstOrNull;
    if (l == null) return false;
    if (closed) {
      final others = state.ledgers.where((x) => x.id != id && !x.closed);
      if (others.isEmpty) return false;
    }
    l.raw['closed'] = closed;
    if (closed) {
      l.raw['closedAt'] = DateTime.now().toString().substring(0, 10);
    } else {
      l.raw.remove('closedAt');
    }
    return true;
  }

  int ledgerCount(String name) =>
      records.where((r) => _recordLedger(r) == name).length;
}
