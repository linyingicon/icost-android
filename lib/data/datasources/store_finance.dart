part of 'store.dart';

/// 财务中心数据层（v1.6 新增）：储蓄目标扩展 / 订阅 / 债务 / 凭证 / 汇率 /
/// 家庭共享 / 健康分历史 / 财务报告 / 异常标记 / 导入批次 / 现金流预测快照。
///
/// 设计原则（遵循现有「整包密文 + 内存索引」架构）：
/// - 所有新数据都放在加密 payload 的顶层集合里（camelCase 键名，与既有
///   `savingPlans` / `periodicBills` 命名一致），自动享受 AES-256-GCM 加密、
///   快照备份、WebDAV / 云同步与 JSON 导入导出兼容；
/// - 金额计算一律走整数「分」（字段名以 Cents 结尾），避免浮点累计误差；
///   既有 savingPlans 仍以「元」为单位，换算只经 [Money]；
/// - 所有集合缺失时视为空列表，不要求旧数据迁移即可正常读取。
int _finSeq = 0;

int _finInt(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.isFinite ? v.round() : 0;
  if (v == null) return 0;
  return num.tryParse('$v')?.round() ?? 0;
}

double _finDouble(dynamic v) {
  if (v is num) return v.isFinite ? v.toDouble() : 0;
  if (v == null) return 0;
  final n = num.tryParse('$v');
  return (n == null || !n.isFinite) ? 0 : n.toDouble();
}

extension StoreFinance on Store {
  // ---------------------------------------------------------------------------
  // 通用集合读写
  // ---------------------------------------------------------------------------

  /// 读取顶层集合（返回原始 Map 引用，改动直接落回 state）。
  List<Map<String, dynamic>> _finList(String key) {
    final v = state.raw[key];
    if (v is! List) return <Map<String, dynamic>>[];
    final out = <Map<String, dynamic>>[];
    for (final e in v) {
      if (e is Map<String, dynamic>) {
        out.add(e);
      } else if (e is Map) {
        out.add(e.cast<String, dynamic>());
      }
    }
    return out;
  }

  List<dynamic> _finRawList(String key) {
    final v = state.raw[key];
    if (v is List) return v;
    final l = <dynamic>[];
    state.raw[key] = l;
    return l;
  }

  String _finNewId(String prefix) {
    final t = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final s = (_finSeq++).toRadixString(36);
    return '$prefix$t$s';
  }

  // ---------------------------------------------------------------------------
  // 1) 储蓄目标（复用既有 savingPlans，不重复建表）
  // ---------------------------------------------------------------------------

  /// 按 id 取存钱计划原始 Map（可写引用）。
  Map<String, dynamic>? savingPlanRaw(String id) {
    for (final p in _finList('savingPlans')) {
      if ('${p['id']}' == id) return p;
    }
    return null;
  }

  /// 新建储蓄目标：复用既有 savingPlans 结构（与 addSavingPlan 同字段），
  /// 额外补充 deadline / status / records，避免出现第二套「目标」表。
  Map<String, dynamic> addSavingsGoal(Map<String, dynamic> input) {
    final target = _finDouble(input['target']);
    final item = <String, dynamic>{
      'id': 'p${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${(_finSeq++).toRadixString(36)}',
      'name': '${input['name'] ?? ''}'.trim(),
      'icon': '${input['icon'] ?? 'assets/icons/ui_save_drop.webp'}',
      'target': target > 0 ? round2(target) : 1.0,
      'saved': 0,
      'note': '${input['note'] ?? ''}',
      'method': '${input['method'] ?? 'target'}',
      'start': '${input['start'] ?? ''}'.isEmpty
          ? dateKey(DateTime.now())
          : '${input['start']}',
      'days': _finInt(input['days']) <= 0 ? 365 : _finInt(input['days']),
      'base': _finDouble(input['base']),
      'accountId': input['accountId'] == null ? null : '${input['accountId']}',
      'currency': baseCurrency(),
      'archived': false,
      'deposits': <dynamic>[],
      'deadline': '${input['deadline'] ?? ''}'.trim(),
      'status': 'active',
      'goal': true,
      'records': <dynamic>[],
      'completedAt': null,
    };
    _finRawList('savingPlans').add(item);
    return item;
  }

  bool updateSavingsGoal(String id, Map<String, dynamic> patch) {
    final p = savingPlanRaw(id);
    if (p == null) return false;
    if (patch['name'] != null && '${patch['name']}'.trim().isNotEmpty) {
      p['name'] = '${patch['name']}'.trim();
    }
    if (patch['target'] != null) {
      final v = _finDouble(patch['target']);
      if (v > 0) p['target'] = round2(v);
    }
    if (patch['deadline'] != null) p['deadline'] = '${patch['deadline']}'.trim();
    if (patch['note'] != null) p['note'] = '${patch['note']}';
    if (patch['icon'] != null) p['icon'] = '${patch['icon']}';
    return true;
  }

  /// 目标状态：active 进行中 / paused 已暂停 / completed 已完成。
  bool setSavingsGoalStatus(String id, String status) {
    final p = savingPlanRaw(id);
    if (p == null) return false;
    if (status != 'active' && status != 'paused' && status != 'completed') {
      return false;
    }
    p['status'] = status;
    p['archived'] = status == 'completed';
    p['completedAt'] = status == 'completed'
        ? DateTime.now().toUtc().toIso8601String()
        : null;
    return true;
  }

  bool deleteSavingsGoal(String id) {
    final list = state.raw['savingPlans'] as List?;
    if (list == null) return false;
    final before = list.length;
    list.removeWhere((e) => e is Map && '${e['id']}' == id);
    if (list.length == before) return false;
    // 清掉流水上的计划引用，避免留下悬空 id（流水本身保留）
    for (final r in records) {
      if ('${r.raw['savingPlanId'] ?? ''}' == id) r.raw.remove('savingPlanId');
    }
    return true;
  }

