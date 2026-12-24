part of 'store.dart';

extension StoreRecords on Store {
  String _uid() {
    final t = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
    final s = (_seq++).toRadixString(36);
    final r = (DateTime.now().microsecond % 46656).toRadixString(36);
    return 'r$t$s$r';
  }

  /// 新增一笔账单：金额取两位、转账默认不计收支、跨币种按汇率换算到账金额
  Record addRecord(Map<String, dynamic> input) {
    final from =
        account(input['accountId'] == null ? null : '${input['accountId']}');
    final toAcc = account(
        input['toAccountId'] == null ? null : '${input['toAccountId']}');
    final type = '${input['type'] ?? 'expense'}';
    final currency = input['currency'] == null || '${input['currency']}'.isEmpty
        ? (from != null ? from.currency : baseCurrency())
        : '${input['currency']}';
    var amount = (num.tryParse('${input['amount'] ?? 0}') ?? 0) < 0
        ? 0.0
        : round2(num.tryParse('${input['amount'] ?? 0}') ?? 0);
    var recFee = round2(num.tryParse('${input['fee'] ?? 0}') ?? 0);
    var recDiscount = round2(num.tryParse('${input['discount'] ?? 0}') ?? 0);
    // AA：入参是「本金 / 手续费 / 优惠」总额，落账时换成人均份额
    Map<String, dynamic>? aaPlan;
    final aaCfg = input['aa'];
    if (type == 'expense' &&
        aaCfg is Map &&
        (num.tryParse('${aaCfg['people'] ?? 0}') ?? 0) >= 2) {
      aaPlan = _aaPlan(amount, recFee, recDiscount, aaCfg);
      amount = aaPlan['myPrincipal'] as double;
      recFee = aaPlan['feePer'] as double;
      recDiscount = aaPlan['discountPer'] as double;
    }

    var tagIds = (input['tagIds'] is List)
        ? [for (final e in input['tagIds'] as List) '$e']
        : <String>[];
    final xborder = type == 'transfer' && isCrossBorderTransfer(from, toAcc);
    if (xborder) {
      final t = ensureTag('跨境支付通');
      if (t != null && !tagIds.contains(t)) tagIds = [...tagIds, t];
    }
    // P2 F3：按备注关键词自动打标签
    final noteText = '${input['note'] ?? ''}';
    final autoTags = matchAutoTags(noteText);
    for (final t in autoTags) {
      if (!tagIds.contains(t)) tagIds = [...tagIds, t];
    }
    final validTags = {for (final t in state.tags) t.id};

    final rec = <String, dynamic>{
      'id': _uid(),
      'type': type,
      'amount': amount,
      'currency': currency,
      'catId': (input['catId'] == null || '${input['catId']}'.isEmpty)
          ? (type == 'income' ? 'salary' : 'other')
          : '${input['catId']}',
      'accountId': '${input['accountId'] ?? ''}',
      'toAccountId':
          input['toAccountId'] == null ? null : '${input['toAccountId']}',
      'note': '${input['note'] ?? ''}'.trim(),
      'date': (input['date'] == null || '${input['date']}'.isEmpty)
          ? isoNow()
          : '${input['date']}',
      'photo': input['photo'],
      'fee': recFee,
      'discount': recDiscount,
      'tagIds': tagIds.where(validTags.contains).toList(),
      'ledger': input['ledger'] == null ? state.ledger : '${input['ledger']}',
      'excludeFromStats': input.containsKey('excludeFromStats')
          ? input['excludeFromStats'] == true
          : type == 'transfer',
      'excludeFromBudget': input.containsKey('excludeFromBudget')
          ? input['excludeFromBudget'] == true
          : type == 'transfer',
    };
    if (xborder) rec['xborder'] = true;
    // 多币种：记录交易时使用的汇率（1 原币 = ? 本位币）与折合本位币金额快照。
    // 只对非本位币的新账单写入；历史原币金额永不因汇率变化而改写。
    final baseCur = baseCurrency();
    if (currency != baseCur) {
      final fx = input['fxRate'] is num && (input['fxRate'] as num) > 0
          ? (input['fxRate'] as num).toDouble()
          : rateOf(currency) / rateOf(baseCur);
      rec['fxRate'] = fx;
      rec['fxBaseCurrency'] = baseCur;
      rec['fxBaseAmount'] = round2(amount * fx);
    }
    if (input['channel'] != null && '${input['channel']}'.isNotEmpty) {
      rec['channel'] = '${input['channel']}';
    }
    if (type == 'transfer' && toAcc != null) {
      // feeSide / discountSide：手续费、优惠分别记在哪张卡。
      // from=转出卡（转出多扣手续费 / 少扣优惠），to=转入卡（到账少收手续费 / 多收优惠）。
      // 老数据没有 discountSide 时跟随 feeSide，保持历史口径不变。
      final feeSide = input['feeSide'] == 'from' ? 'from' : 'to';
      final rawDiscountSide = '${input['discountSide'] ?? ''}';
      final discountSide = rawDiscountSide == 'from' || rawDiscountSide == 'to'
          ? rawDiscountSide
          : feeSide;
      rec['feeSide'] = feeSide;
      rec['discountSide'] = discountSide;
      final fee = rec['fee'] as num;
      final discount = rec['discount'] as num;
      // 到账金额：手续费记转入卡则少收，优惠记转入卡则多收；记转出卡的不影响到账
      final rawNet = amount -
          (feeSide == 'to' ? fee : 0) +
          (discountSide == 'to' ? discount : 0);
      final net = rawNet < 0 ? 0.0 : rawNet;
      final toCur =
          input['toCurrency'] == null || '${input['toCurrency']}'.isEmpty
              ? (toAcc.currency.isEmpty ? currency : toAcc.currency)
              : '${input['toCurrency']}';
      rec['toCurOverride'] = input['toCurrency'] != null;
      rec['toCurrency'] = toCur;
      final manual = input['toAmount'] != null &&
          (num.tryParse('${input['toAmount']}') ?? -1) >= 0;
      rec['toAmount'] = round2(manual
          ? num.tryParse('${input['toAmount']}')!
          : convert(net, currency, toCur));
      rec['toAmountManual'] = manual;
      // 跨境支付通：把银行实际到账金额与当时推算出的汇率一并落账
      if (xborder)
        _writeCrossBorderRate(rec, net: net, fromCur: currency, toCur: toCur);
      // 延迟到账：只扣转出账户，转入账户等到确认到账后再入账
      final expected = '${input['transferExpectedAt'] ?? ''}';
      final recordDay = '${rec['date']}'.length >= 10
          ? '${rec['date']}'.substring(0, 10)
          : '';
      if (input['pendingTransfer'] == true &&
          expected.length >= 10 &&
          (recordDay.isEmpty || expected.compareTo(recordDay) > 0)) {
        rec['pendingTransfer'] = true;
        rec['transferExpectedAt'] = expected;
      }
    }
    // 收支延迟到账：支出记账即扣原卡，收入到账才加；
    // settlementAccountId 为空时回退到记账账户
    if ((type == 'expense' || type == 'income') &&
        input['pendingSettlement'] == true) {
      final expected = '${input['settlementExpectedAt'] ?? ''}';
      final recordDay = '${rec['date']}'.length >= 10
          ? '${rec['date']}'.substring(0, 10)
          : '';
      if (expected.length >= 10 &&
          (recordDay.isEmpty || expected.compareTo(recordDay) > 0)) {
        rec['pendingSettlement'] = true;
        rec['settlementExpectedAt'] = expected;
        rec['settlementAccountId'] =
            '${input['settlementAccountId'] ?? rec['accountId'] ?? ''}';
        rec['settlementCurrency'] =
            '${input['settlementCurrency'] ?? rec['currency'] ?? ''}';
        rec['settlementArrivedAmount'] = 0;
        if (type == 'expense') {
          // 新语义已按全额扣原卡，标 settlementDebited 让一次性迁移跳过
          rec['settlementDebited'] = true;
        }
      }
    }
    if (input['extra'] is Map) {
      (input['extra'] as Map).forEach((k, v) => rec['$k'] = v);
    }
    // P2 F1/F2：按优先级执行启用的自动化规则（改分类 / 加标签 / 排除统计），
    // 并把命中记录写入持久化执行日志。
    applyAutomationRules(rec);
    _applyDebitCashback(rec, from);
    _applyRcPoints(rec, from);
    state.raw['records'] = [
      rec,
      ...(state.raw['records'] as List? ?? const [])
    ];
    _apply(rec, 1);
    // 补录早于已有待到账账单时，后续账单的零头结转会变，统一重算待到账。
    if ('${rec['rcAccountId'] ?? ''}'.isNotEmpty) recomputePendingRcPoints();
    // 优惠 / 手续费拆成独立账单，显示在主账单上方并真正影响余额与统计
    _addFeeDiscountRecords(rec);
    // 跨币种转账换汇损益（noBalance 从属账单，只计统计）
    _addTransferFxRecord(rec);
    if (aaPlan != null) _createAaGroup(rec, aaPlan);
    markRecordsChanged();
    return Record(rec);
  }

