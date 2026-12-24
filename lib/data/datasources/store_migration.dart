part of 'store.dart';

extension StoreMigration on Store {
  /// 系统账单：余额调整 / 账户创建 / 带 adjustment 标记的老账单。
  /// 它们的类型就是名字本身，不属于支出、收入、转账任何一种。
  bool isSystemRecord(Record r) => _isSystemRecordRaw(r.raw);

  /// 修复 v1.6.6 转账换汇损益单漏写 `id` 的问题。
  ///
  /// 空 id 记录不会进入 `RecordIndex.byId`，账单列表能显示但点进去详情页
  /// 按 id 查不到，表现为「账单不存在 / 无法查看」。幂等：给所有 id 为空
  /// 的记录补唯一 id（不只限损益单，任何历史脏数据一并修复），返回修复条数。
  int repairMissingRecordIds() {
    final list = state.raw['records'];
    if (list is! List) return 0;
    final used = <String>{};
    var fixed = 0;
    for (final e in list) {
      if (e is! Map) continue;
      final id = '${e['id'] ?? ''}';
      if (id.isNotEmpty) {
        used.add(id);
        continue;
      }
      var nid = _uid();
      while (used.contains(nid)) {
        nid = _uid();
      }
      e['id'] = nid;
      used.add(nid);
      fixed++;
    }
    if (fixed > 0) markRecordsChanged();
    return fixed;
  }

  /// 清理历史数据里被误算到系统账单（余额调整 / 账户创建）上的 RC 积分字段。
  /// 幂等：只动确实带 rc 字段的系统账单，返回是否发生变化。
  bool _repairSystemRecordRc() {
    bool changed = false;
    for (final r in records) {
      final raw = r.raw;
      if (!_isSystemRecordRaw(raw)) continue;
      const keys = <String>[
        'rcAccountId',
        'rcPoints',
        'rcBasePoints',
        'rcChoicePoints',
        'rcChoiceEligible',
        'rcMainlandPoints',
        'rcMainlandEligible',
        'rcTravelPoints',
        'rcDiningPoints',
        'rcRemainder',
        'rcCarryIn',
        'rcCarryBonus',
        'rcPostPoints',
        'rcFracIn',
        'rcFracOut',
        'rcSubCurrency',
        'rcPostDate',
        'rcStatus',
        'rcArrivedPoints',
        'rcPostLogs',
        'rcSpendAmount',
        'rcRate',
        'rcManual',
      ];
      for (final k in keys) {
        if (raw.containsKey(k)) {
          raw.remove(k);
          changed = true;
        }
      }
    }
    return changed;
  }

  /// 系统账单（余额调整 / 账户创建 / 带 adjustment 标记）统一标记为
  /// 不计收支、不计预算。用于修复早期版本生成的、缺少标记的老数据。
  bool normalizeSystemRecordFlags() {
    markRecordsChanged();
    var changed = false;
    for (final r in records) {
      final isSystem = isSystemRecord(r);
      if (!isSystem) continue;
      if (r.raw['excludeFromStats'] != true ||
          r.raw['excludeFromBudget'] != true) {
        r.raw['excludeFromStats'] = true;
        r.raw['excludeFromBudget'] = true;
        changed = true;
      }
    }
    markRecordsChanged();
    return changed;
  }

  /// 修复旧版 RC 展示账单缺 [rcCreditOf] 关联导致「修改积分」读不到源单的问题：
  /// 移除缺关联的旧账单（不影响余额），再从源消费单重建，带关联的原样保留。
  bool relinkLegacyRcCreditRecords() {
    markRecordsChanged();
    final list = state.raw['records'] as List?;
    if (list == null) return false;
    var changed = false;
    // 1) 清掉缺关联的旧 RC 展示账单（noBalance，不触碰积分账户余额）
    for (var i = list.length - 1; i >= 0; i--) {
      final e = list[i];
      if (e is Map &&
          e['rcCreditRecord'] == true &&
          '${e['rcCreditOf'] ?? ''}'.isEmpty) {
        list.removeAt(i);
        changed = true;
      }
    }
    // 2) 从源账单重新生成带 rcCreditOf 的 RC 账单
    final batch = RcCreditBatchIndex(list);
    for (final r in records) {
      if (_syncRcCreditRecord(r.raw, batch: batch)) changed = true;
    }
    batch.flush();
    markRecordsChanged();
    return changed;
  }