  /// 记录一笔储蓄：传入 [accountId] 时以转账从普通账户转入「存钱账户」
  /// （与既有存钱计划 deposit 完全同口径，真实动账户余额并关联流水）；
  /// 不传则只做目标进度的手工登记（不动任何账户）。
  /// 返回写入的目标进度记录 Map；目标不存在 / 金额非正 / 账户不存在返回 null。
  Map<String, dynamic>? addSavingsGoalRecord(
    String id, {
    required int amountCents,
    String note = '',
    String? accountId,
    DateTime? at,
  }) {
    if (amountCents <= 0) return null;
    final p = savingPlanRaw(id);
    if (p == null) return null;
    final now = at ?? DateTime.now();
    final yuan = amountCents / 100.0;
    String? recordId;
    if (accountId != null && accountId.isNotEmpty) {
      final from = account(accountId);
      if (from == null || from.id == 'saving') return null;
      final planCur = '${p['currency'] ?? baseCurrency()}';
      final fromCur = from.currency.isEmpty ? baseCurrency() : from.currency;
      final fromAmt = round2(convert(yuan, planCur, fromCur));
      if (!(fromAmt > 0)) return null;
      if (account('saving') == null) {
        final accounts = state.raw['accounts'] as List? ??
            (state.raw['accounts'] = <dynamic>[]);
        accounts.add(<String, dynamic>{
          'id': 'saving',
          'name': '存钱账户',
          'icon': 'svg:piggy',
          'type': 'invest',
          'balance': 0,
          'sub': '存钱计划累计',
          'currency': fromCur,
        });
      }
      final depositId =
          'd${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
      final rec = addRecord(<String, dynamic>{
        'type': 'transfer',
        'amount': fromAmt,
        'currency': fromCur,
        'catId': 'transfer',
        'accountId': accountId,
        'toAccountId': 'saving',
        'note': '存入 · ${p['name']}',
        'date': '${dateKey(now)}T${pad2(now.hour)}:${pad2(now.minute)}',
        'extra': <String, dynamic>{
          'savingPlanId': id,
          'depositId': depositId,
          'savingAmount': round2(yuan),
        },
      });
      recordId = rec.id;
      final deposits =
          p['deposits'] is List ? p['deposits'] as List : (p['deposits'] = <dynamic>[]);
      deposits.insert(0, <String, dynamic>{
        'id': depositId,
        'amount': round2(yuan),
        'date': dateKey(now),
        'planId': id,
      });
      // plan.saved 由 addRecord 内部 _apply 按 savingAmount 实时累加，不重复加
    } else {
      final cur = _finDouble(p['saved']);
      p['saved'] = round2(cur + yuan);
      final deposits =
          p['deposits'] is List ? p['deposits'] as List : (p['deposits'] = <dynamic>[]);
      deposits.insert(0, <String, dynamic>{
        'id': 'm${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
        'amount': yuan,
        'date': dateKey(now),
        'planId': id,
        'manual': true,
      });
    }
    final entry = <String, dynamic>{
      'id': _finNewId('gr'),
      'amountCents': amountCents,
      'date': dateKey(now),
      'note': note,
      'kind': 'deposit',
      'recordId': recordId,
      'at': now.toUtc().toIso8601String(),
    };
    final recs =
        p['records'] is List ? p['records'] as List : (p['records'] = <dynamic>[]);
    recs.insert(0, entry);
    return entry;
  }

  // ---------------------------------------------------------------------------
  // 2) 订阅管理
  // ---------------------------------------------------------------------------

  List<Map<String, dynamic>> get subscriptions => _finList('subscriptions');
  List<Map<String, dynamic>> get subscriptionRecords =>
      _finList('subscriptionRecords');

  /// 按周期推进日期：month / year / week / custom（cycleDays 天）。
  static DateTime addSubscriptionCycle(
    DateTime from,
    String cycle, {
    int interval = 1,
    int cycleDays = 0,
  }) {
    final n = interval < 1 ? 1 : interval;
    int dim(int y, int m) => DateTime(y, m + 1, 0).day;
    switch (cycle) {
      case 'week':
        return DateTime(from.year, from.month, from.day + 7 * n);
      case 'year':
        final y = from.year + n;
        final d = dim(y, from.month);
        return DateTime(y, from.month, from.day > d ? d : from.day);
      case 'custom':
        final days = cycleDays > 0 ? cycleDays : 30;
        return DateTime(from.year, from.month, from.day + days * n);
      case 'month':
      default:
        final m0 = from.month + n;
        final y = from.year + (m0 - 1) ~/ 12;
        final m = (m0 - 1) % 12 + 1;
        final d = dim(y, m);
        return DateTime(y, m, from.day > d ? d : from.day);
    }
  }

  static int _subInterval(Map<String, dynamic> sub) {
    final v = _finInt(sub['interval']);
    return v < 1 ? 1 : v;
  }

