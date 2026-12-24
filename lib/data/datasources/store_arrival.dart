part of 'store.dart';

extension StoreArrival on Store {
  /// 账单所在账本是否已封账（空值视为当前账本）。封账账本禁止任何写入。
  bool _recClosed(Map<String, dynamic> raw) =>
      ledgerIsClosed('${raw['ledger'] ?? ''}');

  /// 追加一条到账批次明细到主单：[{amount, currency, sourceAmount, accountId, date}, ...]。
  /// 四类待到账（退款/报销/转账在途/收支延迟）统一留痕，支持分批进不同卡、
  /// 不同币种。[amount] 是到账币种的实际金额；[sourceAmount] 是折合回账单
  /// 原币种的金额，用于剩余额度与全额到账判断。
  void _appendArrivalBatch(
    Map<String, dynamic> raw, {
    required num amount,
    required String accountId,
    String? currency,
    num? sourceAmount,
  }) {
    final list = (raw['arrivalBatches'] as List? ?? <dynamic>[])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    list.add(<String, dynamic>{
      'amount': round2(amount),
      if (currency != null && currency.isNotEmpty) 'currency': currency,
      if (sourceAmount != null) 'sourceAmount': round2(sourceAmount),
      'accountId': accountId,
      'date': isoNow(),
    });
    raw['arrivalBatches'] = list;
  }

  /// 清空到账批次明细（撤销到账 / 取消待到账时调用）。
  void _clearArrivalBatches(Map<String, dynamic> raw) =>
      raw.remove('arrivalBatches');

  /// 把一笔到账金额按收支方向记到指定账户（收支延迟到账分批入账用）。
  /// 与 _apply 的收支口径一致，但账户/金额/币种由参数指定，支持每批独立进
  /// 不同卡、不同币种（如港币支出、人民币到账）。
  void _applySettlementBatch(
    Map<String, dynamic> raw,
    String accountId,
    num amount,
    int dir, {
    String? currency,
  }) {
    if (amount <= 0) return;
    final acc = account(accountId);
    if (acc == null) return;
    final subs = accSubs(acc);
    final recCur = (currency != null && currency.isNotEmpty)
        ? currency
        : '${raw['currency'] ?? acc.currency}';
    final hit =
        subs.firstWhere((x) => x.code == recCur, orElse: () => subs.first);
    final inAcc = hit.code == recCur
        ? amount.toDouble()
        : accConvert(acc, amount, recCur, hit.code);
    if ('${raw['type']}' == 'income') {
      hit.balance = round2(hit.balance + inAcc * dir);
    } else {
      hit.balance = round2(hit.balance - inAcc * dir);
    }
    _syncAcc(acc, subs);
  }

  /// 收支延迟到账跨币种时，按本币口径生成一笔已实现汇兑损益从属账单。
  /// 只进收支统计（noBalance），不再改动账户余额——到账币种账户余额已由
  /// [_applySettlementBatch] 按实际到账额变动，避免重复扣款。
  ///
  /// 方向：收入（如港币应收、人民币到账）实际本币少于应收 = 汇兑损失；
  /// 支出（如港币应付、人民币购汇支付）实际购汇本币多于原币 = 汇兑损失。
  void _addSettlementFxRecord(
    Map<String, dynamic> main, {
    required String accountId,
    required String sourceCurrency,
    required num sourceAmount,
    required String arrivalCurrency,
    required num arrivalAmount,
  }) {
    if (sourceCurrency.isEmpty ||
        arrivalCurrency.isEmpty ||
        sourceCurrency == arrivalCurrency) {
      return;
    }
    final base = baseCurrency();
    final srcBase = convert(sourceAmount, sourceCurrency, base);
    final arriveBase = convert(arrivalAmount, arrivalCurrency, base);
    final isIncome = '${main['type']}' == 'income';
    // 收入：到账 - 应收；支出：应付 - 实际购汇支出。正=收益，负=损失。
    final fx = round2(isIncome ? arriveBase - srcBase : srcBase - arriveBase);
    if (fx.abs() < 0.01) return;
    final gain = fx > 0;
    final list = state.raw['records'] as List? ?? <dynamic>[];
    final e = <String, dynamic>{
      'id': _uid(),
      'type': gain ? 'income' : 'expense',
      'amount': fx.abs(),
      'currency': base,
      'catId': gain ? 'other_i' : 'other',
      'accountId': accountId,
      'date': isoNow(),
      'note': gain ? '汇兑收益 · 到账' : '汇兑损失 · 到账',
      'tagIds': const <String>[],
      'ledger': main['ledger'],
      'companionOf': '${main['id']}',
      'fxPnl': true,
      'arrivalExtra': true,
      'noBalance': true,
      'excludeFromBudget': true,
      'excludeFromStats': main['excludeFromStats'] == true,
      'fee': 0.0,
      'discount': 0,
    };
    list.insert(0, e);
    _apply(e, 1);
  }