  bool normalizeRulesToCurrent() {
    markRecordsChanged();
    // 先补缺失 id：后续按 id 建索引 / 级联 / 去重的迁移都依赖它。
    repairMissingRecordIds();
    var changed = normalizeSystemRecordFlags();
    // 系统账单（余额调整 / 账户创建）不参与积分：清掉历史上被误算的 rc 字段，
    // 后续遍历里 _syncRcCreditRecord 会据清理后的状态删掉对应展示账单。
    if (_repairSystemRecordRc()) changed = true;
    // v7：历史重复券包编号重分配；旧代充 charge 流水补 noBalance 并回补多扣余额。
    if (migrateBenefitData()) changed = true;
    // v5：修复旧版 RC 积分账单缺 rcCreditOf 导致「修改积分」改不了
    if (relinkLegacyRcCreditRecords()) changed = true;
    // RC 积分改为「余数跨笔累计 + 全部手动到账」：
    // 清掉旧的自动到账日期，并按新规则重算未入账积分（幂等）。
    if (_migrateRcManualArrival()) changed = true;
    if (repairRcRemainderCarry()) changed = true;
    final base = baseCurrency();
    final batch =
        RcCreditBatchIndex(state.raw['records'] as List? ?? <dynamic>[]);
    markRecordsChanged();
    for (final r in records) {
      final raw = r.raw;
      // 补币种：优先账户币种，否则基础币种
      if ('${raw['currency'] ?? ''}'.isEmpty) {
        final acc = account('${raw['accountId'] ?? ''}');
        raw['currency'] =
            (acc != null && acc.currency.isNotEmpty) ? acc.currency : base;
        changed = true;
      }
      // 补统计 / 预算开关：默认收支都计入，转账都不计
      if (raw['excludeFromStats'] == null) {
        raw['excludeFromStats'] = r.type == 'transfer';
        changed = true;
      }
      if (raw['excludeFromBudget'] == null) {
        raw['excludeFromBudget'] = r.type == 'transfer';
        changed = true;
      }
      // 已入账积分但缺到账明细：补一条，保证「入账必有记录」
      if (_ensureRcPostLog(raw)) changed = true;
      // 到账额整数化 / 不超上限 / 跟随总分对齐（旧版曾把 215.6 分原样入账）。
      // 必须排在去重之前：先把半截分收敛成整数，去重才不会误判成「明细少了」。
      if (_alignRcArrived(raw)) changed = true;
      // 核销历史「手动 + 自动」重复入账的积分（明细合计 > 已到账）
      if (_repairDuplicateRcArrival(raw)) changed = true;
      // 已入账积分补生成 RC 积分账单（账户详情 / 账单页可见），幂等
      if (_syncRcCreditRecord(raw, batch: batch)) changed = true;
    }
    batch.flush();
    markRecordsChanged();
    return changed;
  }