  /// 香港储蓄卡消费：按内置银行规则自动算返现，先记为待入账，不动余额。
  /// 只对普通支出生效；转账、手续费/优惠从属账单、分期账单不返现。
  void _applyDebitCashback(Map<String, dynamic> rec, Account? from) {
    rec.remove('cashbackBank');
    rec.remove('cashbackRate');
    rec.remove('cashbackAmount');
    rec.remove('cashbackStatus');
    if ('${rec['type']}' != 'expense') return;
    if (rec['companionOf'] != null || rec['periodicId'] != null) return;
    final rule = hkDebitCashbackRule(from, regionOf(from));
    if (rule == null) return;
    final amount = round2(num.tryParse('${rec['amount'] ?? 0}') ?? 0);
    if (amount <= 0) return;
    final currency = '${rec['currency'] ?? ''}';
    rec['cashbackBank'] = rule.bank;
    rec['cashbackRate'] =
        currency == 'CNY' && rule.rmbRate != null ? rule.rmbRate : rule.rate;
    rec['cashbackAmount'] = rule.compute(amount, currency);
    rec['cashbackStatus'] = 'pending';
  }

  /// 把主账单的优惠、手续费拆成独立账单（支出 / 转账都适用）：
  /// · 优惠：支出侧负数项，统计抵减支出、余额加回；
  /// · 手续费：普通支出，正常扣余额、计入收支预算；
  /// 都带 companionOf 指向主单，删 / 恢复主单时随快照一起处理。
  /// 转账的余额已在转账自身按 feeSide 处理，独立账单只负责统计口径（noBalance）。
  void _addFeeDiscountRecords(Map<String, dynamic> main) {
    final isTransfer = main['type'] == 'transfer';
    final fee = round2(num.tryParse('${main['fee'] ?? 0}') ?? 0);
    final discount = round2(num.tryParse('${main['discount'] ?? 0}') ?? 0);
    if (fee <= 0 && discount <= 0) {
      main.remove('feeIncluded');
      return;
    }
    final list = state.raw['records'] as List? ?? const [];
    final fromAcc = '${main['accountId'] ?? ''}';
    final toAcc = main['toAccountId'] == null ? null : '${main['toAccountId']}';
    final feeSide = '${main['feeSide'] ?? 'to'}';
    final discountSide = '${main['discountSide'] ?? feeSide}';
    // 转账：费用账单挂到各自选择的卡（仅作流水归属，noBalance 不动余额，
    // 余额仍由转账主单按 side 统一处理，避免重复扣减）；支出/消费仍挂付款卡。
    String sideAccount(String side) =>
        isTransfer && side == 'to' && toAcc != null && toAcc.isNotEmpty
            ? toAcc
            : fromAcc;
    // 手续费 / 优惠的币种跟随各自挂靠的卡片：
    // 挂转入卡用转入币种 toCurrency（回落到转入账户主币种），挂转出卡用主单 currency。
    // 不能再统一用 main['currency']，否则跨币种转账时记在转入卡的费用会显示成转出卡币种。
    String sideCurrency(String side) {
      final accId = sideAccount(side);
      if (isTransfer && toAcc != null && accId == toAcc) {
        final tc = '${main['toCurrency'] ?? ''}';
        if (tc.isNotEmpty) return tc;
        final a = account(toAcc);
        return a == null ? '${main['currency']}' : accMain(a);
      }
      return '${main['currency'] ?? account(fromAcc)?.currency ?? 'CNY'}';
    }

    // 金额按输入时的主单币种计，换到费用账单币种时要等额换算，
    // 否则跨币种转账时 10 CNY 记到港币卡会变成 10 HKD（价值缩水）。
    // 保留未取整值，统计折回主币种时正好等于输入金额，不产生舍入差。
    num sideAmount(num v, String side) =>
        convert(v, main['currency'], sideCurrency(side));
    final base = <String, dynamic>{
      'type': 'expense',
      'currency': main['currency'],
      'catId': 'other',
      'accountId': fromAcc,
      'date': main['date'],
      'fee': 0.0,
      'discount': 0,
      'tagIds': const <String>[],
      'ledger': main['ledger'],
      // 转账本身不计收支，但手续费 / 优惠要真实进入收支统计
      'excludeFromStats': isTransfer ? false : main['excludeFromStats'] == true,
      'excludeFromBudget':
          isTransfer ? true : main['excludeFromBudget'] == true,
      'companionOf': main['id'],
      if (isTransfer) 'noBalance': true,
    };
    // 倒序插入：最终列表顺序为「优惠 → 手续费 → 主账单」
    if (fee > 0) {
      final e = <String, dynamic>{
        ...base,
        'accountId': sideAccount(feeSide),
        'currency': sideCurrency(feeSide),
        'id': _uid(),
        'amount': sideAmount(fee, feeSide),
        'note': '手续费',
      };
      list.insert(0, e);
      _apply(e, 1);
    }
    if (discount > 0) {
      final e = <String, dynamic>{
        ...base,
        'accountId': sideAccount(discountSide),
        'currency': sideCurrency(discountSide),
        // 优惠按「收入」入账：账单列表、收支统计都单独体现
        'type': 'income',
        'catId': 'other_i',
        'id': _uid(),
        'amount': sideAmount(discount, discountSide),
        'note': '优惠',
        'isDiscount': true,
      };
      list.insert(0, e);
      _apply(e, 1);
    }
    // 手续费已由独立账单计入统计，转账主单不再重复计算
    if (isTransfer && fee > 0) main['feeIncluded'] = true;
  }