  /// 某笔待到账「上一批用的到账卡」账户 ID（供弹层默认带出）。
  /// 无批次历史时返回空串，由调用方回退到记账时的预设账户。
  String lastArrivalAccountId(String id) {
    final rec = index.byId[id];
    if (rec == null) return '';
    final batches = rec.arrivalBatches;
    if (batches.isEmpty) return '';
    final last = '${batches.last['accountId'] ?? ''}';
    markRecordsChanged();
    return account(last) != null ? last : '';
  }

  /// 校准余额：差额生成一条「余额调整」账单，不计收支、不计预算。
  /// 通过 addRecord 落账，账户余额会随差额自动加减（避免再手动覆盖一次）。
  Record? addBalanceAdjustment(Account acc, String code, double diff) {
    markRecordsChanged();
    if (diff.abs() < 0.005) return null;
    markRecordsChanged();
    return addRecord({
      'type': diff > 0 ? 'income' : 'expense',
      'amount': diff.abs(),
      'currency': code,
      'catId': '',
      'accountId': acc.id,
      'note': '余额调整',
      'date': isoNow(),
      'ledger': acc.ledgerOf.isNotEmpty ? acc.ledgerOf : state.ledger,
      'excludeFromStats': true,
      'excludeFromBudget': true,
    });
  }

  /// 建账户时填了初始余额：在流水里留一条「账户创建」承载首笔金额。
  /// 该记录只用于展示与追溯，不再加减余额（余额本身已是输入值）；
  /// 删掉它会按反方向扣回，余额回到 0。
  void _recordAccountOpening(Account acc) {
    markRecordsChanged();
    final subs = accSubs(acc);
    if (subs.isEmpty) return;
    final list =
        state.raw['records'] as List? ?? (state.raw['records'] = <dynamic>[]);
    for (final s in subs) {
      final v = round2(s.balance);
      // 初始金额为 0 也留一条，方便看到「这个账户是从 0 起步的」
      list.insert(0, <String, dynamic>{
        'id': _uid(),
        'type': v < 0 ? 'expense' : 'income',
        'amount': v.abs(),
        'currency': s.code,
        'catId': '',
        'accountId': acc.id,
        'toAccountId': null,
        'note': '账户创建',
        'date': isoNow(),
        'photo': null,
        'fee': 0.0,
        'discount': 0,
        'tagIds': <String>[],
        'ledger': acc.ledgerOf.isNotEmpty ? acc.ledgerOf : state.ledger,
        'excludeFromStats': true,
        'excludeFromBudget': true,
      });
    }
  }