  Map<String, dynamic> addSubscription(Map<String, dynamic> input) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final rawCycle = '${input['cycle'] ?? 'month'}';
    final cycle = const ['month', 'year', 'week', 'custom'].contains(rawCycle)
        ? rawCycle
        : 'month';
    final interval = _finInt(input['interval']) < 1 ? 1 : _finInt(input['interval']);
    final cycleDays = _finInt(input['cycleDays']) < 1 ? 0 : _finInt(input['cycleDays']);
    final start = DateTime.tryParse('${input['startDate'] ?? ''}');
    final startDay = start == null
        ? today
        : DateTime(start.year, start.month, start.day);
    DateTime next;
    final givenNext = DateTime.tryParse('${input['nextDate'] ?? ''}');
    if (givenNext != null) {
      next = DateTime(givenNext.year, givenNext.month, givenNext.day);
    } else {
      next = startDay;
      var guard = 0;
      while (next.isBefore(today) && guard < 600) {
        next = addSubscriptionCycle(next, cycle,
            interval: interval, cycleDays: cycleDays);
        guard++;
      }
    }
    final amountCents = _finInt(input['amountCents']);
    final item = <String, dynamic>{
      'id': _finNewId('sub'),
      'name': '${input['name'] ?? ''}'.trim(),
      'amountCents': amountCents < 0 ? 0 : amountCents,
      'currency': '${input['currency'] ?? baseCurrency()}',
      'cycle': cycle,
      'interval': interval,
      'cycleDays': cycleDays,
      'accountId': '${input['accountId'] ?? ''}',
      'catId': '${input['catId'] ?? ''}',
      'startDate': dateKey(startDay),
      'nextDate': dateKey(next),
      'autoPost': input['autoPost'] == true,
      'remindDays': _finInt(input['remindDays']) > 0 ? _finInt(input['remindDays']) : 3,
      'status': input['status'] == 'paused' ? 'paused' : 'active',
      'note': '${input['note'] ?? ''}',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'cancelledAt': null,
      'lastChargedAt': null,
    };
    _finRawList('subscriptions').add(item);
    return item;
  }

  bool updateSubscription(String id, Map<String, dynamic> patch) {
    Map<String, dynamic>? sub;
    for (final s in subscriptions) {
      if ('${s['id']}' == id) {
        sub = s;
        break;
      }
    }
    if (sub == null) return false;
    if (patch['name'] != null) sub['name'] = '${patch['name']}'.trim();
    if (patch['amountCents'] != null) {
      final v = _finInt(patch['amountCents']);
      if (v >= 0) sub['amountCents'] = v;
    }
    if (patch['currency'] != null) sub['currency'] = '${patch['currency']}';
    if (patch['cycle'] != null &&
        const ['month', 'year', 'week', 'custom'].contains('${patch['cycle']}')) {
      sub['cycle'] = '${patch['cycle']}';
    }
    if (patch['interval'] != null) {
      sub['interval'] = _finInt(patch['interval']) < 1 ? 1 : _finInt(patch['interval']);
    }
    if (patch['cycleDays'] != null) {
      sub['cycleDays'] = _finInt(patch['cycleDays']) < 1 ? 0 : _finInt(patch['cycleDays']);
    }
    if (patch.containsKey('accountId')) sub['accountId'] = '${patch['accountId'] ?? ''}';
    if (patch.containsKey('catId')) sub['catId'] = '${patch['catId'] ?? ''}';
    if (patch['autoPost'] != null) sub['autoPost'] = patch['autoPost'] == true;
    if (patch['remindDays'] != null) {
      final v = _finInt(patch['remindDays']);
      sub['remindDays'] = v < 0 ? 0 : v;
    }
    if (patch['note'] != null) sub['note'] = '${patch['note']}';
    if (patch['status'] != null &&
        const ['active', 'paused', 'cancelled'].contains('${patch['status']}')) {
      sub['status'] = '${patch['status']}';
      sub['cancelledAt'] = patch['status'] == 'cancelled'
          ? DateTime.now().toUtc().toIso8601String()
          : null;
    }
    if (patch['nextDate'] != null) {
      final d = DateTime.tryParse('${patch['nextDate']}');
      if (d != null) sub['nextDate'] = dateKey(d);
    }
    return true;
  }

  /// 删除订阅定义：同时清理它的扣款记录；已生成的账本流水保留（真实发生过）。
  bool removeSubscription(String id) {
    final subs = _finRawList('subscriptions');
    final before = subs.length;
    subs.removeWhere((e) => e is Map && '${e['id']}' == id);
    if (subs.length == before) return false;
    final recs = state.raw['subscriptionRecords'];
    if (recs is List) {
      recs.removeWhere((e) => e is Map && '${e['subscriptionId']}' == id);
    }
    return true;
  }

  bool subscriptionChargedFor(String id, String periodKey) {
    for (final r in subscriptionRecords) {
      if ('${r['subscriptionId']}' == id && '${r['periodKey']}' == periodKey) {
        return true;
      }
    }
    return false;
  }

  /// 扣一期订阅 → 记一笔真实支出流水（幂等：同一扣款日只记一次，避免重复记账）。
  /// 返回新流水；已扣过 / 非 active / 金额非正返回 null。
  Record? chargeSubscription(String id, {DateTime? at, bool manual = false}) {
    Map<String, dynamic>? sub;
    for (final s in subscriptions) {
      if ('${s['id']}' == id) {
        sub = s;
        break;
      }
    }
    if (sub == null) return null;
    if ('${sub['status'] ?? 'active'}' != 'active') return null;
    final now = at ?? DateTime.now();
    final due = DateTime.tryParse('${sub['nextDate'] ?? ''}') ??
        DateTime(now.year, now.month, now.day);
    final dueDay = DateTime(due.year, due.month, due.day);
    final pKey = dateKey(dueDay);
    if (subscriptionChargedFor(id, pKey)) return null;
    final amountCents = _finInt(sub['amountCents']);
    if (amountCents <= 0) return null;
    final accId = '${sub['accountId'] ?? ''}';
    final acc = account(accId.isEmpty ? null : accId);
    final cur = '${sub['currency'] ?? ''}'.trim().isEmpty
        ? (acc?.currency ?? baseCurrency())
        : '${sub['currency']}';
    final today = DateTime(now.year, now.month, now.day);
    final recDay = dueDay.isAfter(today) ? today : dueDay;
    final rec = addRecord(<String, dynamic>{
      'type': 'expense',
      'amount': amountCents / 100.0,
      'currency': cur,
      'catId': '${sub['catId'] ?? ''}',
      'accountId': accId.isEmpty ? null : accId,
      'note': '订阅 · ${sub['name']}',
      'date': '${dateKey(recDay)}T09:00',
      'extra': <String, dynamic>{
        'subscriptionId': id,
        'subscriptionPeriod': pKey,
        'subscriptionAuto': !manual,
      },
    });
    final cycle = '${sub['cycle'] ?? 'month'}';
    final next = addSubscriptionCycle(dueDay, cycle,
        interval: _subInterval(sub), cycleDays: _finInt(sub['cycleDays']));
    sub['nextDate'] = dateKey(next);
    sub['lastChargedAt'] = now.toUtc().toIso8601String();
    _finRawList('subscriptionRecords').insert(0, <String, dynamic>{
      'id': _finNewId('sr'),
      'subscriptionId': id,
      'periodKey': pKey,
      'recordId': rec.id,
      'amountCents': amountCents,
      'currency': cur,
      'date': dateKey(recDay),
      'kind': 'charge',
      'manual': manual,
      'createdAt': now.toUtc().toIso8601String(),
    });
    return rec;
  }

  /// 启动 / 回前台时调用：把到期且开启「自动记账」的订阅扣款入账。
  /// 每期最多记一次（periodKey 幂等），最多补 12 期，避免异常日期死循环。
  int runDueSubscriptions({DateTime? at}) {
    final now = at ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    var count = 0;
    for (final sub in subscriptions.toList()) {
      if ('${sub['status'] ?? 'active'}' != 'active') continue;
      if (sub['autoPost'] != true) continue;
      final id = '${sub['id']}';
      var guard = 0;
      while (guard < 12) {
        final next = DateTime.tryParse('${sub['nextDate'] ?? ''}');
        if (next == null || next.isAfter(today)) break;
        final key = dateKey(next);
        if (subscriptionChargedFor(id, key)) {
          // 已扣过（如手工先扣了）：推进日期，避免停在同一期
          sub['nextDate'] = dateKey(addSubscriptionCycle(
              DateTime(next.year, next.month, next.day),
              '${sub['cycle'] ?? 'month'}',
              interval: _subInterval(sub),
              cycleDays: _finInt(sub['cycleDays'])));
          guard++;
          continue;
        }
        final rec = chargeSubscription(id, at: now, manual: false);
        if (rec == null) break;
        count++;
        guard++;
      }
    }
    return count;
  }

  // ---------------------------------------------------------------------------
  // 3) 债务管理中心
  // ---------------------------------------------------------------------------

  List<Map<String, dynamic>> get debtAccounts => _finList('debtAccounts');
  List<Map<String, dynamic>> get debtRepaymentPlans =>
      _finList('debtRepaymentPlans');
  List<Map<String, dynamic>> get debtRepaymentRecords =>
      _finList('debtRepaymentRecords');

  Map<String, dynamic>? debtAccountRaw(String id) {
    for (final d in debtAccounts) {
      if ('${d['id']}' == id) return d;
    }
    return null;
  }

  Map<String, dynamic> addDebtAccount(Map<String, dynamic> input) {
    final principal = _finInt(input['principalCents']);
    final same = input['principalSameAsRemaining'] != false;
    var remaining = same ? principal : _finInt(input['remainingCents']);
    if (remaining < 0) remaining = 0;
    final rawMethod = '${input['method'] ?? 'equal_installment'}';
    final method = const ['equal_installment', 'equal_principal', 'custom']
            .contains(rawMethod)
        ? rawMethod
        : 'equal_installment';
    final rawType = '${input['type'] ?? 'loan'}';
    final type = const ['loan', 'borrow', 'other'].contains(rawType) ? rawType : 'loan';
    final item = <String, dynamic>{
      'id': _finNewId('debt'),
      'name': '${input['name'] ?? ''}'.trim(),
      'type': type,
      'principalCents': principal < 0 ? 0 : principal,
      'remainingCents': remaining,
      'annualRatePct': _finDouble(input['annualRatePct']),
      'termMonths': _finInt(input['termMonths']) < 1 ? 1 : _finInt(input['termMonths']),
      'method': method,
      'startDate': '${input['startDate'] ?? dateKey(DateTime.now())}',
      'firstDueDate': '${input['firstDueDate'] ?? ''}'.trim(),
      'paymentDay': _finInt(input['paymentDay']) <= 0 ? 1 : _finInt(input['paymentDay']),
      'currency': '${input['currency'] ?? baseCurrency()}',
      'linkedAccountId': '${input['linkedAccountId'] ?? ''}',
      'note': '${input['note'] ?? ''}',
      'status': remaining <= 0 ? 'settled' : 'active',
      'customSchedule': input['customSchedule'] is List
          ? [for (final e in input['customSchedule'] as List) Map<String, dynamic>.from(e as Map)]
          : <dynamic>[],
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'settledAt': null,
    };
    _finRawList('debtAccounts').add(item);
    return item;
  }

  bool updateDebtAccount(String id, Map<String, dynamic> patch) {
    final d = debtAccountRaw(id);
    if (d == null) return false;
    if (patch['name'] != null) d['name'] = '${patch['name']}'.trim();
    if (patch['type'] != null &&
        const ['loan', 'borrow', 'other'].contains('${patch['type']}')) {
      d['type'] = '${patch['type']}';
    }
    if (patch['principalCents'] != null) {
      final v = _finInt(patch['principalCents']);
      if (v >= 0) d['principalCents'] = v;
    }
    if (patch['remainingCents'] != null) {
      final v = _finInt(patch['remainingCents']);
      d['remainingCents'] = v < 0 ? 0 : v;
      if ((d['remainingCents'] as num) <= 0) {
        d['status'] = 'settled';
      } else if ('${d['status']}' == 'settled') {
        d['status'] = 'active';
      }
    }
    if (patch['annualRatePct'] != null) {
      d['annualRatePct'] = _finDouble(patch['annualRatePct']);
    }
    if (patch['termMonths'] != null) {
      final v = _finInt(patch['termMonths']);
      d['termMonths'] = v < 1 ? 1 : v;
    }
    if (patch['method'] != null &&
        const ['equal_installment', 'equal_principal', 'custom']
            .contains('${patch['method']}')) {
      d['method'] = '${patch['method']}';
    }
    if (patch['startDate'] != null) d['startDate'] = '${patch['startDate']}';
    if (patch['firstDueDate'] != null) d['firstDueDate'] = '${patch['firstDueDate']}';
    if (patch['paymentDay'] != null) {
      final v = _finInt(patch['paymentDay']);
      d['paymentDay'] = v < 1 ? 1 : (v > 31 ? 31 : v);
    }
    if (patch['currency'] != null) d['currency'] = '${patch['currency']}';
    if (patch.containsKey('linkedAccountId')) {
      d['linkedAccountId'] = '${patch['linkedAccountId'] ?? ''}';
    }
    if (patch['note'] != null) d['note'] = '${patch['note']}';
    if (patch['customSchedule'] is List) {
      d['customSchedule'] = [
        for (final e in patch['customSchedule'] as List)
          Map<String, dynamic>.from(e as Map)
      ];
    }
    if (patch['status'] != null &&
        const ['active', 'settled'].contains('${patch['status']}')) {
      d['status'] = '${patch['status']}';
      d['settledAt'] = d['status'] == 'settled'
          ? DateTime.now().toUtc().toIso8601String()
          : null;
    }
    return true;
  }

  /// 删除债务：一并移除还款计划、还款记录；已生成的账本流水保留。
  bool removeDebtAccount(String id) {
    final list = _finRawList('debtAccounts');
    final before = list.length;
    list.removeWhere((e) => e is Map && '${e['id']}' == id);
    if (list.length == before) return false;
    final plans = state.raw['debtRepaymentPlans'];
    if (plans is List) {
      plans.removeWhere((e) => e is Map && '${e['debtId']}' == id);
    }
    final recs = state.raw['debtRepaymentRecords'];
    if (recs is List) {
      recs.removeWhere((e) => e is Map && '${e['debtId']}' == id);
    }
    return true;
  }

  void saveDebtPlan(String debtId, List<Map<String, dynamic>> rows) {
    final list = _finRawList('debtRepaymentPlans');
    list.removeWhere((e) => e is Map && '${e['debtId']}' == debtId);
    list.add(<String, dynamic>{
      'id': _finNewId('dp'),
      'debtId': debtId,
      'generatedAt': DateTime.now().toUtc().toIso8601String(),
      'rows': <dynamic>[
        for (final r in rows) Map<String, dynamic>.from(r)
      ],
    });
  }

  List<Map<String, dynamic>> debtPlanRowsOf(String debtId) {
    for (final p in _finList('debtRepaymentPlans')) {
      if ('${p['debtId']}' == debtId && p['rows'] is List) {
        return [
          for (final r in p['rows'] as List)
            if (r is Map) r.cast<String, dynamic>()
        ];
      }
    }
    return const [];
  }

  /// 登记一笔还款：扣减剩余本金，写还款记录；可选同时生成账本支出流水。
  Map<String, dynamic>? recordDebtRepayment(
    String debtId, {
    required int principalCents,
    int interestCents = 0,
    DateTime? at,
    String note = '',
    String? accountId,
    String? catId,
    bool addToLedger = false,
    String kind = 'payment',
  }) {
    final d = debtAccountRaw(debtId);
    if (d == null) return null;
    if (principalCents < 0 || interestCents < 0) return null;
    if (principalCents == 0 && interestCents == 0) return null;
    final remaining = _finInt(d['remainingCents']);
    final principalPaid = principalCents > remaining ? remaining : principalCents;
    d['remainingCents'] = remaining - principalPaid;
    if ((d['remainingCents'] as num) <= 0) {
      d['status'] = 'settled';
      d['settledAt'] = DateTime.now().toUtc().toIso8601String();
    }
    final now = at ?? DateTime.now();
    String? recordId;
    if (addToLedger) {
      final cur = '${d['currency'] ?? baseCurrency()}';
      final rec = addRecord(<String, dynamic>{
        'type': 'expense',
        'amount': (principalPaid + interestCents) / 100.0,
        'currency': cur,
        'catId': (catId == null || catId.isEmpty) ? 'other' : catId,
        'accountId': accountId,
        'note': note.trim().isEmpty ? '还款 · ${d['name']}' : note.trim(),
        'date': '${dateKey(now)}T${pad2(now.hour)}:${pad2(now.minute)}',
        'extra': <String, dynamic>{'debtId': debtId, 'debtRepayKind': kind},
      });
      recordId = rec.id;
    }
    final entry = <String, dynamic>{
      'id': _finNewId('dr'),
      'debtId': debtId,
      'date': dateKey(now),
      'principalCents': principalPaid,
      'interestCents': interestCents,
      'amountCents': principalPaid + interestCents,
      'kind': kind,
      'note': note,
      'recordId': recordId,
      'createdAt': now.toUtc().toIso8601String(),
    };
    _finRawList('debtRepaymentRecords').insert(0, entry);
    return entry;
  }

  /// 独立债务（未关联账户、需单独计入总负债）的剩余本金合计（分）。
  /// 关联了既有负债账户的债务视为该账户负债的明细说明，不重复计入。
  int standaloneDebtCents({bool includeSettled = false}) {
    var sum = 0;
    for (final d in debtAccounts) {
      if (!includeSettled && '${d['status']}' == 'settled') continue;
      final linked = '${d['linkedAccountId'] ?? ''}';
      if (linked.isNotEmpty) {
        final acc = account(linked);
        if (acc != null && acc.isDebt) continue; // 已计入账户负债，避免重复
      }
      sum += _finInt(d['remainingCents']);
    }
    return sum;
  }

  /// 每日债务快照（与 netDaily 同口径）：账户负债 + 独立债务，用于报告里的负债变化。
  bool snapDebt(String dayKey) {
    final s = state.settings.raw;
    final v = s['debtDaily'];
    final Map<String, dynamic> daily;
    if (v is Map<String, dynamic>) {
      daily = v;
    } else {
      daily = <String, dynamic>{};
      s['debtDaily'] = daily;
    }
    final standaloneYuan = round2(standaloneDebtCents() / 100.0);
    final total = round2(accountTotals().debts + standaloneYuan);
    // 独立债务单独留存一份，净资产中心据此把历史快照对齐到「含债务中心负债」口径
    final sdRaw = s['standaloneDebtDaily'];
    final Map<String, dynamic> sd;
    if (sdRaw is Map<String, dynamic>) {
      sd = sdRaw;
    } else {
      sd = <String, dynamic>{};
      s['standaloneDebtDaily'] = sd;
    }
    final unchanged = daily[dayKey] == total && sd[dayKey] == standaloneYuan;
    if (unchanged) return false;
    daily[dayKey] = total;
    sd[dayKey] = standaloneYuan;
    if (daily.length > 800) {
      final keys = daily.keys.toList()..sort();
      for (final k in keys.take(keys.length - 800)) {
        daily.remove(k);
      }
    }
    if (sd.length > 800) {
      final keys = sd.keys.toList()..sort();
      for (final k in keys.take(keys.length - 800)) {
        sd.remove(k);
      }
    }
    return true;
  }

  Map<String, dynamic> get debtDaily {
    final v = state.settings.raw['debtDaily'];
    if (v is Map<String, dynamic>) return v;
    return const <String, dynamic>{};
  }

  Map<String, dynamic> get standaloneDebtDaily {
    final v = state.settings.raw['standaloneDebtDaily'];
    if (v is Map<String, dynamic>) return v;
    return const <String, dynamic>{};
  }

  // ---------------------------------------------------------------------------
  // 4) 多币种：自定义币种 + 汇率历史
  // ---------------------------------------------------------------------------

  List<Map<String, dynamic>> get exchangeRates => _finList('exchangeRates');

  /// 自定义币种列表（存 settings.customCurrencies，随设置备份/同步）。
  List<Map<String, dynamic>> get customCurrencies {
    final s = state.settings.raw;
    final v = s['customCurrencies'] is List
        ? s['customCurrencies'] as List
        : (s['customCurrencies'] = <dynamic>[]);
    return [
      for (final e in v)
        if (e is Map<String, dynamic>) e else if (e is Map) e.cast<String, dynamic>()
    ];
  }

  bool addCustomCurrency({
    required String code,
    required String name,
    String symbol = '',
    num? rate,
  }) {
    final c = code.trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{2,6}$').hasMatch(c)) return false;
    if (c == baseCurrency()) return false;
    final list = customCurrencies;
    if (list.any((e) => '${e['code']}' == c)) return false;
    final rawList = state.settings.raw['customCurrencies'] as List;
    rawList.add(<String, dynamic>{
      'code': c,
      'name': name.trim().isEmpty ? c : name.trim(),
      'symbol': symbol.trim().isEmpty ? c : symbol.trim(),
      'rate': rate != null && rate > 0 ? rate.toDouble() : null,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    });
    if (rate != null && rate > 0) {
      setRateWithHistory(c, rate);
    } else if (state.settings.rates[c] == null) {
      // 没填汇率时先落内置兜底汇率，保证 rateOf 能给出数值
      final builtin = kBuiltinRates[c];
      if (builtin != null && builtin > 0) setRateWithHistory(c, builtin);
    }
    return true;
  }

  bool removeCustomCurrency(String code) {
    final c = code.trim().toUpperCase();
    final rawList = state.settings.raw['customCurrencies'];
    if (rawList is! List) return false;
    final before = rawList.length;
    rawList.removeWhere((e) => e is Map && '${e['code']}' == c);
    if (rawList.length == before) return false;
    final rates = state.settings.raw['rates'];
    if (rates is Map) rates.remove(c);
    return true;
  }

  /// 记录一条汇率历史（1 [code] = [rate] 本位币）。同日同值去重；最多保留 400 条。
  void recordExchangeRate(String code, double rate, {String source = 'manual'}) {
    final c = code.trim().toUpperCase();
    if (c.isEmpty || !(rate > 0) || !rate.isFinite) return;
    final base = baseCurrency();
    final today = dateKey(DateTime.now());
    final list = exchangeRates;
    for (final r in list) {
      if ('${r['code']}' == c &&
          '${r['base']}' == base &&
          '${r['date']}' == today &&
          _finDouble(r['rate']) == rate &&
          '${r['source']}' == source) {
        return;
      }
    }
    final raw = _finRawList('exchangeRates');
    raw.insert(0, <String, dynamic>{
      'id': _finNewId('fx'),
      'code': c,
      'base': base,
      'rate': rate,
      'date': today,
      'source': source,
      'at': DateTime.now().toUtc().toIso8601String(),
    });
    if (raw.length > 400) raw.removeRange(400, raw.length);
  }

  /// 手动设汇率 + 写历史（页面统一走这里）。
  void setRateWithHistory(String code, num v) {
    if (!(v > 0)) return;
    setRate(code, v);
    recordExchangeRate(code, v.toDouble(), source: 'manual');
  }

  /// 在线汇率 + 写历史；返回写入数量。
  int applyOnlineRatesWithHistory(Map<String, double> rates) {
    final n = applyOnlineRates(rates);
    rates.forEach((k, v) {
      if (v > 0) recordExchangeRate(k, v, source: 'online');
    });
    return n;
  }

  // ---------------------------------------------------------------------------
  // 5) 发票与凭证
  // ---------------------------------------------------------------------------

  List<Map<String, dynamic>> get transactionAttachments =>
      _finList('transactionAttachments');

  Map<String, dynamic> addAttachment(Map<String, dynamic> input) {
    final item = <String, dynamic>{
      'id': _finNewId('att'),
      'recordId': '${input['recordId'] ?? ''}',
      'kind': const ['receipt', 'invoice', 'voucher'].contains('${input['kind']}')
          ? '${input['kind']}'
          : 'receipt',
      'title': '${input['title'] ?? ''}'.trim(),
      'note': '${input['note'] ?? ''}',
      'amountCents': _finInt(input['amountCents']),
      'invoiceNo': '${input['invoiceNo'] ?? ''}'.trim(),
      'date': '${input['date'] ?? dateKey(DateTime.now())}',
      'imagePath': '${input['imagePath'] ?? ''}',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };
    _finRawList('transactionAttachments').insert(0, item);
    return item;
  }

  bool updateAttachment(String id, Map<String, dynamic> patch) {
    for (final a in transactionAttachments) {
      if ('${a['id']}' != id) continue;
      for (final k in const [
        'recordId',
        'title',
        'note',
        'invoiceNo',
        'date',
        'imagePath'
      ]) {
        if (patch[k] != null) a[k] = '${patch[k]}';
      }
      if (patch['kind'] != null &&
          const ['receipt', 'invoice', 'voucher'].contains('${patch['kind']}')) {
        a['kind'] = '${patch['kind']}';
      }
      if (patch['amountCents'] != null) {
        a['amountCents'] = _finInt(patch['amountCents']);
      }
      return true;
    }
    return false;
  }

  bool removeAttachment(String id) {
    final list = _finRawList('transactionAttachments');
    final before = list.length;
    list.removeWhere((e) => e is Map && '${e['id']}' == id);
    return list.length < before;
  }

  List<Map<String, dynamic>> attachmentsOfRecord(String recordId) {
    if (recordId.isEmpty) return const [];
    return [
      for (final a in transactionAttachments)
        if ('${a['recordId'] ?? ''}' == recordId) a
    ];
  }

  // ---------------------------------------------------------------------------
  // 6) 财务健康分历史 / 财务报告 / 异常标记 / 现金流预测快照 / 导入批次
  // ---------------------------------------------------------------------------

  List<Map<String, dynamic>> get healthScoreHistory =>
      _finList('healthScoreHistory');

  /// 记录某月健康分（同月覆盖），用于展示评分变化。
  void recordHealthScore(String month, int score, Map<String, int> dims) {
    final list = healthScoreHistory;
    for (final e in list) {
      if ('${e['month']}' == month && e['score'] == score) {
        // 同月同分不重复写，避免每次打开页面都改数据
        return;
      }
    }
    final raw = _finRawList('healthScoreHistory');
    raw.removeWhere((e) => e is Map && '${e['month']}' == month);
    raw.add(<String, dynamic>{
      'month': month,
      'score': score,
      'dims': <String, dynamic>{for (final kv in dims.entries) kv.key: kv.value},
      'at': DateTime.now().toUtc().toIso8601String(),
    });
    raw.sort((a, b) => '${(a as Map)['month']}'.compareTo('${(b as Map)['month']}'));
    if (raw.length > 60) raw.removeRange(0, raw.length - 60);
  }

  List<Map<String, dynamic>> get financialReports => _finList('financialReports');

  /// 保存 / 更新一份报告（同 kind + period 覆盖）。
  Map<String, dynamic> saveFinancialReport(Map<String, dynamic> report) {
    final kind = '${report['kind'] ?? 'monthly'}';
    final period = '${report['period'] ?? ''}';
    final raw = _finRawList('financialReports');
    raw.removeWhere((e) => e is Map && '${e['kind']}' == kind && '${e['period']}' == period);
    final item = <String, dynamic>{
      'id': _finNewId('rep'),
      'kind': kind,
      'period': period,
      'generatedAt': DateTime.now().toUtc().toIso8601String(),
      'title': '${report['title'] ?? ''}',
      'summary': '${report['summary'] ?? ''}',
      'data': report['data'] ?? <String, dynamic>{},
      'markdown': '${report['markdown'] ?? ''}',
    };
    raw.insert(0, item);
    if (raw.length > 120) raw.removeRange(120, raw.length);
    return item;
  }

  bool removeFinancialReport(String id) {
    final raw = _finRawList('financialReports');
    final before = raw.length;
    raw.removeWhere((e) => e is Map && '${e['id']}' == id);
    return raw.length < before;
  }

  Map<String, dynamic> _anomalyMarkStore() {
    final s = state.settings.raw;
    final v = s['anomalyMarks'];
    if (v is Map<String, dynamic>) return v;
    final m = <String, dynamic>{};
    s['anomalyMarks'] = m;
    return m;
  }

  /// 用户对异常项的标记：'normal'（正常）/ 'abnormal'（确认异常）。
  String? anomalyMarkOf(String key) => _anomalyMarkStore()[key] is Map
      ? '${(_anomalyMarkStore()[key] as Map)['status']}'
      : null;

  void markAnomaly(String key, String status) {
    if (status != 'normal' && status != 'abnormal') return;
    _anomalyMarkStore()[key] = <String, dynamic>{
      'status': status,
      'at': DateTime.now().toUtc().toIso8601String(),
    };
  }

  void clearAnomalyMark(String key) => _anomalyMarkStore().remove(key);

  /// 异常检测阈值配置（存 settings.anomalyConfig）。
  Map<String, dynamic> get anomalyConfig {
    final s = state.settings.raw;
    final v = s['anomalyConfig'];
    if (v is Map<String, dynamic>) return v;
    final m = <String, dynamic>{
      'largeAmountYuan': 1000.0,
      'duplicateWindowHours': 48,
      'duplicateMinYuan': 20.0,
      'periodicIncreasePct': 20.0,
      'categoryIncreasePct': 50.0,
    };
    s['anomalyConfig'] = m;
    return m;
  }

  void setAnomalyConfig(String key, num value) {
    anomalyConfig[key] = value;
  }

  List<Map<String, dynamic>> get cashflowForecasts => _finList('cashflowForecasts');

  void recordCashflowForecast(Map<String, dynamic> snapshot) {
    final raw = _finRawList('cashflowForecasts');
    raw.insert(0, <String, dynamic>{
      'id': _finNewId('cf'),
      'at': DateTime.now().toUtc().toIso8601String(),
      ...snapshot,
    });
    if (raw.length > 30) raw.removeRange(30, raw.length);
  }

  List<Map<String, dynamic>> get importBatches => _finList('importBatches');

  Map<String, dynamic> addImportBatch(Map<String, dynamic> input) {
    final item = <String, dynamic>{
      'id': _finNewId('imp'),
      'at': DateTime.now().toUtc().toIso8601String(),
      'source': '${input['source'] ?? 'csv'}',
      'format': '${input['format'] ?? ''}',
      'count': _finInt(input['count']),
      'recordIds': <dynamic>[for (final e in (input['recordIds'] as List? ?? const [])) '$e'],
      'undone': false,
      'undoneAt': null,
    };
    _finRawList('importBatches').insert(0, item);
    if ((state.raw['importBatches'] as List).length > 50) {
      (state.raw['importBatches'] as List).removeRange(50, (state.raw['importBatches'] as List).length);
    }
    return item;
  }

  bool markImportBatchUndone(String id) {
    for (final b in importBatches) {
      if ('${b['id']}' == id) {
        b['undone'] = true;
        b['undoneAt'] = DateTime.now().toUtc().toIso8601String();
        return true;
      }
    }
    return false;
  }

  // ---------------------------------------------------------------------------
  // 7) 家庭共享账本
  // ---------------------------------------------------------------------------

  List<Map<String, dynamic>> get householdMembers => _finList('householdMembers');
  List<Map<String, dynamic>> get householdConflicts => _finList('householdConflicts');

  bool get householdEnabled => householdMembers.isNotEmpty;

  String? get activeMemberId {
    final v = state.settings.raw['activeMemberId'];
    final s = v == null ? '' : '$v';
    if (s.isNotEmpty && householdMemberById(s) != null) return s;
    return householdMembers.isEmpty ? null : '${householdMembers.first['id']}';
  }

  Map<String, dynamic>? householdMemberById(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final m in householdMembers) {
      if ('${m['id']}' == id) return m;
    }
    return null;
  }

  String get activeMemberRole =>
      '${householdMemberById(activeMemberId)?['role'] ?? 'owner'}';

  Map<String, dynamic> addHouseholdMember(Map<String, dynamic> input) {
    final list = householdMembers;
    final isFirst = list.isEmpty;
    final role = isFirst
        ? 'owner'
        : (const ['owner', 'admin', 'member', 'viewer'].contains('${input['role']}')
            ? '${input['role']}'
            : 'member');
    final item = <String, dynamic>{
      'id': _finNewId('hm'),
      'name': '${input['name'] ?? ''}'.trim().isEmpty
          ? '成员${list.length + 1}'
          : '${input['name']}'.trim(),
      'role': role,
      'color': '${input['color'] ?? ''}',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };
    _finRawList('householdMembers').add(item);
    final s = state.settings.raw;
    if (isFirst || '${s['activeMemberId'] ?? ''}'.isEmpty) {
      s['activeMemberId'] = item['id'];
    }
    return item;
  }

  bool updateHouseholdMember(String id, Map<String, dynamic> patch) {
    final m = householdMemberById(id);
    if (m == null) return false;
    if (patch['name'] != null && '${patch['name']}'.trim().isNotEmpty) {
      m['name'] = '${patch['name']}'.trim();
    }
    if (patch['role'] != null &&
        const ['owner', 'admin', 'member', 'viewer'].contains('${patch['role']}')) {
      // 至少保留一名 owner
      if ('${m['role']}' == 'owner' && '${patch['role']}' != 'owner') {
        final owners = householdMembers.where((e) => '${e['role']}' == 'owner').length;
        if (owners <= 1) return false;
      }
      m['role'] = '${patch['role']}';
    }
    if (patch['color'] != null) m['color'] = '${patch['color']}';
    return true;
  }

  bool removeHouseholdMember(String id) {
    final m = householdMemberById(id);
    if (m == null) return false;
    if ('${m['role']}' == 'owner') {
      final owners = householdMembers.where((e) => '${e['role']}' == 'owner').length;
      if (owners <= 1) return false;
    }
    final raw = _finRawList('householdMembers');
    raw.removeWhere((e) => e is Map && '${e['id']}' == id);
    // 私有账本 / 账户归属转移给剩余 owner，避免数据变孤儿
    final fallback = householdMembers.isEmpty ? '' : '${householdMembers.first['id']}';
    for (final l in state.ledgers) {
      if ('${l.raw['ownerMemberId'] ?? ''}' == id) l.raw['ownerMemberId'] = fallback;
    }
    for (final a in state.accounts) {
      if ('${a.raw['ownerMemberId'] ?? ''}' == id) a.raw['ownerMemberId'] = fallback;
    }
    if ('${state.settings.raw['activeMemberId'] ?? ''}' == id) {
      state.settings.raw['activeMemberId'] = fallback;
    }
    return true;
  }

  void setActiveMember(String id) {
    if (householdMemberById(id) == null) return;
    state.settings.raw['activeMemberId'] = id;
  }

  /// 当前成员是否有权访问某账本。
  /// - 未启用家庭账本（无成员）时恒为 true，保持旧行为；
  /// - 私有账本仅账本所有者可见（owner 角色也不越权看别人的私人账本）；
  /// - 共享账本：owner/admin 全可访问，其余成员必须在 memberIds 内（空 = 全员）。
  bool canAccessLedger(String ledgerName, {String? memberId}) {
    if (!householdEnabled) return true;
    final mid = memberId ?? activeMemberId;
    if (mid == null || mid.isEmpty) return true;
    Map<String, dynamic>? lraw;
    for (final l in state.ledgers) {
      if (l.name == ledgerName) {
        lraw = l.raw;
        break;
      }
    }
    if (lraw == null) return true;
    final scope = '${lraw['scope'] ?? 'shared'}';
    if (scope == 'private') return '${lraw['ownerMemberId'] ?? ''}' == mid;
    final role = '${householdMemberById(mid)?['role'] ?? 'member'}';
    if (role == 'owner' || role == 'admin') return true;
    final ids = lraw['memberIds'];
    if (ids is List && ids.isNotEmpty) {
      return ids.map((e) => '$e').contains(mid);
    }
    return true;
  }

  bool canEditLedger(String ledgerName, {String? memberId}) {
    if (ledgerIsClosed(ledgerName)) return false;
    if (!canAccessLedger(ledgerName, memberId: memberId)) return false;
    if (!householdEnabled) return true;
    final role = '${householdMemberById(memberId ?? activeMemberId)?['role'] ?? 'member'}';
    return role != 'viewer';
  }

  /// 当前成员是否有权访问某账户（私有账户仅所有者可见）。
  bool canAccessAccount(Account a, {String? memberId}) {
    if (!householdEnabled) return true;
    final mid = memberId ?? activeMemberId;
    if (mid == null || mid.isEmpty) return true;
    final scope = '${a.raw['scope'] ?? 'shared'}';
    if (scope == 'private') return '${a.raw['ownerMemberId'] ?? ''}' == mid;
    return true;
  }

  /// 当前成员可见的账本列表（UI 选择器使用）。
  List<Ledger> get visibleLedgers =>
      state.ledgers.where((l) => canAccessLedger(l.name)).toList();

  /// 家庭共享开关 / 账本归属设置。
  void setLedgerSharing(String ledgerName, {String? scope, String? ownerMemberId, List<String>? memberIds}) {
    for (final l in state.ledgers) {
      if (l.name != ledgerName) continue;
      if (scope != null) l.raw['scope'] = scope;
      if (ownerMemberId != null) l.raw['ownerMemberId'] = ownerMemberId;
      if (memberIds != null) l.raw['memberIds'] = <dynamic>[...memberIds];
      return;
    }
  }

  void setAccountSharing(String accountId, {String? scope, String? ownerMemberId}) {
    final a = account(accountId);
    if (a == null) return;
    if (scope != null) a.raw['scope'] = scope;
    if (ownerMemberId != null) a.raw['ownerMemberId'] = ownerMemberId;
  }

  /// 带版本校验的编辑：若 [baseUpdatedAt] 与记录当前的 hhUpdatedAt 不一致，
  /// 说明别的成员已改过 → 不覆盖，写入家庭冲突表等待用户裁决，返回 null。
  Record? editRecordVersioned(
    String id,
    Map<String, dynamic> input, {
    String? baseUpdatedAt,
    String? memberId,
  }) {
    final rid = id;
    Map<String, dynamic>? cur;
    final rawList = state.raw['records'];
    if (rawList is List) {
      for (final e in rawList) {
        if (e is Map && '${e['id']}' == rid) {
          cur = e is Map<String, dynamic> ? e : e.cast<String, dynamic>();
          break;
        }
      }
    }
    if (cur == null) return null;
    final curVersion = '${cur['hhUpdatedAt'] ?? ''}';
    if (baseUpdatedAt != null && baseUpdatedAt != curVersion) {
      final conflicts = _finRawList('householdConflicts');
      // 同一记录同一远端版本只留一条未解决冲突
      final dup = conflicts.any((e) =>
          e is Map &&
          '${e['entityId']}' == rid &&
          e['resolved'] != true &&
          '${e['remoteUpdatedAt']}' == baseUpdatedAt);
      if (!dup) {
        conflicts.insert(0, <String, dynamic>{
          'id': _finNewId('hc'),
          'entity': 'record',
          'entityId': rid,
          'local': <String, dynamic>{...cur},
          'remote': <String, dynamic>{...input},
          'localUpdatedAt': curVersion,
          'remoteUpdatedAt': baseUpdatedAt,
          'localBy': '${cur['hhUpdatedBy'] ?? ''}',
          'remoteBy': memberId ?? activeMemberId ?? '',
          'at': DateTime.now().toUtc().toIso8601String(),
          'resolved': false,
          'resolution': '',
        });
      }
      return null;
    }
    final upd = updateRecord(rid, input);
    if (upd != null) {
      // updateRecord 可能替换/重建了 raw，重新取一次引用再写版本
      if (rawList is List) {
        for (final e in rawList) {
          if (e is Map && '${e['id']}' == rid) {
            final m = e is Map<String, dynamic> ? e : e.cast<String, dynamic>();
            m['hhUpdatedAt'] = DateTime.now().toUtc().toIso8601String();
            m['hhUpdatedBy'] = memberId ?? activeMemberId ?? '';
            break;
          }
        }
      }
    }
    return upd;
  }

  /// 解决冲突：'local' 保留本机版本；'remote' 用远端快照覆盖本机。
  bool resolveHouseholdConflict(String conflictId, String choice) {
    for (final c in householdConflicts) {
      if ('${c['id']}' != conflictId) continue;
      if (c['resolved'] == true) return false;
      if (choice == 'remote' && c['remote'] is Map) {
        final patch = Map<String, dynamic>.from(c['remote'] as Map);
        updateRecord('${c['entityId']}', patch);
      }
      c['resolved'] = true;
      c['resolution'] = choice;
      c['resolvedAt'] = DateTime.now().toUtc().toIso8601String();
      return true;
    }
    return false;
  }
}