  /// 跨币种转账换汇损益：按本币口径比较「转出本金」与「实际到账本金」。
  /// 生成 noBalance 从属账单：只进收支统计（汇兑损益），不再改动账户余额——
  /// 两个币种账户的余额已由转账主单的转出 / 转入两条腿实际变动，避免重复扣减。
  /// 编辑转账时随手续费从属账单一起删除重建；到账时单独登记的费用不受影响。
  void _addTransferFxRecord(Map<String, dynamic> main) {
    if (main['type'] != 'transfer') return;
    // 分批 / 在途转账的损益在全额到账前可能变化，仍按当前到账额估算；
    // 统计层会跳过未到账主单的从属账单（见 stats_background）。
    final srcCur = '${main['currency'] ?? ''}';
    final destCur = '${main['toCurrency'] ?? ''}';
    if (srcCur.isEmpty || destCur.isEmpty || srcCur == destCur) return;
    final srcAmt = num.tryParse('${main['amount'] ?? 0}') ?? 0;
    if (srcAmt <= 0) return;
    final destAmt = main['toAmount'] != null
        ? (num.tryParse('${main['toAmount']}') ?? 0)
        : convert(srcAmt, srcCur, destCur);
    if (destAmt <= 0) return;
    final base = baseCurrency();
    var diff = convert(destAmt, destCur, base) -
        convert(srcAmt, srcCur, base);
    // 到账侧（feeSide=to）的手续费 / 优惠已经体现在 toAmount 里，并由独立的
    // 手续费 / 优惠从属账单计入收支；这里必须剔除，避免把手续费误算成汇兑损益。
    // 转出侧（from）费用只增加转出扣款、不影响到账金额，不在上述差额中，无需调整。
    final feeSide = '${main['feeSide'] ?? 'to'}';
    final discountSide = '${main['discountSide'] ?? feeSide}';
    final fee = num.tryParse('${main['fee'] ?? 0}') ?? 0;
    final discount = num.tryParse('${main['discount'] ?? 0}') ?? 0;
    if (feeSide == 'to' && fee > 0) {
      diff += convert(fee, srcCur, base);
    }
    if (discountSide == 'to' && discount > 0) {
      diff -= convert(discount, srcCur, base);
    }
    // 含费用明细：把手续费 / 优惠折算到本币，算出真正「含费用净损益」。
    // 这里的 diff 已剔除费用（纯汇率差），损益金额与收支统计口径保持不变，
    // 明细只写入从属账单供详情页展示，避免与独立的手续费 / 优惠账单重复统计。
    final feeBase = fee > 0 ? round2(convert(fee, srcCur, base)) : 0.0;
    final discountBase =
        discount > 0 ? round2(convert(discount, srcCur, base)) : 0.0;
    final netPnl = round2(diff - feeBase + discountBase);
    diff = round2(diff);
    // 金额过小（舍入差 / 仅手续费）不生成汇兑账单
    if (diff.abs() < 0.01) return;
    final gain = diff > 0;
    final list = state.raw['records'] as List? ?? const [];
    final e = <String, dynamic>{
      // 必须有 id：否则详情页 / 索引按 id 查不到，账单点进去显示「账单不存在」。
      'id': _uid(),
      'type': gain ? 'income' : 'expense',
      'amount': diff.abs(),
      'currency': base,
      'catId': gain ? 'other_i' : 'other',
      'accountId': '${main['toAccountId'] ?? main['accountId'] ?? ''}',
      'date': main['date'],
      'note': gain ? '换汇收益' : '换汇损失',
      'tagIds': const <String>[],
      'ledger': main['ledger'],
      'companionOf': main['id'],
      'fxPnl': true,
      // 转账主单不计收支，但换汇损益要进入收支统计
      'excludeFromStats': false,
      'excludeFromBudget': true,
      'noBalance': true,
      'fee': 0.0,
      'discount': 0,
      if (feeBase > 0) 'fxFeeBase': feeBase,
      if (discountBase > 0) 'fxDiscountBase': discountBase,
      if (feeBase > 0 || discountBase > 0) 'fxNetPnl': netPnl,
    };
    // 插到转账主单之后：保证刚保存的主单仍是列表第一条（与手续费单在主单前
    // 的排序不同，换汇损益不参与金额构成，仅作损益留痕）。
    final mainIdx = list.indexWhere((x) =>
        x is Map && '${x['id'] ?? ''}' == '${main['id'] ?? ''}');
    list.insert(mainIdx >= 0 ? mainIdx + 1 : 0, e);
    _apply(e, 1);
  }

  // ---- AA 账单 ----

  /// 余额变动（对齐 _apply）：
  /// 支出/转账从「账单币种对应的那条余额」扣，收入加；转账再给目标账户加一条。
  void _apply(Map<String, dynamic> rec, int dir) {
    // 记录集合/余额联动：会话中任何记录变动都使索引缓存失效（O(1)）。
    markRecordsChanged();
    // 只做展示、不影响真实余额的记录（如股票当日盈亏）
    if (rec['noBalance'] == true) return;
    // 支出延迟到账：记账时即按原卡、原币全额扣余额，后续到账仅作确认留痕、
    // 不重复扣款（到账/回款不一定回到原卡，欠款应先体现）。
    // 收入延迟到账：仍按「已到账金额」、到账账户入账（钱到账才加）。
    final isSettlement =
        rec['pendingSettlement'] == true && rec['type'] == 'income';
    // 分批到账明细：每批可能进入不同账户，必须逐批落到各自账户。
    // 若一律按末次 settlementAccountId / toAccountId 整体加减，编辑、删除、
    // 取消待到账时会把 A 卡的金额从 B 卡扣回，导致余额与流水错乱。
    final batches = <Map>[
      if (rec['arrivalBatches'] is List)
        for (final b in rec['arrivalBatches'] as List)
          if (b is Map) b
    ];
    if (isSettlement && batches.isNotEmpty) {
      for (final b in batches) {
        _applySettlementBatch(
          rec,
          '${b['accountId'] ?? ''}',
          num.tryParse('${b['amount'] ?? 0}') ?? 0,
          dir,
        );
      }
    } else {
      final amt = isSettlement
          ? (num.tryParse('${rec['settlementArrivedAmount'] ?? 0}') ?? 0)
          : (num.tryParse('${rec['amount']}') ?? 0);
      final acc = account(isSettlement
          ? '${rec['settlementAccountId'] ?? rec['accountId'] ?? ''}'
          : '${rec['accountId'] ?? ''}');
      if (acc != null) {
        final subs = accSubs(acc);
        final recCur = '${rec['currency'] ?? acc.currency}';
        final hit =
            subs.firstWhere((x) => x.code == recCur, orElse: () => subs.first);
        var sourceAmt = amt;
        if (rec['type'] == 'transfer') {
          // 手续费记转出卡则多扣、优惠记转出卡则少扣（各自独立）
          final fee = num.tryParse('${rec['fee'] ?? 0}') ?? 0;
          final discount = num.tryParse('${rec['discount'] ?? 0}') ?? 0;
          final feeSide = '${rec['feeSide'] ?? 'to'}';
          final discountSide = '${rec['discountSide'] ?? feeSide}';
          sourceAmt = amt +
              (feeSide == 'from' ? fee : 0) -
              (discountSide == 'from' ? discount : 0);
          if (sourceAmt < 0) sourceAmt = 0;
        }
        final inAcc = hit.code == recCur
            ? sourceAmt.toDouble()
            : accConvert(acc, sourceAmt, recCur, hit.code);
        if (rec['type'] == 'expense' || rec['type'] == 'transfer') {
          // 优惠账单把金额加回账户余额（抵减支出），其余照常扣减
          final discount =
              rec['type'] == 'expense' && rec['isDiscount'] == true;
          hit.balance = round2(
              discount ? hit.balance + inAcc * dir : hit.balance - inAcc * dir);
        } else if (rec['type'] == 'income') {
          hit.balance = round2(hit.balance + inAcc * dir);
        }
        _syncAcc(acc, subs);
      }
    }
    if (rec['type'] == 'transfer') {
      if (batches.isNotEmpty) {
        // 分批到账：逐批进入各自的到账账户
        for (final b in batches) {
          final amt = num.tryParse('${b['amount'] ?? 0}') ?? 0;
          if (amt <= 0) continue;
          _applyTransferCreditAmount(rec, amt.toDouble(), dir,
              targetAccountId: '${b['accountId'] ?? ''}');
        }
      } else {
        // 延迟到账：只把「已到账」的部分计入转入账户
        final total = _transferCreditTotal(rec);
        final pending = rec['pendingTransfer'] == true;
        final arrived = pending
            ? (num.tryParse('${rec['transferArrivedAmount'] ?? 0}') ?? 0)
                .toDouble()
            : (rec['transferArrivedAmount'] == null
                ? total
                : (num.tryParse('${rec['transferArrivedAmount']}') ?? total)
                    .toDouble());
        if (arrived > 0) _applyTransferCreditAmount(rec, arrived, dir);
      }
    }
    // 存钱进度跟随关联转账实时增减（对齐 Web _apply：
    // savingAmount 用计划币种，避免跨币种存入时进度失真）
    if (rec['type'] == 'transfer' && rec['pendingTransfer'] != true) {
      _applySavingProgress(rec, dir);
    }
  }