  /// 确认在途转账到账（可只登记部分金额，金额为转入币种）。
  /// [accountId] 可指定本次到账进入的账户（分批到账可进不同卡）；
  /// 不传或账户无效时沿用转账预设的转入账户。
  bool confirmTransferArrival(String id, {num? amount, String? accountId}) {
    markRecordsChanged();
    for (final r in records) {
      final raw = r.raw;
      if ('${raw['id'] ?? ''}' != id) continue;
      if (_recClosed(raw)) {
        markRecordsChanged();
        return false;
      }
      if (raw['type'] != 'transfer' || raw['pendingTransfer'] != true) {
        markRecordsChanged();
        return false;
      }
      final total = _transferCreditTotal(raw);
      final arrived = num.tryParse('${raw['transferArrivedAmount'] ?? 0}') ?? 0;
      final remain = round2(total - arrived);
      if (remain <= 0) return false;
      var take = amount == null ? remain : round2(amount);
      if (take <= 0) return false;
      if (take > remain) take = remain;
      final next = round2(arrived + take);
      raw['transferArrivedAmount'] = next;
      // 本次到账可进入用户选择的账户；不改变原始 toAccountId，
      // 避免影响转账总额/币种计算与后续分批到账。
      final target = (accountId != null && account(accountId) != null)
          ? accountId
          : '${raw['toAccountId'] ?? ''}';
      // 留痕本次到账账户：撤销到账时据此回退，避免分批到账改选卡片后退错账户
      raw['transferArrivedAccountId'] = target;
      _appendArrivalBatch(raw, amount: take, accountId: target);
      _applyTransferCreditAmount(raw, take.toDouble(), 1,
          targetAccountId: target);
      if (round2(total - next) <= 0.005) {
        raw['pendingTransfer'] = false;
        raw['transferExpectedAt'] = '';
        raw['transferArrivedAt'] = isoNow();
        _applySavingProgress(raw, 1);
      }
      markRecordsChanged();
      return true;
    }
    markRecordsChanged();
    return false;
  }