  /// 权益历史数据安全迁移（幂等，可重复调用）：
  /// 1) 重复的券包编号：保留第一个原编号，其余重新分配唯一编号并记下 legacyId，
  ///    避免旧数据因编号碰撞无法编辑 / 删除 / 登记。历史流水按原编号保留，不重排。
  /// 2) 旧代充 charge 流水：早期版本把「充电自付」也扣了一次账户余额（与预存/退款
  ///    差额重复）。对未标 noBalance 的 charge 流水先按删除支出方向回补多扣金额，
  ///    再标 noBalance 防止后续重复扣款。
  bool migrateBenefitData() {
    var changed = false;
    final benefitRaw = state.raw['benefits'];
    if (benefitRaw is List) {
      final seen = <String>{};
      // 重复编号重分配时，原实现用 benefitRaw.any 逐条 O(n) 查重；
      // 大量重复编号会退化成 O(n²)，先用 Set 快照一次建成 O(1) 查表。
      final existingIds = <String>{
        for (final e in benefitRaw)
          if (e is Map) '${e['id'] ?? ''}',
      };
      var seq = 0;
      var idChanged = false;
      for (final e in benefitRaw) {
        if (e is! Map) continue;
        final id = '${e['id'] ?? ''}';
        if (id.isNotEmpty && seen.add(id)) continue;
        String nextId;
        do {
          seq++;
          nextId = 'b${_uid()}m$seq';
        } while (seen.contains(nextId) || existingIds.contains(nextId));
        seen.add(nextId);
        if (id.isNotEmpty) e['legacyId'] = id;
        e['id'] = nextId;
        changed = true;
        idChanged = true;
      }
      // 就地改 id 不会改变列表与元素身份，包装索引会继续持有旧 key；
      // 换成一个新列表强制缓存失效，否则按新编号查不到券包。
      if (idChanged) {
        state.raw['benefits'] = List<dynamic>.from(benefitRaw);
      }
    }
    for (final r in records) {
      final raw = r.raw;
      if (raw['benefitRole'] != 'charge') continue;
      if (raw['noBalance'] == true) continue;
      final amt = num.tryParse('${raw['amount'] ?? 0}') ?? 0;
      // 旧流水曾实际多扣了这笔自付：先回补余额（_apply 的 -1 相当于撤销一笔支出）。
      if (amt > 0) _apply(raw, -1);
      raw['noBalance'] = true;
      raw['benefitLegacyBalanceFixed'] = true;
      changed = true;
    }
    return changed;
  }

  /// 一键修复基础问题（对齐 Web repairBasics）：只改引用与币种，不动金额
  int repairBasics() {
    markRecordsChanged();
    final accIds = {for (final a in state.accounts) a.id};
    final ledgerNames = {for (final l in state.ledgers) l.name};
    final seen = <String>{};
    var fixed = 0;
    for (final r in records) {
      if (seen.contains(r.id)) {
        r.raw['id'] = _uid();
        fixed++;
      }
      seen.add(r.id);
      if (r.currency.isEmpty) {
        r.raw['currency'] = account(r.accountId)?.currency ?? baseCurrency();
        fixed++;
      }
      if (r.ledger.isNotEmpty && !ledgerNames.contains(r.ledger)) {
        r.raw['ledger'] = state.ledger;
        fixed++;
      }
      if (r.accountId.isNotEmpty && !accIds.contains(r.accountId)) {
        r.raw['accountId'] = null;
        fixed++;
      }
      if (r.type == 'transfer' &&
          r.toAccountId != null &&
          !accIds.contains(r.toAccountId)) {
        r.raw['toAccountId'] = null;
        fixed++;
      }
      // 「到账账户」指向已删账户时必须摘掉字段（不能置空字符串），
      // 否则到账时 _apply 用 '' 去查账户仍查不到，钱加不进任何账户。
      if (r.settlementAccountId.isNotEmpty &&
          !accIds.contains(r.settlementAccountId)) {
        r.raw.remove('settlementAccountId');
        fixed++;
      }
      final claimAcc = '${r.raw['claimAccountId'] ?? ''}';
      if (claimAcc.isNotEmpty && !accIds.contains(claimAcc)) {
        r.raw.remove('claimAccountId');
        fixed++;
      }
    }
    // 分期计划 / 周期规则的账本归属悬空：生成的账单会落进不存在的账本，
    // 在任何账本视图都查不到，等于账单凭空消失。
    for (final key in ['periodic', 'periodicBills']) {
      final list = state.raw[key];
      if (list is! List) continue;
      for (final p in list) {
        if (p is! Map) continue;
        final lg = '${p['ledger'] ?? ''}';
        if (lg.isNotEmpty && !ledgerNames.contains(lg)) {
          p['ledger'] = state.ledger;
          fixed++;
        }
      }
    }
    // 分类预算里的悬空分类：分类删了没清干净留下的死条目
    final catBudget = state.raw['categoryBudget'];
    if (catBudget is Map) {
      final catIds = {for (final c in state.categories) c.id};
      for (final key in catBudget.keys.toList()) {
        if (!catIds.contains('$key')) {
          catBudget.remove(key);
          fixed++;
        }
      }
    }
    for (final a in state.accounts) {
      if (a.currency.isEmpty) {
        a.raw['currency'] = baseCurrency();
        fixed++;
      }
      if (a.balance.isFinite == false) {
        a.raw['balance'] = 0;
        fixed++;
      }
    }
    markRecordsChanged();
    return fixed;
  }