  /// 转账应到账总额（转入币种）
  double _transferCreditTotal(Map<String, dynamic> rec) {
    final amt = num.tryParse('${rec['amount']}') ?? 0;
    final fee = num.tryParse('${rec['fee'] ?? 0}') ?? 0;
    final discount = num.tryParse('${rec['discount'] ?? 0}') ?? 0;
    final feeSide = '${rec['feeSide'] ?? 'to'}';
    final discountSide = '${rec['discountSide'] ?? feeSide}';
    var net = amt -
        (feeSide == 'to' ? fee : 0) +
        (discountSide == 'to' ? discount : 0);
    if (net < 0) net = 0;
    final to = account('${rec['toAccountId'] ?? ''}');
    final destCur =
        '${rec['toCurrency'] ?? to?.currency ?? rec['currency'] ?? baseCurrency()}';
    final srcCur =
        '${rec['currency'] ?? (account('${rec['accountId'] ?? ''}')?.currency ?? baseCurrency())}';
    return (rec['toAmount'] != null
            ? num.parse('${rec['toAmount']}')
            : convert(net, srcCur, destCur))
        .toDouble();
  }

  /// 转账转入账户的入账 / 回退（可指定部分金额）
  /// [targetAccountId] 指定本次到账账户；为空时沿用转账预设的转入账户。
  void _applyTransferCreditAmount(
      Map<String, dynamic> rec, double credit, int dir,
      {String? targetAccountId}) {
    final to = account(targetAccountId ?? '${rec['toAccountId'] ?? ''}');
    if (to == null) return;
    final destCur = '${rec['toCurrency'] ?? to.currency}';
    final toSubs = accSubs(to);
    final dest =
        toSubs.firstWhere((x) => x.code == destCur, orElse: () => toSubs.first);
    final inDest = dest.code == destCur
        ? credit
        : accConvert(to, credit, destCur, dest.code);
    dest.balance = round2(dest.balance + inDest * dir);
    _syncAcc(to, toSubs);
  }

  /// 存钱计划的已存金额随关联转账增减
  void _applySavingProgress(Map<String, dynamic> rec, int dir) {
    final planId = rec['savingPlanId'];
    if (planId == null) return;
    final amt = num.tryParse('${rec['amount']}') ?? 0;
    final plans = state.raw['savingPlans'] as List? ?? const [];
    for (final p in plans) {
      if (p is! Map || '${p['id']}' != '$planId') continue;
      final delta = rec['savingAmount'] != null
          ? (num.tryParse('${rec['savingAmount']}') ?? 0)
          : convert(amt, '${rec['currency'] ?? baseCurrency()}',
              '${p['currency'] ?? baseCurrency()}');
      p['saved'] =
          round2((num.tryParse('${p['saved'] ?? 0}') ?? 0) + delta * dir);
      break;
    }
  }

  void _syncAcc(Account acc, List<CurrencySub> subs) {
    if (subs.isEmpty) return;
    for (final s in subs) {
      s.balance = round2(s.balance);
    }
    // 常规单币种账户没有 subs 字段，accSubs 返回的是临时包装。
    // 这里必须把变动后的余额写回账户，否则本次加减会被原始 balance 覆盖。
    acc.raw['subs'] = [for (final s in subs) s.toJson()];
    acc.raw['currency'] = subs.first.code;
    acc.raw['balance'] = subs.first.balance;
  }