  /// 收支延迟到账：登记一笔到账金额（可部分），到账后才真正扣/加账户余额。
  /// 余额变动完全复用 _apply：先回退旧已到账额，改字段后再应用新已到账额，
  /// 净增量 = 本次到账额；完全到账时清标记并把 accountId 同步为到账账户。
  bool confirmSettlementArrival(String id,
      {num? amount,
      String? accountId,
      String? currency,
      bool full = false}) {
    markRecordsChanged();
    for (final r in records) {
      final raw = r.raw;
      if ('${raw['id'] ?? ''}' != id) continue;
      if (_recClosed(raw)) {
        markRecordsChanged();
        return false;
      }
      if (raw['pendingSettlement'] != true ||
          (raw['type'] != 'expense' && raw['type'] != 'income')) {
        markRecordsChanged();
        return false;
      }
      final total = num.tryParse('${raw['amount'] ?? 0}') ?? 0;
      final arrived =
          num.tryParse('${raw['settlementArrivedAmount'] ?? 0}') ?? 0;
      final remain = round2(total - arrived);
      if (remain <= 0) return false;
      final srcCur = '${raw['currency'] ?? baseCurrency()}';
      // 到账币种：本次选择优先，其次记账时预设，最后回退账单币种。
      final arriveCur = (currency != null && currency.isNotEmpty)
          ? currency
          : '${raw['settlementCurrency'] ?? srcCur}';
      final inputArrival = amount == null ? null : round2(amount);
      final cross = arriveCur != srcCur;
      final expectedArrival =
          cross ? round2(convert(remain, srcCur, arriveCur)) : remain;
      var takeSrc = remain;
      var takeArrival = expectedArrival;
      if (full) {
        // 全额结清：剩余原币全部核销，实际到账以填写金额为准，差额走汇兑损益。
        takeSrc = remain;
        takeArrival = inputArrival ?? expectedArrival;
      } else if (inputArrival != null) {
        takeSrc = cross
            ? round2(convert(inputArrival, arriveCur, srcCur))
            : inputArrival;
        if (takeSrc <= 0) return false;
        if (takeSrc > remain) takeSrc = remain;
        // 部分到账按原币比例折算到账币种，避免多入。
        takeArrival =
            cross ? round2(convert(takeSrc, srcCur, arriveCur)) : takeSrc;
      }
      if (takeSrc <= 0 || takeArrival <= 0) return false;
      final hadBatches = r.arrivalBatches.isNotEmpty;
      // 支出延迟到账采用「记账即扣原卡」：到账只做确认留痕，不再改动余额、
      // 不改 accountId、也不生成汇兑损益从属账单（避免重复扣款）。
      // 收入延迟到账仍按到账账户 / 到账币种实际入账。
      final isExpense = '${raw['type']}' == 'expense';
      // 本次到账账户：优先本次选择，否则沿用上批，否则原账户
      var target = (accountId != null && account(accountId) != null)
          ? accountId
          : '${raw['settlementAccountId'] ?? ''}';
      if (account(target) == null) target = '${raw['accountId'] ?? ''}';

      final next = round2(arrived + takeSrc);
      final done = round2(total - next) <= 0.005;
      if (hadBatches) {
        // 已有分批明细：本批独立入账到本次账户，不搬动之前批次
        raw['settlementAccountId'] = target;
        raw['settlementCurrency'] = arriveCur;
        _appendArrivalBatch(raw,
            amount: takeArrival,
            accountId: target,
            currency: arriveCur,
            sourceAmount: takeSrc);
        raw['settlementArrivedAmount'] = next;
        if (!isExpense) {
          _applySettlementBatch(raw, target, takeArrival, 1,
              currency: arriveCur);
          _addSettlementFxRecord(raw,
              accountId: target,
              sourceCurrency: srcCur,
              sourceAmount: takeSrc,
              arrivalCurrency: arriveCur,
              arrivalAmount: takeArrival);
        }
      } else {
        // 首笔 / 老数据无明细：沿用原「回退旧额→应用新额」口径，
        // 保证一次性全额到账与既有行为完全一致
        if (!isExpense) _apply(raw, -1);
        raw['settlementAccountId'] = target;
        raw['settlementCurrency'] = arriveCur;
        _appendArrivalBatch(raw,
            amount: takeArrival,
            accountId: target,
            currency: arriveCur,
            sourceAmount: takeSrc);
        raw['settlementArrivedAmount'] = next;
        if (!isExpense) {
          _applySettlementBatch(raw, target, takeArrival, 1,
              currency: arriveCur);
          _addSettlementFxRecord(raw,
              accountId: target,
              sourceCurrency: srcCur,
              sourceAmount: takeSrc,
              arrivalCurrency: arriveCur,
              arrivalAmount: takeArrival);
        }
      }
      if (done) {
        // 完全到账：收入转到普通口径并同步 accountId；支出保留原扣款卡，
        // 仅清待到账标记（余额已在记账时扣除）。
        if (!isExpense) raw['accountId'] = target;
        raw['pendingSettlement'] = false;
        raw['settlementExpectedAt'] = '';
        raw['settlementArrivedAt'] = isoNow();
      }
      markRecordsChanged();
      return true;
    }
    markRecordsChanged();
    return false;
  }

  /// 取消收支待到账标记：把已到账部分固化为普通收支（余额不变），
  /// 未到账部分作废（金额改为已到账额），避免已入账金额与账单不符。
  bool cancelSettlement(String id) {
    markRecordsChanged();
    for (final r in records) {
      final raw = r.raw;
      if ('${raw['id'] ?? ''}' != id) continue;
      if (_recClosed(raw)) return false;
      if (raw['pendingSettlement'] != true) return false;
      final arrived =
          num.tryParse('${raw['settlementArrivedAmount'] ?? 0}') ?? 0;
      final isExpense = '${raw['type']}' == 'expense';
      // 支出记账时已按全额扣原卡：回退全额后只重扣已到账额（未到账部分作废），
      // 且保持原扣款卡不变；收入沿用原「回退→按已到账额入到账账户」口径。
      _apply(raw, -1);
      raw['amount'] = round2(arrived);
      if (arrived > 0) {
        if (!isExpense) {
          raw['accountId'] =
              '${raw['settlementAccountId'] ?? raw['accountId'] ?? ''}';
        }
        _apply(raw, 1);
      }
      raw['pendingSettlement'] = false;
      raw.remove('settlementExpectedAt');
      raw.remove('settlementArrivedAmount');
      raw.remove('settlementAccountId');
      markRecordsChanged();
      return true;
    }
    markRecordsChanged();
    return false;
  }