  /// 一次性迁移：修复 P95/P96 多币种拆分账户把欠款存成正数的问题。
  /// 负债账户欠款按 Web 口径应为负数；拆分出的账户(splitGroup 非空)必定是欠款，
  /// 其 balance > 0 时取负，subs 内各币种同理。不动普通账户，避免误伤真实溢缴款。
  /// 返回是否改动过数据。
  bool fixDebtSign() {
    if (state.raw['debtSignFixed'] == true) return false;
    var changed = false;
    for (final a in state.accounts) {
      if (a.splitGroup.isEmpty) continue;
      if (a.type != 'credit' && a.type != 'payable') continue;
      if (a.balance > 0) {
        a.raw['balance'] = -a.balance;
        changed = true;
      }
      final subs = a.raw['subs'];
      if (subs is List) {
        for (final s in subs) {
          if (s is Map && s['balance'] is num && (s['balance'] as num) > 0) {
            s['balance'] = -(s['balance'] as num);
            changed = true;
          }
        }
      }
    }
    state.raw['debtSignFixed'] = true;
    return changed;
  }

  /// 一次性迁移：旧版「延迟到账支出记账时不扣余额」改为「记账即扣原消费卡」后，
  /// 把升级前遗留、仍处于待到账状态的支出补扣到原卡。
  ///
  /// - 只处理 `pendingSettlement == true && type == 'expense'` 且无
  ///   `settlementDebited` 标记的旧记录；补扣后打标，保证幂等。
  /// - 旧语义下已到账部分曾扣过余额，因此只补扣「未到账差额」到原卡原币，
  ///   避免对已到账部分重复扣款。
  /// - 复用 [_apply] 的账户币种 / 子账户换算口径，与正常记账完全一致。
  /// - 必须在 `runAutoArrivals()` 之前执行：否则旧支出一旦被自动登记到账，
  ///   `pendingSettlement` 清零，而新代码到账分支不再扣款，就会漏扣。
  int backfillLegacySettlementDebits() {
    var count = 0;
    for (final r in records) {
      final raw = r.raw;
      if (raw['pendingSettlement'] != true || r.type != 'expense') continue;
      if (raw['settlementDebited'] == true) continue;

      final total = num.tryParse('${raw['amount'] ?? 0}') ?? 0;
      var arrived = num.tryParse('${raw['settlementArrivedAmount'] ?? 0}') ?? 0;
      // 老数据无 settlementArrivedAmount 时，从分批到账明细汇总已到账额
      if (raw['settlementArrivedAmount'] == null &&
          raw['arrivalBatches'] is List) {
        arrived = 0;
        for (final b in raw['arrivalBatches'] as List) {
          if (b is Map) arrived += num.tryParse('${b['amount'] ?? 0}') ?? 0;
        }
      }
      final remain = round2(total - arrived);
      if (remain > 0) {
        final acc = account('${raw['accountId'] ?? ''}');
        if (acc != null) {
          _apply(
            <String, dynamic>{
              'type': 'expense',
              'amount': remain,
              'currency': '${raw['currency'] ?? acc.currency}',
              'accountId': '${raw['accountId']}',
            },
            1,
          );
        }
      }
      raw['settlementDebited'] = true;
      count++;
    }
    if (count > 0) markRecordsChanged();
    return count;
  }
}