  bool deleteRecord(String id) {
    final list = state.raw['records'] as List? ?? const [];
    final idx = list.indexWhere((e) => e is Map && '${e['id']}' == id);
    if (idx < 0) return false;
    final map = (list[idx] as Map).cast<String, dynamic>();
    // 封账账本只读：不允许删除其中的账单
    if (ledgerIsClosed(_recordLedger(Record(map)))) return false;
    // 股票当日盈亏是系统按行情自动生成的记录，不允许删除
    if (map['stockPnl'] == true) return false;

    // AA 收款转账：正常删除，并回退对应参与人的已收金额
    if (map['aaPay'] == true) {
      _undoAaPayment(map);
    } else if (_deleteAaGroupIfAny(id, map)) {
      return true;
    }

    // 已入账的 Pulse 积分随账单删除一起扣回；只扣「真正加进余额的已到账部分」，
    // 未到账积分不应影响余额（旧逻辑扣全额会把余额扣穿）。
    final rcPoints = rcPostablePoints(map);
    final rcArrived = num.tryParse('${map['rcArrivedPoints'] ?? 0}') ?? 0;
    final rcBack = '${map['rcStatus'] ?? ''}' == 'posted'
        ? (rcArrived > 0 ? rcArrived : rcPoints)
        : rcArrived;
    if (rcBack > 0) {
      _addRcBalance('${map['rcAccountId'] ?? ''}', -rcBack,
          '${map['rcSubCurrency'] ?? 'HKD'}');
    }

    // 删除分期账单时回退分期进度，避免出现「已还但账单不存在」
    final pid = map['periodicId'];
    if (pid != null) {
      final periodics = state.raw['periodic'] as List? ?? const [];
      for (final p in periodics) {
        if (p is! Map || '${p['id']}' != '$pid') continue;
        final periods = (num.tryParse('${p['periods'] ?? 0}') ?? 0).toInt();
        final insts = p['installments'];
        if (insts is List && insts.isNotEmpty) {
          // 新计划：按期次表回退对应期次的入账 / 还款状态
          final seq = (num.tryParse('${map['periodicSeq'] ?? 0}') ?? 0).toInt();
          for (final inst in insts) {
            if (inst is! Map ||
                (num.tryParse('${inst['seq'] ?? 0}') ?? 0).toInt() != seq) {
              continue;
            }
            if (map['installmentBill'] == true) {
              if ('${inst['billRecordId'] ?? ''}' == id) {
                inst.remove('billRecordId');
              }
              inst.remove('billedAt');
            } else if ('${inst['recordId'] ?? ''}' == id) {
              inst['status'] = inst['skipped'] == true ? 'void' : 'pending';
              inst.remove('recordId');
              inst.remove('paidAt');
              inst.remove('paidAmount');
            }
            break;
          }
          var paid = 0;
          for (final x in insts) {
            if (x is Map && '${x['status']}' == 'paid') paid++;
          }
          p['paid'] = paid;
          if (paid < (num.tryParse('${p['generated'] ?? 0}') ?? 0)) {
            p['generated'] = paid;
          }
        } else if (map['periodicSettle'] == true) {
          final from = map['periodicSettleFrom'] != null
              ? (num.tryParse('${map['periodicSettleFrom']}') ?? 0).toInt()
              : (num.tryParse('${p['paid'] ?? 0}') ?? 0).toInt();
          p['paid'] = from.clamp(0, periods == 0 ? from : periods);
          final gen = map['periodicSettleGenerated'] != null
              ? (num.tryParse('${map['periodicSettleGenerated']}') ?? 0).toInt()
              : (num.tryParse('${p['paid'] ?? 0}') ?? 0).toInt();
          final paid = (num.tryParse('${p['paid'] ?? 0}') ?? 0).toInt();
          p['generated'] =
              paid > gen ? paid : (gen.clamp(0, periods == 0 ? gen : periods));
        } else if (map['periodicSeq'] != null) {
          final seq = (num.tryParse('${map['periodicSeq']}') ?? 0).toInt();
          final gen = (num.tryParse('${p['generated'] ?? 0}') ?? 0).toInt();
          final paid = (num.tryParse('${p['paid'] ?? 0}') ?? 0).toInt();
          if (periods > 0)
            p['generated'] =
                gen > periods ? periods : (paid > gen ? paid : gen);
          if (seq >= (num.tryParse('${p['generated'] ?? 0}') ?? 0)) {
            p['generated'] = seq - 1 < 0 ? 0 : seq - 1;
          }
          final gen2 = (num.tryParse('${p['generated'] ?? 0}') ?? 0).toInt();
          p['paid'] = gen2 < (paid - 1) ? gen2 : paid - 1;
        }
        break;
      }
    }

    // 删除原单时，级联删掉它生成的退款/报销收入、优惠/手续费从属账单与 RC 积分入账账单
    final linked = list
        .where((e) =>
            e is Map &&
            ('${e['linkId'] ?? ''}' == id ||
                '${e['companionOf'] ?? ''}' == id ||
                '${e['rcCreditOf'] ?? ''}' == id))
        .toList();
    final touched = <String>{
      '${map['accountId'] ?? ''}',
      '${map['toAccountId'] ?? ''}',
    };
    for (final r in linked) {
      final rm = r as Map;
      // RC 积分账单是 noBalance 展示记录，删它不触碰账户余额，
      // 也不能把它加入 touched（否则 RC 账户会因「无账单」被误清零）。
      if (rm['rcCreditRecord'] != true) {
        touched.add('${rm['accountId'] ?? ''}');
      }
      _apply(rm.cast<String, dynamic>(), -1);
      list.remove(r);
    }

    _apply(map, -1);
    // 级联删除会改变下标，这里按 id 重新定位主记录
    final mainIdx = list.indexWhere((e) => e is Map && '${e['id']}' == id);
    if (mainIdx >= 0) list.removeAt(mainIdx);

    // 删除的是自动生成的退款/报销收入时，原单退回未退款/未报销状态
    final linkId = map['linkId'];
    if (linkId != null) {
      // 根据「被删除的关联收入」的类型决定回退原单哪个状态（对齐 Web）
      final cat = '${map['catId'] ?? ''}';
      for (final r in list) {
        if (r is! Map || '${r['id']}' != '$linkId') continue;
        final back = num.tryParse('${map['amount'] ?? 0}') ?? 0;
        if (cat == 'refund') {
          r['refunded'] = false;
          final arrived = num.tryParse('${r['refundArrivedAmount'] ?? 0}') ?? 0;
          r['refundArrivedAmount'] =
              round2(arrived - back < 0 ? 0 : arrived - back);
        }
        if (cat == 'claim') {
          r['claimStatus'] = 'pending';
          final arrived = num.tryParse('${r['claimArrivedAmount'] ?? 0}') ?? 0;
          r['claimArrivedAmount'] =
              round2(arrived - back < 0 ? 0 : arrived - back);
        }
        break;
      }
    }

    // 删除的是优惠 / 手续费从属账单：只删它自己，原单保留；
    // 同时清掉原单上对应的金额，避免下次编辑原单时又被重新生成。
    final companionOf = map['companionOf'];
    if (companionOf != null) {
      for (final r in list) {
        if (r is! Map || '${r['id']}' != '$companionOf') continue;
        if (map['isDiscount'] == true) {
          r['discount'] = 0;
        } else if ('${map['note'] ?? ''}' == '手续费') {
          r['fee'] = 0;
        }
        break;
      }
    }

    // 删除存钱存入记录时，移除对应 deposits 条目（saved 已由 _apply 回退）
    if (map['savingPlanId'] != null && map['type'] == 'transfer') {
      final plans = state.raw['savingPlans'] as List? ?? const [];
      for (final p in plans) {
        if (p is! Map || '${p['id']}' != '${map['savingPlanId']}') continue;
        final deposits = p['deposits'] as List?;
        if (deposits != null && map['depositId'] != null) {
          deposits.removeWhere(
              (d) => d is Map && '${d['id']}' == '${map['depositId']}');
        }
        break;
      }
    }
    _zeroBalanceWhenNoRecords(touched);
    // 券包购买账单被手动删除：余额已随 _apply 回退，这里解除券包购买锁定并留痕，
    // 让券包与账单不会静默断链（可编辑成本/付款账户，也可重新登记购买账单）。
    if (map['benefitRole'] == 'purchase') {
      final pkgId = '${map['benefitPkgId'] ?? ''}';
      final benefits = state.raw['benefits'];
      if (pkgId.isNotEmpty && benefits is List) {
        for (final e in benefits) {
          if (e is! Map || '${e['id']}' != pkgId) continue;
          e['purchaseUnlinked'] = true;
          e['purchaseUnlinkedAt'] = '${map['date'] ?? ''}';
        }
      }
    }
    markRecordsChanged();
    return true;
  }

  /// 账户已经没有任何账单（含转入）时，余额归零，
  /// 避免删光记录后还留下历史残值或负数。
  void _zeroBalanceWhenNoRecords(Set<String> accIds) {
    if (accIds.isEmpty) return;
    final all = state.raw['records'] as List? ?? const [];
    for (final id in accIds) {
      if (id.isEmpty) continue;
      final acc = account(id);
      if (acc == null) continue;
      final still = all.any((e) =>
          e is Map &&
          ('${e['accountId'] ?? ''}' == id ||
              '${e['toAccountId'] ?? ''}' == id));
      if (still) continue;
      final subs = accSubs(acc);
      if (subs.isEmpty) continue;
      var changed = false;
      for (final s in subs) {
        if (s.balance == 0) continue;
        s.balance = 0;
        changed = true;
      }
      if (changed) _syncAcc(acc, subs);
    }
  }