  // ---------- 撤销到账（点错到账 / 实际没到账时改回未到账） ----------

  /// 撤销已完成到账：改回待到账、回退已入账余额、清到账留痕并删关联账单，
  /// 使其重回待到账列表。用于「点错到账、实际没到账」的更正。
  /// kind：refund / claim / transfer / settlement / rc。
  bool undoArrival(String id, String kind) {
    markRecordsChanged();
    final ok = switch (kind) {
      'refund' => _undoRefundArrival(id),
      'claim' => _undoClaimArrival(id),
      'transfer' => _undoTransferArrival(id),
      'settlement' => _undoSettlementArrival(id),
      'rc' => setRcArrivedPoints(id, 0),
      _ => false,
    };
    // 撤销成功后清掉分批明细：重回待到账后，明细应从头开始记。
    if (ok) {
      markRecordsChanged();
      final rec = index.byId[id];
      if (rec != null) _clearArrivalBatches(rec.raw);
    }
    markRecordsChanged();
    return ok;
  }

  /// 撤销到账后恢复到待到账的预计日期：优先用到账完成日，其次记账日。
  String _undoExpectedDate(Map<String, dynamic> raw) {
    for (final k in [
      'settlementArrivedAt',
      'transferArrivedAt',
      'refundedAt',
      'claimArrivedAt',
      'rcPostedAt'
    ]) {
      final v = '${raw[k] ?? ''}';
      if (v.length >= 10) return v.substring(0, 10);
    }
    final d = '${raw['date'] ?? ''}';
    if (d.length >= 10) return d.substring(0, 10);
    markRecordsChanged();
    return isoNow().substring(0, 10);
  }

  /// 收支延迟到账：撤销到账 → 改回待入账，回退已入账余额。
  bool _undoSettlementArrival(String id) {
    markRecordsChanged();
    final rec = index.byId[id];
    if (rec == null) return false;
    final raw = rec.raw;
    if (raw['pendingSettlement'] == true ||
        '${raw['settlementArrivedAt'] ?? ''}'.isEmpty) {
      markRecordsChanged();
      return false;
    }
    // 到账时登记的优惠 / 手续费已单独计入余额与统计，一并撤销
    final extras = records
        .where((r) => r.companionOf == id && r.raw['arrivalExtra'] == true)
        .map((r) => r.id)
        .toList();
    for (final e in extras) {
      deleteRecord(e);
    }
    // 支出采用「记账即扣原卡」：到账只作确认、未动余额，撤销到账也无需回退。
    // 收入按到账账户入账，撤销时逐批/按末次到账账户回退已入账余额。
    if ('${raw['type']}' != 'expense') {
      final batches = rec.arrivalBatches;
      if (batches.isNotEmpty) {
        for (final b in batches) {
          final amt = num.tryParse('${b['amount'] ?? 0}') ?? 0;
          if (amt <= 0) continue;
          _applySettlementBatch(raw, '${b['accountId'] ?? ''}', amt, -1);
        }
      } else {
        _apply(raw, -1);
      }
    }
    final expected = _undoExpectedDate(raw);
    raw['pendingSettlement'] = true;
    raw['settlementExpectedAt'] = expected;
    raw['settlementArrivedAmount'] = 0;
    raw.remove('settlementArrivedAt');
    raw.remove('autoArrive'); // 撤销后不再被自动入账
    markRecordsChanged();
    return true;
  }