  /// 编辑账单（对齐 Web 版 Store.updateRecord）
  /// 先用旧记录回退账户余额，再按新字段重新应用；关联退款/报销收入随原单同步。
  Record? updateRecord(String id, Map<String, dynamic> input) {
    final list = state.raw['records'] as List?;
    if (list == null) return null;
    final idx = list.indexWhere((e) => e is Map && '${e['id']}' == id);
    if (idx < 0) return null;
    final old =
        Map<String, dynamic>.from((list[idx] as Map).cast<String, dynamic>());

    // 封账账本只读：原记录或目标账本任一已封账都不允许修改。
    if (ledgerIsClosed(_recordLedger(Record(old))) ||
        (input['ledger'] != null && ledgerIsClosed('${input['ledger']}'))) {
      return null;
    }

    // AA 主账单在编辑器里保存时整组重建（避免二次分摊），并保持主账单 ID 不变。
    // 详情页的部分字段编辑不带 aaForm，仍走下面的常规路径。
    if (input['aaForm'] == true || input['aa'] is Map) {
      final keepId = id;
      // 编辑器不提交照片，重建时沿用旧值
      if (!input.containsKey('photo') && old['photo'] != null) {
        input['photo'] = old['photo'];
      }
      _purgeRecordGroup(id);
      final created = addRecord(input);
      if (created.id != keepId) {
        final newId = created.id;
        final all = state.raw['records'] as List;
        for (final e in all) {
          if (e is! Map) continue;
          if ('${e['id']}' == newId) {
            e['id'] = keepId;
          } else if ('${e['companionOf'] ?? ''}' == newId) {
            e['companionOf'] = keepId;
          }
        }
        final bill = aaBill(
            created.raw['aaId'] == null ? null : '${created.raw['aaId']}');
        if (bill != null) bill['ownerRecordId'] = keepId;
      }
      markRecordsChanged();
      return created;
    }

    // 回退旧记录对余额/存钱进度的影响
    _apply(old, -1);
    // 优惠/手续费从属账单随主账单一起重建，避免编辑后重复或残留
    final oldExtras = list
        .where((e) => e is Map && '${e['companionOf'] ?? ''}' == id)
        .toList();
    for (final e in oldExtras) {
      // 到账时登记的优惠 / 手续费是独立发生的流水，不随主单的 fee/discount 重建，
      // 否则详情页改「不计预算」这类字段会把它删掉，剩余预算跟着算错。
      if (e['arrivalExtra'] == true) continue;
      _apply((e as Map).cast<String, dynamic>(), -1);
      list.remove(e);
    }

    final acc =
        account(input['accountId'] == null ? null : '${input['accountId']}');
    final to = account(
        input['toAccountId'] == null ? null : '${input['toAccountId']}');
    final type = '${input['type'] ?? old['type'] ?? 'expense'}';
    final currency = input['currency'] == null || '${input['currency']}'.isEmpty
        ? ('${old['currency'] ?? ''}'.isEmpty
            ? (acc?.currency ?? baseCurrency())
            : '${old['currency']}')
        : '${input['currency']}';
    final amount = (num.tryParse('${input['amount'] ?? 0}') ?? 0) < 0
        ? 0.0
        : round2(num.tryParse('${input['amount'] ?? 0}') ?? 0);

    final validTags = state.tags.map((t) => t.id).toSet();
    final next = Map<String, dynamic>.from(old)
      ..['type'] = type
      ..['channel'] =
          input.containsKey('channel') ? input['channel'] : old['channel']
      ..['amount'] = amount
      ..['currency'] = currency
      ..['catId'] = (input['catId'] == null || '${input['catId']}'.isEmpty)
          ? '${old['catId'] ?? ''}'
          : '${input['catId']}'
      ..['accountId'] = '${input['accountId'] ?? old['accountId'] ?? ''}'
      ..['note'] = '${input['note'] ?? ''}'.trim()
      ..['date'] = (input['date'] == null || '${input['date']}'.isEmpty)
          ? '${old['date'] ?? isoNow()}'
          : '${input['date']}'
      ..['photo'] = input.containsKey('photo') ? input['photo'] : old['photo']
      ..['fee'] = round2(num.tryParse('${input['fee'] ?? 0}') ?? 0)
      ..['discount'] = num.tryParse('${input['discount'] ?? 0}') ?? 0
      ..['ledger'] = input['ledger'] ?? old['ledger'] ?? state.ledger
      ..['excludeFromStats'] = input.containsKey('excludeFromStats')
          ? input['excludeFromStats'] == true
          : (old['excludeFromStats'] == true || type == 'transfer')
      ..['excludeFromBudget'] = input.containsKey('excludeFromBudget')
          ? input['excludeFromBudget'] == true
          : (old['excludeFromBudget'] == true || type == 'transfer');
    if (input['toAccountId'] != null) {
      next['toAccountId'] = '${input['toAccountId']}';
    } else {
      next.remove('toAccountId');
    }
    final tagInput = input['tagIds'] is List
        ? [for (final e in (input['tagIds'] as List)) '$e']
            .where(validTags.contains)
            .toList()
        : (old['tagIds'] is List
            ? [for (final e in (old['tagIds'] as List)) '$e']
            : <String>[]);
    next['tagIds'] = tagInput;
    // 有些编辑路径只回写 tagIds（例如批量改标签 / 老详情页），没有显式
    // channel；这里从标签反推一次，保证手动补 Apple Pay 标签也能触发积分重算。
    if (!input.containsKey('channel')) {
      final derived = channelFromTagIds(tagInput);
      if (derived.isNotEmpty) next['channel'] = derived;
    }
    if (input['extra'] is Map) {
      (input['extra'] as Map).forEach((k, v) => next['$k'] = v);
    }
    // 编辑后按新口径重算手续费，不再沿用旧数据的「已含手续费」标记
    next.remove('feeIncluded');

    if (type == 'transfer' && next['toAccountId'] != null) {
      final feeSide = input['feeSide'] == 'from'
          ? 'from'
          : input['feeSide'] == 'to'
              ? 'to'
              : ('${old['feeSide'] ?? 'to'}' == 'from' ? 'from' : 'to');
      // 老数据没有 discountSide 时跟随 feeSide，保持历史口径
      final rawDiscountSide = '${input['discountSide'] ?? ''}';
      final oldDiscountSide =
          '${old['discountSide'] ?? old['feeSide'] ?? 'to'}';
      final discountSide = rawDiscountSide == 'from' || rawDiscountSide == 'to'
          ? rawDiscountSide
          : (oldDiscountSide == 'from' ? 'from' : 'to');
      next['feeSide'] = feeSide;
      next['discountSide'] = discountSide;
      final fee = next['fee'] as num;
      final discount = next['discount'] as num;
      final rawNet = amount -
          (feeSide == 'to' ? fee : 0) +
          (discountSide == 'to' ? discount : 0);
      final net = rawNet < 0 ? 0.0 : rawNet;
      final toCur =
          input['toCurrency'] == null || '${input['toCurrency']}'.isEmpty
              ? (to?.currency ?? currency)
              : '${input['toCurrency']}';
      final manual = input['toAmount'] != null &&
          (num.tryParse('${input['toAmount']}') ?? -1) >= 0;
      next['toCurrency'] = toCur;
      next['toAmount'] = round2(manual
          ? num.tryParse('${input['toAmount']}')!
          : convert(net, currency, toCur));
      // 详情页可单独改到账金额，用 extra 显式标记「银行实际金额」
      final manualFlag = input['extra'] is Map &&
          (input['extra'] as Map)['toAmountManual'] == true;
      next['toAmountManual'] = manual || manualFlag;
      // 跨境支付通：账户组合变化后重算汇率；非跨境则清掉旧标记
      final xborder = isCrossBorderTransfer(acc, to);
      if (xborder) {
        next['xborder'] = true;
        final t = ensureTag('跨境支付通');
        if (t != null && !tagInput.contains(t)) {
          tagInput.add(t);
          next['tagIds'] = tagInput;
        }
        _writeCrossBorderRate(next, net: net, fromCur: currency, toCur: toCur);
      } else {
        next.remove('xborder');
        next.remove('xborderRate');
        next.remove('xborderRefRate');
      }
      // 延迟到账标记：只有显式传入时才改变，避免改备注等字段意外触发入账
      if (input.containsKey('pendingTransfer')) {
        final expected = '${input['transferExpectedAt'] ?? ''}';
        final recordDay = '${next['date']}'.length >= 10
            ? '${next['date']}'.substring(0, 10)
            : '';
        final delayed = input['pendingTransfer'] == true &&
            expected.length >= 10 &&
            (recordDay.isEmpty || expected.compareTo(recordDay) > 0);
        if (delayed) {
          next['pendingTransfer'] = true;
          next['transferExpectedAt'] = expected;
          next.remove('transferArrivedAt');
        } else {
          next.remove('pendingTransfer');
          next.remove('transferExpectedAt');
        }
      } else if (old['pendingTransfer'] == true) {
        next['pendingTransfer'] = true;
        if ('${old['transferExpectedAt'] ?? ''}'.isNotEmpty) {
          next['transferExpectedAt'] = '${old['transferExpectedAt']}';
        }
      } else {
        next.remove('pendingTransfer');
        next.remove('transferExpectedAt');
      }
    } else {
      next.remove('toAmount');
      next.remove('toCurrency');
      next.remove('feeSide');
      next.remove('discountSide');
      next.remove('pendingTransfer');
      next.remove('transferExpectedAt');
    }

    // 收支延迟到账：仅收支类型可保留；显式传入时按新值设置，否则沿用旧值
    if ((type == 'expense' || type == 'income') &&
        input.containsKey('pendingSettlement')) {
      final expected = '${input['settlementExpectedAt'] ?? ''}';
      final recordDay = '${next['date']}'.length >= 10
          ? '${next['date']}'.substring(0, 10)
          : '';
      final delayed = input['pendingSettlement'] == true &&
          expected.length >= 10 &&
          (recordDay.isEmpty || expected.compareTo(recordDay) > 0);
      if (delayed) {
        next['pendingSettlement'] = true;
        next['settlementExpectedAt'] = expected;
        next['settlementAccountId'] =
            '${input['settlementAccountId'] ?? next['accountId'] ?? ''}';
        next['settlementCurrency'] =
            '${input['settlementCurrency'] ?? next['currency'] ?? ''}';
        next.putIfAbsent('settlementArrivedAmount', () => 0);
        next.remove('settlementArrivedAt');
        if (type == 'expense') {
          next['settlementDebited'] = true;
        }
      } else {
        // 取消延迟到账：支出已在记账时按全额扣原卡，保持金额与扣款卡不变，
        // 仅清待到账标记；收入仍把已到账部分固化为金额并同步到账账户。
        final arrived =
            num.tryParse('${next['settlementArrivedAmount'] ?? 0}') ?? 0;
        if (arrived > 0 && type != 'expense') {
          next['amount'] = round2(arrived);
          next['accountId'] =
              '${next['settlementAccountId'] ?? next['accountId'] ?? ''}';
        }
        next.remove('pendingSettlement');
        next.remove('settlementExpectedAt');
        next.remove('settlementArrivedAmount');
        next.remove('settlementAccountId');
        next.remove('settlementCurrency');
        next.remove('settlementArrivedAt');
      }
    } else if ((type != 'expense' && type != 'income') ||
        old['pendingSettlement'] != true) {
      next.remove('pendingSettlement');
      next.remove('settlementExpectedAt');
      next.remove('settlementArrivedAmount');
      next.remove('settlementAccountId');
      next.remove('settlementCurrency');
      next.remove('settlementArrivedAt');
    }

    // 存钱计划：金额变了同步计划口径；改成非转账则解除关联，避免计划金额悬空（对齐 Web）
    if (next['savingPlanId'] != null && type == 'transfer') {
      final planId = '${next['savingPlanId']}';
      Map<String, dynamic>? plan;
      final plans = state.raw['savingPlans'] as List? ?? const [];
      for (final p in plans) {
        if (p is Map && '${p['id']}' == planId) {
          plan = p.cast<String, dynamic>();
          break;
        }
      }
      if (plan != null) {
        next['savingAmount'] = round2(
            convert(amount, currency, '${plan['currency'] ?? baseCurrency()}'));
        // deposits 明细金额同步跟随
        final deposits = plan['deposits'];
        if (deposits is List) {
          for (final d in deposits) {
            if (d is Map && '${d['id']}' == '${next['depositId'] ?? ''}') {
              d['amount'] = next['savingAmount'];
              break;
            }
          }
        }
      } else {
        next.remove('savingPlanId');
        next.remove('depositId');
        next.remove('savingAmount');
      }
    } else if (old['savingPlanId'] != null && type != 'transfer') {
      final planId = '${old['savingPlanId']}';
      final plans = state.raw['savingPlans'] as List? ?? const [];
      for (final p in plans) {
        if (p is! Map || '${p['id']}' != planId) continue;
        final deposits = p['deposits'];
        if (deposits is List) {
          deposits.removeWhere(
              (d) => d is Map && '${d['id']}' == '${old['depositId'] ?? ''}');
        }
        break;
      }
      next.remove('savingPlanId');
      next.remove('depositId');
      next.remove('savingAmount');
    }

    // 账户或金额变化后重新计算储蓄卡返现 / Pulse 积分
    _applyDebitCashback(next, account('${next['accountId'] ?? ''}'));
    _updateRcPoints(next, old);

    // 关联的退款/报销收入必须随原单同步，否则改金额/账户后净额对不上；
    // 已经部分到账的保持已收金额不变，避免把用户已收到的钱改掉。
    final linked =
        list.where((e) => e is Map && '${e['linkId'] ?? ''}' == id).toList();
    final oldTotal = num.tryParse('${old['amount'] ?? 0}') ?? 0;
    // 已全额到账（可能由多笔退款/报销累计而成）时，关联收入要按新金额重算；
    // 只判断「单笔已收 < 总额」会把「两笔各 50、合计 100」误判为部分到账，
    // 旧逻辑随后把每一条关联收入都写成全额，导致凭空多入账。
    final linkedSum = linked.fold<double>(
        0, (a, r) => a + (num.tryParse('${(r as Map)['amount'] ?? 0}') ?? 0));
    final fully = linked.isNotEmpty && linkedSum >= oldTotal - 0.005;
    if (type == 'expense') {
      var allocated = 0.0;
      for (var i = 0; i < linked.length; i++) {
        final li = (linked[i] as Map).cast<String, dynamic>();
        final liCat = '${li['catId'] ?? ''}';
        // 部分到账：已收的钱不能因为改原单而变动（金额与账户都保持）
        if (!fully && (liCat == 'claim' || liCat == 'refund')) continue;
        _apply(li, -1);
        final oldAmt = num.tryParse('${li['amount'] ?? 0}') ?? 0;
        if (fully) {
          // 多条分摊时按原比例缩放到新金额，末条吸收分币误差
          final share = i == linked.length - 1
              ? round2(amount - allocated)
              : (linkedSum.abs() < 0.005
                  ? 0.0
                  : round2(amount * oldAmt / linkedSum));
          li['amount'] = share;
          allocated = round2(allocated + share);
        }
        li['currency'] = currency;
        li['accountId'] = next['accountId'];
        li['excludeFromStats'] = next['excludeFromStats'];
        if (liCat == 'refund') li['date'] = next['date'];
        _apply(li, 1);
      }
      if (fully) {
        if (linked.any((r) => '${(r as Map)['catId']}' == 'claim'))
          next['claimArrivedAmount'] = amount;
        if (linked.any((r) => '${(r as Map)['catId']}' == 'refund'))
          next['refundArrivedAmount'] = amount;
      } else if (linked.isNotEmpty) {
        // 部分到账：已收金额不得超过新的原单金额
        final cp = num.tryParse('${next['claimArrivedAmount'] ?? 0}') ?? 0;
        final rp = num.tryParse('${next['refundArrivedAmount'] ?? 0}') ?? 0;
        if (cp > amount) next['claimArrivedAmount'] = round2(amount);
        if (rp > amount) next['refundArrivedAmount'] = round2(amount);
      }
    } else {
      for (final r in linked) {
        final li = (r as Map).cast<String, dynamic>();
        _apply(li, -1);
        list.remove(r);
      }
      // 类型不再是支出：清空退款/报销状态与到账批次，避免残留导致再次登记失败
      next['refunded'] = false;
      next['claimStatus'] = '';
      next['refundArrivedAmount'] = 0;
      next['claimArrivedAmount'] = 0;
      next.remove('arrivalBatches');
    }

    // 编辑分期生成的账单时同步期次数据，避免计划与账单金额/状态不一致
    final editPeriodicId = next['periodicId'];
    if (editPeriodicId != null && next['periodicSeq'] != null) {
      final periodsList = state.raw['periodic'] as List? ?? const [];
      for (final p in periodsList) {
        if (p is! Map || '${p['id']}' != '$editPeriodicId') continue;
        final insts = p['installments'];
        if (insts is List) {
          final seq = (num.tryParse('${next['periodicSeq']}') ?? 0).toInt();
          for (final inst in insts) {
            if (inst is! Map ||
                (num.tryParse('${inst['seq'] ?? 0}') ?? 0).toInt() != seq) {
              continue;
            }
            if ('${inst['billRecordId'] ?? ''}' == id) {
              inst['amount'] = amount;
            } else if ('${inst['recordId'] ?? ''}' == id) {
              inst['paidAmount'] = amount;
            }
            break;
          }
        }
        break;
      }
    }

    // 级联删关联收入会改变下标，写回前按 id 重新定位（对齐 Web idxNow 重查）
    final idxNow = list.indexWhere((e) => e is Map && '${e['id']}' == id);
    if (idxNow < 0) {
      markRecordsChanged();
      return null;
    }
    list[idxNow] = next;
    markRecordsChanged();
    _apply(next, 1);
    // 改渠道 / 标签 / 分类 / 金额后，本笔及后续待到账账单都要按新零头重算
    if ('${next['rcAccountId'] ?? ''}'.isNotEmpty) recomputePendingRcPoints();
    // 到账时登记的优惠 / 手续费不会重建，切换「不计预算」时同步跟随主单
    for (final e in list) {
      if (e is! Map) continue;
      if ('${e['companionOf'] ?? ''}' != id) continue;
      if (e['arrivalExtra'] == true)
        e['excludeFromBudget'] = next['excludeFromBudget'] == true;
    }
    // 按编辑后的优惠 / 手续费重建从属账单
    _addFeeDiscountRecords(next);
    // 按新金额 / 汇率重建换汇损益从属账单（旧 fxPnl 账单已在上方统一清理）
    _addTransferFxRecord(next);
    // AA 主账单改了账户 / 日期 / 账本时，让代付转账跟随
    if (old['aaId'] != null) _syncAaTransfer(next);
    // 改到别的账户后，旧账户可能已经没有账单了，余额同步归零
    _zeroBalanceWhenNoRecords({
      '${old['accountId'] ?? ''}',
      '${old['toAccountId'] ?? ''}',
      '${next['accountId'] ?? ''}',
      '${next['toAccountId'] ?? ''}',
    });
    markRecordsChanged();
    return Record(next);
  }

  /// 账户被引用情况：用于删除前的拦截
  ({int records, int templates, int plans}) accountUsage(String id) {
    final recs =
        records.where((r) => r.accountId == id || r.toAccountId == id).length;
    final tpls = state.templates.where((t) => '${t['accountId']}' == id).length;
    final plans =
        state.savingPlans.where((p) => '${p['accountId']}' == id).length;
    return (records: recs, templates: tpls, plans: plans);
  }

  /// 近 N 个完整月的收入 / 支出均值
  ({double income, double expense, int months}) monthTotalsAvg(int months,
      [DateTime? now]) {
    final base = now ?? DateTime.now();
    var inc = 0.0, exp = 0.0, n = 0;
    for (var i = 1; i <= months; i++) {
      final d = DateTime(base.year, base.month - i, 1);
      final key = '${d.year}-${d.month.toString().padLeft(2, '0')}';
      final recs =
          currentLedgerRecords().where((r) => r.monthKey == key).toList();
      if (recs.isEmpty) continue;
      // 与账单页 / 预算页同一口径（summaryOf = statRecords + summary）：
      // 部分退款按净额、全额退款整笔抵消、未到账不计、优惠算收入、
      // 转账只计手续费。原先自己拼过滤条件，导致已退款支出与退款收入
      // 双计、未到账提前计入，健康分与实际汇总对不上。
      final s = summaryOf(recs);
      inc += s.income;
      exp += s.expense;
      n += 1;
    }
    return (
      income: n > 0 ? inc / n : 0.0,
      expense: n > 0 ? exp / n : 0.0,
      months: n
    );
  }

  /// 撤销删除：把被删除的账单原样放回，并恢复其余额/统计影响。
  ///
  /// 仅用于「刚删除」的即时撤销（raw 来自删除前的快照），不做去重之外的校验；
  /// 若同 id 记录已存在（例如同步刚拉回来）则跳过，避免重复入账。
  bool restoreDeletedRecord(Map<String, dynamic> raw) {
    final list = state.raw['records'];
    if (list is! List) return false;
    final id = '${raw['id'] ?? ''}';
    if (id.isEmpty) return false;
    for (final e in list) {
      if (e is Map && '${e['id'] ?? ''}' == id) return false;
    }
    final rec = Map<String, dynamic>.from(raw);
    list.add(rec);
    // 重新应用余额影响（删除时已用 dir=-1 回退过）
    _apply(rec, 1);
    markRecordsChanged();
    return true;
  }
}