  /// 转账在途：撤销到账 → 改回在途，只回退转入账户余额。
  /// 完成态口径须与「已到账」列表 / 详情页一致（用 transferArrivedAmount != null
  /// || transferExpectedAt），不强求 transferArrivedAt——分批到账、跨境支付通、
  /// 编辑过的转账
  /// 常有到账金额却无到账时间戳，否则按钮能点却撤销失败。
  bool _undoTransferArrival(String id) {
    markRecordsChanged();
    final rec = index.byId[id];
    if (rec == null) return false;
    final raw = rec.raw;
    if (raw['type'] != 'transfer' || raw['pendingTransfer'] == true) {
      markRecordsChanged();
      return false;
    }
    // 与「已到账」判定一致：有到账金额留痕、曾设预计到账日或有到账时间戳
    if (raw['transferArrivedAmount'] == null &&
        '${raw['transferExpectedAt'] ?? ''}'.isEmpty &&
        '${raw['transferArrivedAt'] ?? ''}'.isEmpty) {
      markRecordsChanged();
      return false;
    }
    // 回退到账账户余额：分批到账按已到账额回退；无金额留痕的记录
    // （普通转账 / 编辑后残留预计日）按 toAmount 全额回退，口径与 _apply 一致。
    final arrivedRaw =
        num.tryParse('${raw['transferArrivedAmount'] ?? 0}') ?? 0;
    final arrived =
        arrivedRaw > 0 ? arrivedRaw.toDouble() : _transferCreditTotal(raw);
    final batches = rec.arrivalBatches;
    if (batches.isNotEmpty) {
      // 分批到过不同卡：逐批退回到各自到账账户，避免全部退到末次卡
      for (final b in batches) {
        final amt = num.tryParse('${b['amount'] ?? 0}') ?? 0;
        if (amt <= 0) continue;
        _applyTransferCreditAmount(
          raw,
          amt.toDouble(),
          -1,
          targetAccountId: '${b['accountId'] ?? ''}',
        );
      }
    } else if (arrived > 0) {
      // 老数据无分批明细：按末次到账账户回退（沿用原口径）
      _applyTransferCreditAmount(
        raw,
        arrived,
        -1,
        targetAccountId:
            '${raw['transferArrivedAccountId'] ?? raw['toAccountId'] ?? ''}',
      );
    }
    // 到账时登记的优惠 / 手续费已单独计入余额与统计，一并撤销
    final extras = records
        .where((r) => r.companionOf == id && r.raw['arrivalExtra'] == true)
        .map((r) => r.id)
        .toList();
    for (final e in extras) {
      deleteRecord(e);
    }
    // 仅「完全到账」时才推进过存钱计划，撤销时据此回退，避免误扣
    if ('${raw['transferArrivedAt'] ?? ''}'.isNotEmpty) {
      _applySavingProgress(raw, -1);
    }
    final expected = _undoExpectedDate(raw);
    raw['pendingTransfer'] = true;
    raw['transferArrivedAmount'] = 0;
    raw['transferExpectedAt'] = expected;
    raw.remove('transferArrivedAt');
    raw.remove('autoArrive');
    markRecordsChanged();
    return true;
  }

  /// 退款：撤销到账 → 删除关联退款收入并改回待到账。
  bool _undoRefundArrival(String id) {
    markRecordsChanged();
    final rec = index.byId[id];
    if (rec == null) return false;
    final raw = rec.raw;
    if (raw['refunded'] != true) return false;
    final linked = records
        .where((r) => r.linkId == id && r.catId == 'refund')
        .map((r) => r.id)
        .toList();
    // 随到账登记的手续费 / 优惠从属账单也要一并删除，否则撤销后仍留在
    // 账本与统计里，再次登记到账就会重复叠加。
    final extras = records
        .where((r) => r.companionOf == id && r.raw['arrivalExtra'] == true)
        .map((r) => r.id)
        .toList();
    for (final rid in [...linked, ...extras]) {
      deleteRecord(rid);
    }
    final expected = _undoExpectedDate(raw);
    raw['refunded'] = false;
    raw['refundStatus'] = 'pending';
    raw['refundExpectedAt'] = expected;
    raw['refundArrivedAmount'] = 0;
    raw.remove('refundedAt');
    raw.remove('autoArrive');
    markRecordsChanged();
    return true;
  }

  /// 报销：撤销到账 → 删除关联报销收入并改回待到账。
  bool _undoClaimArrival(String id) {
    markRecordsChanged();
    final rec = index.byId[id];
    if (rec == null) return false;
    final raw = rec.raw;
    if ('${raw['claimStatus']}' != 'done') return false;
    final linked = records
        .where((r) => r.linkId == id && r.catId == 'claim')
        .map((r) => r.id)
        .toList();
    // 同退款撤销：清掉随到账登记的手续费 / 优惠从属账单
    final extras = records
        .where((r) => r.companionOf == id && r.raw['arrivalExtra'] == true)
        .map((r) => r.id)
        .toList();
    for (final rid in [...linked, ...extras]) {
      deleteRecord(rid);
    }
    final expected = _undoExpectedDate(raw);
    raw['claimStatus'] = 'pending';
    raw['claimExpectedAt'] = expected;
    raw['claimArrivedAmount'] = 0;
    raw.remove('claimArrivedAt');
    raw.remove('autoArrive');
    markRecordsChanged();
    return true;
  }

  /// 登记到账时附带登记的优惠 / 手续费：拆成两条独立账单，
  /// 优惠记「收入」、手续费记「支出」，都进账户余额与收支统计；
  /// 用 companionOf 指向主单，删除主单时级联删除。
  /// 返回新增账单条数。
  int addArrivalExtras(
    String mainId, {
    required String accountId,
    num discount = 0,
    num fee = 0,
  }) {
    final list = state.raw['records'] as List? ?? const [];
    Map<String, dynamic>? main;
    for (final r in list) {
      if (r is Map && '${r['id']}' == mainId) {
        main = r.cast<String, dynamic>();
        break;
      }
    }
    if (main == null) return 0;
    // 封账账本禁止再登记到账附加账单
    if (_recClosed(main)) return 0;
    final disc = round2(discount < 0 ? 0 : discount);
    final feeVal = round2(fee < 0 ? 0 : fee);
    if (disc <= 0 && feeVal <= 0) return 0;
    final base = <String, dynamic>{
      'type': 'expense',
      // 附带的优惠 / 手续费记在到账账户上，币种随该账户，避免跨币种子账户记错
      'currency': account(accountId)?.currency ?? main['currency'],
      'catId': 'other',
      'accountId': accountId,
      'date': main['date'],
      'fee': 0.0,
      'discount': 0,
      'tagIds': const <String>[],
      'ledger': main['ledger'],
      'companionOf': mainId,
      // 到账时登记的实收实付，立即计入统计，不随主单的「未到账」状态跳过；
      // 但预算口径跟随主单，勾选「不计预算」后这些附加账单也一并排除。
      'arrivalExtra': true,
      'excludeFromBudget': main['excludeFromBudget'] == true,
    };
    var added = 0;
    if (feeVal > 0) {
      final e = <String, dynamic>{
        ...base,
        'id': _uid(),
        'amount': feeVal,
        'note': '手续费',
      };
      list.insert(0, e);
      _apply(e, 1);
      added++;
    }
    if (disc > 0) {
      final e = <String, dynamic>{
        ...base,
        'type': 'income',
        'catId': 'other_i',
        'id': _uid(),
        'amount': disc,
        'note': '优惠',
        'isDiscount': true,
      };
      list.insert(0, e);
      _apply(e, 1);
      added++;
    }
    markRecordsChanged();
    return added;
  }

  /// 退款：生成一笔关联的退款收入（可只登记部分金额），全部到账后标记已退款
  Record? refundRecord(String id) => settleRefund(id);

  /// 退款到账：可只登记部分金额；[accountId] 可指定本次到账账户，
  /// 一笔退款可能分批退到不同账户。
  Record? settleRefund(String id, {num? amount, String? accountId}) {
    markRecordsChanged();
    for (final r in records) {
      if (r.id != id) continue;
      if (_recClosed(r.raw)) {
        markRecordsChanged();
        return null;
      }
      if (r.type != 'expense' || r.refunded || r.claimStatus == 'done') {
        markRecordsChanged();
        return null;
      }
      final total = round2(r.amount);
      final arrived =
          round2(num.tryParse('${r.raw['refundArrivedAmount'] ?? 0}') ?? 0);
      final remain = round2(total - arrived);
      if (remain <= 0) return null;
      var take = amount == null ? remain : round2(amount);
      if (take <= 0) return null;
      if (take > remain) take = remain;
      final cat = category(r.catId);
      final target = account(accountId ?? '')?.id ?? r.accountId;
      final income = addRecord({
        'type': 'income',
        'amount': take,
        'currency': r.currency,
        'catId': 'refund',
        'accountId': target,
        'note': '退款 · ${r.note.isEmpty ? (cat?.name ?? '') : r.note}',
        'date': r.date,
        'ledger': r.raw['ledger'],
        'excludeFromStats': r.excludeFromStats,
        'excludeFromBudget': r.excludeFromBudget,
        'extra': {'linkId': r.id},
      });
      final next = round2(arrived + take);
      r.raw['refundArrivedAmount'] = next;
      _appendArrivalBatch(r.raw, amount: take, accountId: target);
      if (round2(total - next) <= 0.005) {
        r.raw['refunded'] = true;
        r.raw['refundStatus'] = '';
        r.raw['refundExpectedAt'] = '';
        r.raw['refundTarget'] = '';
      }
      markRecordsChanged();
      return income;
    }
    markRecordsChanged();
    return null;
  }

  bool cancelRefund(String id) {
    markRecordsChanged();
    final owner = records.where((r) => r.id == id).firstOrNull;
    if (owner == null || _recClosed(owner.raw)) return false;
    final targets = records
        .where((r) => r.linkId == id && r.catId == 'refund')
        .map((r) => r.id)
        .toList();
    for (final rid in targets) {
      deleteRecord(rid);
    }
    for (final r in records) {
      if (r.id == id) r.raw['refunded'] = false;
    }
    markRecordsChanged();
    return true;
  }

  /// 应收/应付结算（对齐 Web settleReceivable）：生成一笔账户间转账，不计收入/支出。
  /// 应收：从应收账户转入现金账户；应付：从现金账户转入应付账户。
  /// 返回 null 表示成功，否则返回错误文案。
  String? settleReceivable(String id, num amount, String cashAccountId) {
    markRecordsChanged();
    // 结算会在当前账本新增转账流水，封账后不允许
    if (ledgerIsClosed(state.ledger)) return '当前账本已封账，不能结算';
    final acc = account(id);
    final cash = account(cashAccountId);
    if (acc == null ||
        cash == null ||
        cash.type == 'credit' ||
        cash.type == 'payable' ||
        cash.type == 'receivable' ||
        cash.id == acc.id) {
      markRecordsChanged();
      return '请选择有效的收款/付款账户';
    }
    final n = (amount.toDouble() * 100).round() / 100;
    if (n <= 0) return '请输入有效金额';
    final cur = acc.currency.isEmpty ? baseCurrency() : acc.currency;
    // 必须用「账户币种口径」的余额与输入金额比较：accTotalBase 折成本位币，
    // 与外币账户的原币金额直接比较会导致外币应收无法结清或超额结算。
    final bal = accTotalIn(acc, cur).abs();
    if (n > bal + 0.005) return '金额不能超过待收/待付金额';
    if (acc.type == 'receivable') {
      addRecord({
        'type': 'transfer',
        'amount': n,
        'currency': cur,
        'accountId': acc.id,
        'toAccountId': cash.id,
        'note': '应收结算 · ${acc.name}',
        'ledger': state.ledger,
      });
    } else if (acc.type == 'payable') {
      addRecord({
        'type': 'transfer',
        'amount': n,
        'currency': cur,
        'accountId': cash.id,
        'toAccountId': acc.id,
        'note': '应付结算 · ${acc.name}',
        'ledger': state.ledger,
      });
    } else {
      markRecordsChanged();
      return '该账户不支持结算';
    }
    // 结清后清除到期日提示
    if (accTotalBase(acc).abs() < 0.005) acc.raw['dueDate'] = '';
    markRecordsChanged();
    return null;
  }
}
