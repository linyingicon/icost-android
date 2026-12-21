part of 'store.dart';

/// 到期提醒提前天数：到期日前 N 天（含已过期）提醒。
const int kBenefitExpiryWarnDays = 7;

/// 代充阶段：deposit(预存) → refund(部分退款/充电自付) → collect(对方收款)。
const List<String> kBenefitSaleStages = ['deposit', 'refund', 'collect'];

/// 权益（券包）业务域：券包 CRUD、自用核销、分阶段代充、回本计算与到期提醒。
///
/// 设计要点：
/// - 券包存于 state.raw['benefits']，每条流水是一次转卖 / 自用 / 购买生成的普通 Record，
///   通过 extra.benefitPkgId / extra.benefitRole 关联回券包，因此天然混进账单页。
/// - 买券：购买账单（expense，计入收支，扣付款账户余额，不重复登记）。
/// - 自用：只记一笔真实支出的自用消费（原价 − 抵扣），计入收支并扣实际付款账户；
///   买券成本不重复记，自用抵扣节省仅用于回本分析，不计收支。
/// - 代充：一张代充单分预存 / 部分退款 / 对方收款三阶段确认：
///   押金充值（expense，周转，不动收支）+ 充电自付（charge，仅统计，noBalance）
///   + 押金退回（income，周转）+ 卖券收款（income）。押金进出只是周转，
///   真正成本是充电自付（预存与退款的差额），真正收入是卖券收款。
/// - 回本口径：累计回报 = 卖券收款 − 充电自付 + 自用节省；押金进出不计收支也不影响回本。
extension StoreBenefits on Store {
  List<BenefitPkg> get benefitPackages => state.benefits;

  /// 未归档的券包（主列表展示用）；归档券包只在「已归档券包」入口出现。
  List<BenefitPkg> get activeBenefitPackages =>
      benefitPackages.where((p) => !p.archived).toList();

  List<BenefitPkg> get archivedBenefitPackages =>
      benefitPackages.where((p) => p.archived).toList();

  /// 归档 / 恢复券包：只改标记，账单、余额与回本数据一律保留。
  /// [auto] 标记是否由「券用完」自动归档，撤销用券时可据此自动恢复；
  /// 手动恢复后不会再被自动归档。
  void setBenefitArchived(String id, bool archived, {bool auto = false}) {
    final p = benefit(id);
    if (p == null) return;
    if (archived) {
      p.raw['archived'] = true;
      p.raw['autoArchived'] = auto;
      p.raw['archivedAt'] = DateTime.now().toIso8601String();
    } else {
      p.raw.remove('archived');
      p.raw.remove('autoArchived');
      p.raw.remove('archivedAt');
    }
  }

  /// 券全部用完后自动归档；返回本次是否新归档（供 UI 提示用）。
  /// 只对普通券包生效；多选权益包与未用完的券包不归档。
  bool autoArchiveIfExhausted(String pkgId) {
    final p = benefit(pkgId);
    if (p == null || p.archived || isChoiceBenefit(p)) return false;
    if (p.total <= 0 || benefitUsedCount(pkgId) < p.total) return false;
    setBenefitArchived(pkgId, true, auto: true);
    return true;
  }

  /// 撤销用券后，若因自动归档而隐藏、现在又有剩余券，则自动恢复显示。
  bool autoUnarchiveIfRevived(String pkgId) {
    final p = benefit(pkgId);
    if (p == null || !p.archived || p.raw['autoArchived'] != true) return false;
    if (benefitUsedCount(pkgId) >= p.total) return false;
    setBenefitArchived(pkgId, false);
    return true;
  }

  BenefitPkg? benefit(String? id) {
    if (id == null || id.isEmpty) return null;
    return state.benefitById[id];
  }

  BenefitPkg addBenefit(Map<String, dynamic> input) {
    final raw = <String, dynamic>{
      'id': input['id'] ?? 'b${_uid()}',
      'name': '${input['name'] ?? '权益券'}',
      'source': '${input['source'] ?? ''}',
      'icon': '${input['icon'] ?? 'lbadge:⚡:#F0DBFA'}',
      'purpose': '${input['purpose'] ?? 'charge'}',
      'cardId': input['cardId'],
      if (input['ownerAccountId'] != null)
        'ownerAccountId': input['ownerAccountId'],
      'cost': num.tryParse('${input['cost'] ?? 0}') ?? 0,
      'total': num.tryParse('${input['total'] ?? 0}') ?? 0,
      'charge': num.tryParse('${input['charge'] ?? 0}') ?? 0,
      'cut': num.tryParse('${input['cut'] ?? 0}') ?? 0,
      'perMonth': num.tryParse('${input['perMonth'] ?? 1}') ?? 1,
      if (input['sold'] != null) 'sold': num.tryParse('${input['sold']}') ?? 0,
      if (input['choiceLimit'] != null) 'choiceLimit': input['choiceLimit'],
      if (input['choiceOptions'] != null)
        'choiceOptions': input['choiceOptions'],
      if (input['firstIssueOn'] != null) 'firstIssueOn': input['firstIssueOn'],
      if (input['expiresOn'] != null) 'expiresOn': input['expiresOn'],
    };
    final list = (state.raw['benefits'] as List?) ?? <dynamic>[];
    final next = List<dynamic>.from(list)..add(raw);
    state.raw['benefits'] = next;
    return BenefitPkg(raw);
  }

  /// 多选权益包（6选N 等）：不走普通券包的自用 / 充电转卖。
  bool isChoiceBenefit(BenefitPkg p) {
    final opts = p.raw['choiceOptions'];
    return opts is List && opts.isNotEmpty;
  }

  /// 为新券包登记一次实际购买，不对历史券包自动补账。
  Record recordBenefitPurchase(
      {required String packageId,
      required String accountId,
      required String date}) {
    final matches = benefitPackages.where((p) => p.id == packageId).toList();
    if (matches.length != 1) throw StateError('券包不存在或编号重复，无法安全登记');
    final p = matches.single;
    final a = account(accountId);
    if (a == null || a.type == 'benefit') throw StateError('请选择有效付款账户');
    // 买券成本允许为 0（免费领取的权益包），只拒绝负数 / 非有限数。
    if (!p.cost.isFinite || p.cost < 0) throw StateError('购买金额不能为负数');
    if (benefitFlows(packageId).any((r) => r.benefitRole == 'purchase')) {
      throw StateError('该券包已登记购买流水');
    }
    final rec = addRecord({
      'type': 'expense', 'amount': p.cost, 'accountId': accountId,
      'date': date, 'ledger': state.ledger, 'note': '购买券包 · ${p.name}',
      // 计入日常收支，但不默认改变预算占用；预算口径如需纳入可单独开启。
      'excludeFromStats': false, 'excludeFromBudget': true,
      'extra': {
        'benefitPkgId': packageId,
        'benefitRole': 'purchase',
        'benefitLabel': '购买券包'
      },
    });
    // 重新登记成功后清除「购买账单已删除」标记。
    p.raw.remove('purchaseUnlinked');
    p.raw.remove('purchaseUnlinkedAt');
    return rec;
  }

  void updateBenefit(String id, Map<String, dynamic> input) {
    final p = benefit(id);
    if (p == null) return;
    // 购买账单已登记时，买券成本和付款账户必须与账单一致，否则账面会与余额不符。
    if (hasBenefitPurchase(id)) {
      if (input.containsKey('cost') &&
          (num.tryParse('${input['cost']}') ?? 0) != p.cost) {
        throw StateError('购买账单已登记，买券成本不能修改；如需重买请新增券包');
      }
      if (input.containsKey('cardId') &&
          '${input['cardId'] ?? ''}' != (p.cardId ?? '')) {
        throw StateError('购买账单已登记，付款账户不能修改；如需换卡请新增券包');
      }
    }
    final raw = p.raw;
    for (final k in const [
      'name',
      'source',
      'icon',
      'purpose',
      'cardId',
      'ownerAccountId',
      'cost',
      'total',
      'charge',
      'cut',
      'perMonth',
      'sold',
      'choiceLimit',
      'choiceOptions',
      'firstIssueOn',
      'expiresOn',
    ]) {
      if (!input.containsKey(k)) continue;
      // 编辑时关掉「可选权益」、清空归属账户或日期时，需要清掉历史值。
      if ((k == 'choiceLimit' ||
              k == 'choiceOptions' ||
              k == 'ownerAccountId' ||
              k == 'firstIssueOn' ||
              k == 'expiresOn') &&
          (input[k] == null || '${input[k]}'.trim().isEmpty)) {
        raw.remove(k);
      } else {
        raw[k] = input[k];
      }
    }
  }

  /// 删除券包：只允许删除没有任何关联账单、没有进行中代充单的券包。
  int deleteBenefit(String id) {
    final matches = benefitPackages.where((p) => p.id == id).toList();
    if (matches.length != 1) {
      throw StateError('券包不存在或编号重复，无法安全删除');
    }
    if (benefitFlows(id).isNotEmpty) {
      throw StateError('该券包有关联账单，请先保留券包，等待安全处理功能完成');
    }
    if (openBenefitSaleOrders(id).isNotEmpty) {
      throw StateError('该券包还有未完成的代充单，请先完成或撤销整单');
    }
    _dropBenefitSaleOrdersOfPackage(id);
    final list = (state.raw['benefits'] as List?) ?? <dynamic>[];
    state.raw['benefits'] =
        list.where((e) => e is! Map || '${e['id']}' != id).toList();
    return 0;
  }

  /// 仅移除券包管理记录，所有历史账单及账户余额原样保留。
  void removeBenefitKeepRecords(String id) {
    final matches = benefitPackages.where((p) => p.id == id).toList();
    if (matches.length != 1) throw StateError('券包不存在或编号重复，无法安全移除');
    if (openBenefitSaleOrders(id).isNotEmpty) {
      throw StateError('该券包还有未完成的代充单，请先完成或撤销整单');
    }
    _dropBenefitSaleOrdersOfPackage(id);
    final list = (state.raw['benefits'] as List?) ?? <dynamic>[];
    state.raw['benefits'] =
        list.where((e) => e is! Map || '${e['id']}' != id).toList();
  }

  /// 该券包生成的全部流水（按顶层 benefitPkgId 过滤）
  List<Record> benefitFlows(String pkgId) =>
      records.where((r) => r.benefitPkgId == pkgId).toList();

  /// 是否已登记购买账单；用于表单显示和防止重复记账。
  bool hasBenefitPurchase(String pkgId) =>
      benefitFlows(pkgId).any((r) => r.benefitRole == 'purchase');

  /// 已用张数：普通包按代充充电消费 + 自用消费各占一张券；
  /// 多选权益包不走流水，按账户详情里手动标记兑换的选项数计。
  int benefitUsedCount(String pkgId) {
    final p = benefit(pkgId);
    if (p != null && isChoiceBenefit(p)) {
      final opts = (p.raw['choiceOptions'] as List?) ?? const [];
      return opts.where((o) => o is Map && o['selected'] == true).length;
    }
    return benefitFlows(pkgId)
        .where((r) => r.benefitRole == 'charge' || r.benefitRole == 'self_use')
        .length;
  }

  /// 剩余成本折算的分母：普通包按券总数，多选包按「可选次数」。
  num benefitCostCapacity(BenefitPkg p) => isChoiceBenefit(p)
      ? (num.tryParse('${p.raw['choiceLimit'] ?? 1}') ?? 1)
      : p.total;

  /// 券包剩余成本 = 买券成本 × 剩余未用份数 ÷ 总份数。
  /// 普通包已用按代充 + 自水流计；多选包已用按手动标记的选项数计（均随撤销回升）。
  /// 归档券包不算「当前拥有」，成本按 0 计，与列表页/到期提醒口径一致。
  num benefitRemainingCost(BenefitPkg p) {
    if (p.archived) return 0;
    final capacity = benefitCostCapacity(p);
    if (capacity <= 0) return 0;
    final used = benefitUsedCount(p.id).clamp(0, capacity);
    return round2(p.cost * (capacity - used) / capacity);
  }

  /// 一组券包的剩余成本合计（资产页权益账户行/分组显示用）。
  num benefitRemainingCostOf(Iterable<BenefitPkg> packages) =>
      round2(packages.fold<num>(0, (s, p) => s + benefitRemainingCost(p)));

  /// 计入净资产的剩余权益成本：只算当前账本可见权益账户所挂的未归档券包。
  /// 买券成本从付款账户扣，权益账户余额常为 0，若不在此计入会让净资产漏掉券包价值。
  num benefitRemainingCostInTotals({String? ledger}) {
    final benefitIds = state.accounts
        .where(
            (a) => a.type == 'benefit' && !a.hidden && a.includeInNet != false)
        .where((a) => ledger == null || accountInLedger(a, ledger))
        .map((a) => a.id)
        .toSet();
    if (benefitIds.isEmpty) return 0;
    final active = activeBenefitPackages;
    final anyLinked = active.any((p) =>
        p.linkedAccountId != null && benefitIds.contains(p.linkedAccountId));
    final chosen = active.where((p) {
      if (p.linkedAccountId == null) return !anyLinked; // 旧数据完全无关联时兜底计入
      return benefitIds.contains(p.linkedAccountId);
    });
    return benefitRemainingCostOf(chosen);
  }

  /// 累计卖券收款
  num benefitSoldSum(String pkgId) => benefitFlows(pkgId)
      .where((r) => r.benefitRole == 'sale')
      .fold<num>(0, (s, r) => s + r.amount);

  /// 累计充电自付（代充真实成本，仅统计代充 charge 流水）
  num benefitSelfPaySum(String pkgId) => benefitFlows(pkgId)
      .where((r) => r.benefitRole == 'charge')
      .fold<num>(0, (s, r) => s + r.amount);

  /// 累计自用节省（券抵扣金额，仅用于回本分析，不计收支）
  num benefitSelfSavingSum(String pkgId) =>
      benefitFlows(pkgId).where((r) => r.benefitRole == 'self_use').fold<num>(0,
          (s, r) => s + (num.tryParse('${r.raw['benefitSaving'] ?? 0}') ?? 0));

  /// 累计净赚（回本口径）= 卖券收款 − 充电自付 + 自用节省
  num benefitNet(String pkgId) =>
      benefitSoldSum(pkgId) -
      benefitSelfPaySum(pkgId) +
      benefitSelfSavingSum(pkgId);

  /// 实际单张卖券均价（按代充张数平均；没有代充时回落到预估 sold）
  num benefitUnitSold(BenefitPkg p) {
    final n = benefitFlows(p.id).where((r) => r.benefitRole == 'charge').length;
    if (n == 0) return p.sold;
    return round2(benefitSoldSum(p.id) / n);
  }

  /// 单张净回报：有流水按实际累计回报 / 已用张数；无流水按预测。
  /// - 有实际流水：用累计净赚 / 已用张数（口径 = 卖券收款 − 充电自付 + 自用节省）。
  /// - 无流水且有预估卖价（代充转卖）：用 卖价 − 自付。
  /// - 无流水且无卖价（自用）：用券抵扣额。自付是消费时的真实支出、已单独记账，
  ///   券本身的价值就是抵扣，再从抵扣里减自付等于重复扣减。
  num benefitUnitNet(BenefitPkg p) {
    final n = benefitUsedCount(p.id);
    if (n > 0) return round2(benefitNet(p.id) / n);
    if (p.sold > 0) return round2(p.sold - p.selfPay);
    return round2(p.cut);
  }

  /// 回本所需张数（单张净赚 > 0 时）
  int? benefitPaybackCount(BenefitPkg p) {
    final un = benefitUnitNet(p);
    if (un <= 0) return null;
    return (p.cost / un).ceil();
  }

  // ─────────────────────────── 自用消费 ───────────────────────────

  /// 自用一张券：生成一笔真实支出（原价 − 券抵扣），计入收支并扣实际付款账户余额。
  /// 买券成本已在购买账单登记，这里不重复计成本；抵扣节省只进回本分析。
  ///
  /// [packageId] 可为空：表示「券包以外」的独立满减券（与转卖的「不关联券包」一致），
  /// 此时通过 [couponThreshold] / [couponCut] 指定满 X 减 Y，不占用任何券包张数，
  /// 也不进任何券包的回本统计。
  Record recordBenefitSelfUse({
    String? packageId,
    required num charge,
    String? accountId,
    required String date,
    String? note,
    String? ledger,
    num couponThreshold = 0,
    num couponCut = 0,
  }) {
    final pid = (packageId ?? '').trim();
    if (!charge.isFinite || charge <= 0) throw StateError('消费金额必须大于零');
    BenefitPkg? p;
    if (pid.isNotEmpty) {
      final matches = benefitPackages.where((p) => p.id == pid).toList();
      if (matches.length != 1) throw StateError('券包不存在或编号重复，无法安全使用');
      p = matches.single;
      if (isChoiceBenefit(p)) throw StateError('多选权益包请在权益账户中手动标记使用');
      if (p.total <= 0 || p.cut <= 0 || p.charge <= 0)
        throw StateError('该券包没有可自用的券面');
      if (benefitUsedCount(pid) >= p.total) throw StateError('这个券包的券已用完');
      if (couponCut > 0) throw StateError('已关联券包时不能重复使用满减券');
    } else {
      // 券包以外的独立满减券：与转卖独立单同口径校验。
      if (!couponThreshold.isFinite || couponThreshold < 0) {
        throw StateError('满减券门槛不能为负数');
      }
      if (!couponCut.isFinite || couponCut < 0) {
        throw StateError('满减券抵扣金额不能为负数');
      }
      if (couponCut <= 0) throw StateError('请选择券包或填写满减券');
      if (couponThreshold <= 0) throw StateError('请填写满减券门槛');
      if (couponCut > couponThreshold) throw StateError('满减券抵扣金额不能大于门槛');
      if (charge < couponThreshold) throw StateError('消费金额未达到满减券门槛');
    }
    final acc = account(accountId);
    if (accountId != null &&
        accountId.isNotEmpty &&
        acc != null &&
        acc.type == 'benefit') {
      throw StateError('请选择普通资金账户');
    }
    final rawCut = p != null ? p.cut : couponCut;
    final usedCut = rawCut > charge ? round2(charge) : round2(rawCut);
    final pay = round2(charge - usedCut < 0 ? 0 : charge - usedCut);
    final text = (note ?? '').trim();
    final rec = addRecord({
      'type': 'expense',
      'amount': pay,
      'catId': 'benefit_self',
      'accountId': accountId == null || accountId.isEmpty ? null : accountId,
      'date': date,
      'ledger': (ledger == null || ledger.isEmpty) ? state.ledger : ledger,
      'note': text.isEmpty
          ? (p != null
              ? '自用消费 · 原价 ¥${fmtNumSimple(charge)} · 券抵 ¥${fmtNumSimple(usedCut)}'
              : '自用消费 · 原价 ¥${fmtNumSimple(charge)} · 满减券抵 ¥${fmtNumSimple(usedCut)}')
          : text,
      'excludeFromStats': false,
      'excludeFromBudget': false,
      'extra': {
        if (p != null) 'benefitPkgId': pid,
        if (p == null) 'benefitCouponThreshold': round2(couponThreshold),
        if (p == null) 'benefitCouponCut': round2(couponCut),
        'benefitRole': 'self_use',
        'benefitLabel': '自用消费',
        'benefitCharge': round2(charge),
        'benefitSaving': usedCut,
      },
    });
    // 最后一张券用完后自动归档（多选权益包 / 独立满减券不走这里）。
    if (p != null) autoArchiveIfExhausted(pid);
    return rec;
  }

  // ─────────────────────────── 分阶段代充 ───────────────────────────

  List<BenefitSaleOrder> get benefitSaleOrders {
    final v = state.raw['benefitSales'];
    if (v is! List) return const [];
    final out = <BenefitSaleOrder>[];
    for (final e in v) {
      if (e is Map<String, dynamic>) {
        out.add(BenefitSaleOrder(e));
      } else if (e is Map) {
        out.add(BenefitSaleOrder(Map<String, dynamic>.from(e)));
      }
    }
    return out;
  }

  BenefitSaleOrder? benefitSaleOrder(String? id) {
    if (id == null || id.isEmpty) return null;
    final raw = _benefitSaleRaw(id);
    return raw == null ? null : BenefitSaleOrder(raw);
  }

  Map<String, dynamic>? _benefitSaleRaw(String id) {
    final v = state.raw['benefitSales'];
    if (v is! List) return null;
    for (var i = 0; i < v.length; i++) {
      final e = v[i];
      if (e is! Map || '${e['id']}' != id) continue;
      if (e is Map<String, dynamic>) return e;
      final m = Map<String, dynamic>.from(e);
      v[i] = m;
      return m;
    }
    return null;
  }

  List<dynamic> _benefitSaleList() {
    final v = state.raw['benefitSales'];
    if (v is List) return v;
    final list = <dynamic>[];
    state.raw['benefitSales'] = list;
    return list;
  }

  void _dropBenefitSaleOrdersOfPackage(String pkgId) {
    final v = state.raw['benefitSales'];
    if (v is! List) return;
    v.removeWhere((e) => e is Map && '${e['pkgId']}' == pkgId);
  }

  List<Record> benefitSaleFlows(String orderId) => records
      .where((r) => '${r.raw['benefitSaleId'] ?? ''}' == orderId)
      .toList();

  /// 某阶段是否已确认（以真实流水为准，手动删流水或撤销后自动回到未确认）。
  bool isBenefitSaleStageConfirmed(String orderId, String stage) {
    final roles = benefitSaleFlows(orderId).map((r) => r.benefitRole).toSet();
    switch (stage) {
      case 'deposit':
        return roles.contains('deposit_out');
      case 'refund':
        // 退款阶段同时包含「押金退回」与「充电自付」两条流水，两者齐全才算已确认。
        return roles.contains('deposit_in') && roles.contains('charge');
      case 'collect':
        return roles.contains('sale');
    }
    return false;
  }

  int benefitSaleConfirmedCount(String orderId) => kBenefitSaleStages
      .where((s) => isBenefitSaleStageConfirmed(orderId, s))
      .length;

  bool isBenefitSaleOrderDone(String orderId) =>
      kBenefitSaleStages.every((s) => isBenefitSaleStageConfirmed(orderId, s));

  /// 该券包尚未全部确认的代充单。
  List<BenefitSaleOrder> openBenefitSaleOrders(String pkgId) =>
      benefitSaleOrders
          .where((o) => o.pkgId == pkgId && !isBenefitSaleOrderDone(o.id))
          .toList();

  /// 不关联券包的独立充电转卖单（pkgId 为空），用于权益页统一代充进度列表。
  List<BenefitSaleOrder> standaloneBenefitSaleOrders() =>
      benefitSaleOrders.where((o) => o.pkgId.isEmpty).toList();

  /// 回款中「超出满减门槛部分」：实际充电原价超过券面门槛（满 X）的差额；
  /// 未使用满减券或未超过门槛时为 0。
  double benefitSaleExcess(BenefitSaleOrder order) {
    num threshold = order.couponThreshold;
    if (threshold <= 0 && order.pkgId.isNotEmpty) {
      threshold = benefit(order.pkgId)?.charge ?? 0;
    }
    if (threshold <= 0) return 0;
    final extra = order.charge - threshold;
    return extra > 0 ? round2(extra).toDouble() : 0;
  }

  /// 全部代充单（含关联券包与独立单），权益页合并展示按时间倒序。
  List<BenefitSaleOrder> allBenefitSaleOrdersSorted() {
    final list = benefitSaleOrders.toList();
    list.sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  /// 新建一张待确认的代充单：此时不产生任何流水，也不改变任何账户余额。
  /// [packageId] 可为空：表示「不关联券包」的独立充电转卖；此时可通过
  /// [couponThreshold] / [couponCut] 使用未登记券包的满减券（满 X 减 Y），
  /// 自付 = 充电原价 − 抵扣。仍不占用任何券包张数，也不计入已登记券包的回本统计。
  BenefitSaleOrder createBenefitSaleOrder({
    String? packageId,
    required num deposit,
    required num charge,
    num sale = 0,
    num couponThreshold = 0,
    num couponCut = 0,
    required String date,
    String? accountId,
    String? note,
    String ledger = '默认账本',
  }) {
    final pid = packageId ?? '';
    BenefitPkg? pkg;
    if (pid.isNotEmpty) {
      final matches = benefitPackages.where((p) => p.id == pid).toList();
      if (matches.length != 1) throw StateError('券包不存在或编号重复，无法安全使用');
      pkg = matches.single;
      if (isChoiceBenefit(pkg)) throw StateError('多选权益包不走充电转卖，请在权益账户中标记');
      if (pkg.total <= 0 || pkg.cut <= 0) throw StateError('该券包没有可用的券面');
      if (benefitUsedCount(pid) >= pkg.total) throw StateError('这个券包的券已用完');
    }
    // 回款允许暂不登记（0）：先记录电先充，回款后续在「代充进度」里补录。
    if (!sale.isFinite || sale < 0) throw StateError('卖券回款不能为负数');
    if (!charge.isFinite || charge <= 0) throw StateError('充电金额必须大于零');
    if (!deposit.isFinite || deposit < 0) throw StateError('预存金额不能为负数');
    // 独立充电转卖可填写未登记券包的满减券；已关联券包时不能重复抵扣。
    if (!couponThreshold.isFinite || couponThreshold < 0) {
      throw StateError('满减券门槛不能为负数');
    }
    if (!couponCut.isFinite || couponCut < 0) {
      throw StateError('满减券抵扣金额不能为负数');
    }
    if (pid.isNotEmpty && couponCut > 0) {
      throw StateError('已关联券包时不能重复使用满减券');
    }
    final acc = account(accountId);
    if (acc != null && acc.type == 'benefit') throw StateError('请选择有效资金账户');
    num cut;
    var threshold = 0.0;
    if (pkg != null) {
      cut = round2(pkg.cut > charge ? charge : pkg.cut);
      // 券面充电原价即满减门槛（满 X 的 X），保存到订单便于后续回款计算超出部分。
      if (pkg.charge > 0) threshold = round2(pkg.charge);
    } else if (couponCut > 0) {
      if (couponThreshold <= 0) throw StateError('请填写满减券门槛');
      if (couponCut > couponThreshold) throw StateError('满减券抵扣金额不能大于门槛');
      if (charge < couponThreshold) throw StateError('充电金额未达到满减券门槛');
      threshold = round2(couponThreshold);
      cut = round2(couponCut > charge ? charge : couponCut);
    } else {
      cut = 0;
    }
    final selfPay = round2(charge - cut < 0 ? 0 : charge - cut);
    final dep = round2(deposit);
    final refund = round2(dep - selfPay > 0 ? dep - selfPay : 0);
    final raw = <String, dynamic>{
      'id': 'bs${_uid()}',
      'pkgId': pid,
      'deposit': dep,
      'charge': round2(charge),
      'cut': cut,
      if (threshold > 0) 'couponThreshold': threshold,
      'selfPay': selfPay,
      'refund': refund,
      'sale': round2(sale),
      'accountId': accountId == null || accountId.isEmpty ? null : accountId,
      'ledger': ledger.isEmpty ? state.ledger : ledger,
      'note': note ?? '',
      'date': date,
    };
    _benefitSaleList().add(raw);
    return BenefitSaleOrder(raw);
  }

  Record _addBenefitStageRecord({
    required BenefitSaleOrder order,
    required String role,
    required String stage,
    required String type,
    required num amount,
    required String catId,
    required String label,
    required String note,
    required bool noStats,
    bool noBalance = false,
  }) {
    return addRecord({
      'type': type,
      'amount': amount,
      'catId': catId,
      'accountId': order.accountId,
      'note': note,
      'date': order.date,
      'ledger': order.ledger.isEmpty ? state.ledger : order.ledger,
      'excludeFromStats': noStats,
      'excludeFromBudget': true,
      'extra': {
        'benefitPkgId': order.pkgId,
        'benefitSaleId': order.id,
        'benefitStage': stage,
        'benefitRole': role,
        'benefitLabel': label,
        // 代充自付已由预存与退款的差额体现，charge 仅用于统计，避免重复扣款。
        if (noBalance) 'noBalance': true,
      },
    });
  }

  /// 确认代充某一阶段并生成对应流水：
  /// - deposit：押金充值（扣预存，周转不计收支）
  /// - refund：押金退回（实际退款金额，可在此调整）+ 充电自付统计流水（不动余额）
  /// - collect：回款（计入收支并加余额）。新流程传 [salePrice]（券卖出价），
  ///   回款总额自动 = 券卖出价 + 超出满减门槛部分；传 [sale] 则按旧流程直接作为回款总额。
  /// 返回本次新生成的流水；已确认过则直接返回空列表（幂等）。
  List<Record> confirmBenefitSaleStage(String orderId, String stage,
      {num? refund, num? sale, num? salePrice}) {
    final raw = _benefitSaleRaw(orderId);
    if (raw == null) throw StateError('代充单不存在或已撤销');
    final order = BenefitSaleOrder(raw);
    // 无券包的独立充电转卖：pkg 为 null，允许确认全部阶段。
    final pkg = order.pkgId.isEmpty ? null : benefit(order.pkgId);
    if (order.pkgId.isNotEmpty && pkg == null) {
      throw StateError('券包不存在或编号重复，无法确认代充');
    }
    if (!kBenefitSaleStages.contains(stage)) throw StateError('未知的代充阶段');
    if (isBenefitSaleStageConfirmed(orderId, stage)) return const [];

    final out = <Record>[];
    switch (stage) {
      case 'deposit':
        out.add(_addBenefitStageRecord(
          order: order,
          role: 'deposit_out',
          stage: 'deposit',
          type: 'expense',
          amount: order.deposit,
          catId: 'benefit_deposit',
          label: '押金充值',
          note: order.note.isEmpty ? '平台押金充值（可退）' : order.note,
          noStats: true,
        ));
        break;
      case 'refund':
        if (!isBenefitSaleStageConfirmed(orderId, 'deposit')) {
          throw StateError('请先确认预存，再确认退款');
        }
        if (pkg != null && benefitUsedCount(order.pkgId) >= pkg.total) {
          throw StateError('这个券包的券已用完，无法继续使用');
        }
        var actualRefund = order.refund;
        if (refund != null) {
          if (!refund.isFinite || refund < 0) throw StateError('退款金额不能为负数');
          if (refund > order.deposit) throw StateError('退款金额不能超过预存金额');
          actualRefund = round2(refund);
        } else {
          // 未显式传入：以创建时确定的自付为准反推可退金额。
          // 不能直接用 order.refund——预存小于自付时它为 0，
          // 会把 selfPay 从「充电价−券抵扣」改写成预存额，少记成本。
          actualRefund = round2(order.deposit - order.selfPay);
          if (actualRefund < 0) actualRefund = 0;
        }
        final selfPay = round2(order.deposit - actualRefund);
        raw['refund'] = actualRefund;
        raw['selfPay'] = selfPay;
        final existing =
            benefitSaleFlows(orderId).map((r) => r.benefitRole).toSet();
        // 押金退回（周转，不计收支）
        if (!existing.contains('deposit_in')) {
          out.add(_addBenefitStageRecord(
            order: order,
            role: 'deposit_in',
            stage: 'refund',
            type: 'income',
            amount: actualRefund,
            catId: 'benefit_refund',
            label: '押金退回',
            note:
                '押金 ¥${fmtNumSimple(order.deposit)} − 自付 ¥${fmtNumSimple(selfPay)}',
            noStats: true,
          ));
        }
        // 充电消费：真实成本仅用于统计，不再重复扣余额
        if (!existing.contains('charge')) {
          out.add(_addBenefitStageRecord(
            order: order,
            role: 'charge',
            stage: 'refund',
            type: 'expense',
            amount: selfPay,
            catId: 'benefit_charge',
            label: '充电消费',
            note: pkg == null
                ? (order.cut > 0
                    ? '充电原价 ¥${fmtNumSimple(order.charge)} · 满减券抵扣 ¥${fmtNumSimple(order.cut)}'
                    : '充电原价 ¥${fmtNumSimple(order.charge)} · 未关联券包，全额计自付')
                : '充电原价 ¥${fmtNumSimple(order.charge)} · 用券抵扣 ¥${fmtNumSimple(order.cut)}',
            noStats: false,
            noBalance: true,
          ));
          // charge 流水占用一张券；用完后自动归档（无券包独立单跳过）。
          if (pkg != null) autoArchiveIfExhausted(order.pkgId);
        }
        break;
      case 'collect':
        if (!isBenefitSaleStageConfirmed(orderId, 'refund')) {
          throw StateError('请先确认退款，再确认对方收款');
        }
        // 回款：券卖出价 + 超出满减门槛部分；旧流程/旧单直接沿用 sale 总额。
        var saleAmount = order.sale;
        if (salePrice != null) {
          if (!salePrice.isFinite || salePrice < 0) {
            throw StateError('券卖出价不能为负数');
          }
          final excess = benefitSaleExcess(order);
          final total = round2(salePrice + excess);
          if (total <= 0) throw StateError('请先填写回款金额');
          raw['salePrice'] = round2(salePrice);
          raw['sale'] = total;
          saleAmount = total;
        } else if (sale != null) {
          if (!sale.isFinite || sale <= 0) throw StateError('回款金额必须大于零');
          saleAmount = round2(sale);
          raw['sale'] = saleAmount;
        }
        if (!saleAmount.isFinite || saleAmount <= 0) {
          throw StateError('请先填写回款金额');
        }
        out.add(_addBenefitStageRecord(
          order: order,
          role: 'sale',
          stage: 'collect',
          type: 'income',
          amount: saleAmount,
          catId: 'benefit_sale',
          label: '卖券收款',
          note: order.note.isEmpty ? '充电后转卖收款' : order.note,
          noStats: false,
        ));
        // 回款走完：原先记录的充电自付支出改为不计入预算和支出统计。
        for (final r in benefitSaleFlows(orderId)) {
          if (r.benefitRole != 'charge') continue;
          r.raw['excludeFromStats'] = true;
          r.raw['excludeFromBudget'] = true;
        }
        break;
    }
    return out;
  }

  /// 撤销某一阶段并回滚对应流水与余额；必须按「收款 → 退款 → 预存」倒序撤销。
  int revokeBenefitSaleStage(String orderId, String stage) {
    final order = benefitSaleOrder(orderId);
    if (order == null) throw StateError('代充单不存在或已撤销');
    if (!kBenefitSaleStages.contains(stage)) throw StateError('未知的代充阶段');
    final flows = benefitSaleFlows(orderId);
    bool has(String role) => flows.any((r) => r.benefitRole == role);
    switch (stage) {
      case 'collect':
        if (!has('sale')) return 0;
        // 撤销回款：恢复原先充电自付支出的统计口径（预算仍不计）。
        for (final r in flows) {
          if (r.benefitRole != 'charge') continue;
          r.raw['excludeFromStats'] = false;
          r.raw['excludeFromBudget'] = true;
        }
        break;
      case 'refund':
        if (has('sale')) throw StateError('请先撤销对方收款，再撤销退款');
        if (!has('deposit_in') && !has('charge')) return 0;
        break;
      case 'deposit':
        if (has('sale') || has('deposit_in') || has('charge')) {
          throw StateError('请先撤销后续阶段，再撤销预存');
        }
        if (!has('deposit_out')) return 0;
        break;
    }
    final targets = <Record>[];
    for (final r in flows) {
      if (stage == 'collect' && r.benefitRole == 'sale') targets.add(r);
      if (stage == 'refund' &&
          (r.benefitRole == 'deposit_in' || r.benefitRole == 'charge')) {
        targets.add(r);
      }
      if (stage == 'deposit' && r.benefitRole == 'deposit_out') targets.add(r);
    }
    var removed = 0;
    for (final r in targets) {
      if (deleteRecord(r.id)) removed++;
    }
    // 撤销 charge 后占用券减少：若该券包此前因用完被自动归档，恢复显示（无券包独立单跳过）。
    if (removed > 0 && order.pkgId.isNotEmpty)
      autoUnarchiveIfRevived(order.pkgId);
    return removed;
  }

  /// 撤销整张代充单：按阶段倒序回滚全部已确认流水与余额，再移除代充单。
  bool voidBenefitSaleOrder(String orderId) {
    final raw = _benefitSaleRaw(orderId);
    if (raw == null) return false;
    for (final stage in const ['collect', 'refund', 'deposit']) {
      revokeBenefitSaleStage(orderId, stage);
    }
    final list = state.raw['benefitSales'];
    if (list is List) {
      list.removeWhere((e) => e is Map && '${e['id']}' == orderId);
    }
    return true;
  }

  /// 一次充电转卖（兼容旧入口）：创建代充单并依次确认全部三个阶段。
  /// [deposit] 平台充值押金（可退）  [charge] 本次充电原价
  /// [sale] 卖券收款  [pkg] 使用的券包  [date] 记账时间 ISO
  /// [accountId] 押金进出与卖券收款关联的账户
  List<Record> addBenefitSale({
    required BenefitPkg pkg,
    required num deposit,
    required num charge,
    required num sale,
    required String date,
    String? accountId,
    String? note,
    String ledger = '默认账本',
  }) {
    if (charge <= 0 || sale <= 0) return const [];
    final order = createBenefitSaleOrder(
      packageId: pkg.id,
      deposit: deposit,
      charge: charge,
      sale: sale,
      date: date,
      accountId: accountId,
      note: note,
      ledger: ledger,
    );
    confirmBenefitSaleStage(order.id, 'deposit');
    confirmBenefitSaleStage(order.id, 'refund');
    confirmBenefitSaleStage(order.id, 'collect');
    return benefitSaleFlows(order.id);
  }

  // ─────────────────────────── 首期时间 / 到期提醒 ───────────────────────────

  /// 发券期数 = 券总数 ÷ 每月发券张数（向上取整，至少 1 期）。
  int benefitPeriods(BenefitPkg p) => benefitPeriodsOf(p.total, p.perMonth);

  int benefitPeriodsOf(num total, num perMonth) {
    if (!total.isFinite || total <= 0 || !perMonth.isFinite || perMonth <= 0) {
      return 1;
    }
    return (total / perMonth).ceil();
  }

  /// 由首期时间按自然月加「期数」推算到期日；月末自动收敛到目标月最后一天。
  DateTime? benefitDerivedExpiryOf(
      String? firstIssueOn, num total, num perMonth) {
    if (firstIssueOn == null || firstIssueOn.trim().isEmpty) return null;
    final d = DateTime.tryParse(firstIssueOn.trim());
    if (d == null) return null;
    final start = DateTime(d.year, d.month, d.day);
    return _benefitAddMonths(start, benefitPeriodsOf(total, perMonth));
  }

  DateTime? benefitDerivedExpiry(BenefitPkg p) =>
      benefitDerivedExpiryOf(p.firstIssueOn, p.total, p.perMonth);

  /// 发券计划：第 i 期在「首期 + i 个月」发券，每张券自当期发券日起 1 个月内有效。
  /// 最后一期的到期日即整包到期日（首期 + 期数个月）。
  List<({int period, String issueOn, String expiryOn, num count})>
      benefitIssueScheduleOf(String? firstIssueOn, num total, num perMonth) {
    if (firstIssueOn == null || firstIssueOn.trim().isEmpty) return const [];
    final d = DateTime.tryParse(firstIssueOn.trim());
    if (d == null) return const [];
    final periods = benefitPeriodsOf(total, perMonth);
    final out = <({int period, String issueOn, String expiryOn, num count})>[];
    final per = perMonth > 0 ? perMonth : total;
    for (var i = 0; i < periods; i++) {
      final issue = _benefitAddMonths(DateTime(d.year, d.month, d.day), i);
      final expiry = _benefitAddMonths(DateTime(d.year, d.month, d.day), i + 1);
      final isLast = i == periods - 1;
      final count = isLast && per > 0 && total % per != 0
          ? (total - per * (periods - 1)).clamp(0, total)
          : per;
      out.add((
        period: i + 1,
        issueOn: _benefitYmd(issue),
        expiryOn: _benefitYmd(expiry),
        count: count,
      ));
    }
    return out;
  }

  List<({int period, String issueOn, String expiryOn, num count})>
      benefitIssueSchedule(BenefitPkg p) =>
          benefitIssueScheduleOf(p.firstIssueOn, p.total, p.perMonth);

  /// 第 index 张券（0 基）所属的期次与发券/到期日期，用于详情页点格子查看。
  /// 与 benefitCouponStates 的分配口径一致：按顺序把券分到各期，末期补齐余数。
  /// 无发券计划的旧数据返回 null（界面据此不显示日期行）。
  ({int period, String issueOn, String expiryOn})? benefitCouponDateAt(
      BenefitPkg p, int index) {
    if (index < 0 || index >= p.total) return null;
    final schedule = benefitIssueSchedule(p);
    if (schedule.isEmpty) return null;
    var cursor = 0;
    for (final e in schedule) {
      final cnt = e.count.clamp(0, p.total.toInt() - cursor).toInt();
      if (index < cursor + cnt) {
        return (period: e.period, issueOn: e.issueOn, expiryOn: e.expiryOn);
      }
      cursor += cnt;
    }
    return null;
  }

  /// 逐张券的状态（用于详情网格着色）：used 已用 / pending 未发券 /
  /// active 生效中 / expired 已过期。按发券计划把券分配到各期，逐张按
  /// 「发券日 ≤ 今天 ≤ 到期日」判定；无发券计划的旧数据按整包到期日判定。
  /// 已用张数按顺序从前往后占（与现有 used 计数口径一致）。
  List<String> benefitCouponStates(BenefitPkg p, {DateTime? today}) {
    final total = p.total.clamp(0, 1000).toInt();
    if (total <= 0) return const <String>[];
    final used = benefitUsedCount(p.id).clamp(0, total);
    final now = today ?? DateTime.now();
    final d0 = DateTime(now.year, now.month, now.day);
    final out = List<String>.filled(total, 'active');

    final schedule = benefitIssueSchedule(p);
    if (schedule.isEmpty) {
      // 旧数据没有发券计划：用整包到期日判定。
      final exp = benefitFinalExpiryDate(p);
      final expired = exp != null && exp.isBefore(d0);
      for (var i = 0; i < total; i++) {
        out[i] = i < used ? 'used' : (expired ? 'expired' : 'active');
      }
      return out;
    }

    var index = 0;
    for (final e in schedule) {
      final issue = DateTime.tryParse(e.issueOn);
      final expiry = DateTime.tryParse(e.expiryOn);
      final issueDay =
          issue == null ? null : DateTime(issue.year, issue.month, issue.day);
      final expDay = expiry == null
          ? null
          : DateTime(expiry.year, expiry.month, expiry.day);
      final cnt = e.count.clamp(0, total - index).toInt();
      for (var k = 0; k < cnt && index < total; k++, index++) {
        if (index < used) {
          out[index] = 'used';
        } else if (issueDay != null && d0.isBefore(issueDay)) {
          out[index] = 'pending';
        } else if (expDay != null && expDay.isBefore(d0)) {
          out[index] = 'expired';
        } else {
          out[index] = 'active';
        }
      }
      if (index >= total) break;
    }
    // 计划张数不足总数时，剩余券按未发券处理，避免误显示为生效。
    for (; index < total; index++) {
      out[index] = index < used ? 'used' : 'pending';
    }
    return out;
  }

  /// 末期满期日：首期时间 + 期数个月；未设置首期时兼容旧数据的 expiresOn。
  DateTime? benefitFinalExpiryDate(BenefitPkg p) {
    final derived = benefitDerivedExpiry(p);
    if (derived != null) return derived;
    final s = p.expiresOn;
    if (s == null) return null;
    final d = DateTime.tryParse(s);
    if (d == null) return null;
    return DateTime(d.year, d.month, d.day);
  }

  /// 当前生效的到期日：每期券自发券日起 1 个月内有效，取第一个尚未到期的当期到期日；
  /// 全部过期后取末期满期。旧数据没有发券计划时仍用原 expiresOn。
  DateTime? benefitExpiryDate(BenefitPkg p, {DateTime? today}) {
    final schedule = benefitIssueSchedule(p);
    if (schedule.isEmpty) return benefitFinalExpiryDate(p);
    final n = today ?? DateTime.now();
    final d0 = DateTime(n.year, n.month, n.day);
    for (final e in schedule) {
      final raw = DateTime.tryParse(e.expiryOn);
      if (raw == null) continue;
      final exp = DateTime(raw.year, raw.month, raw.day);
      if (!exp.isBefore(d0)) return exp;
    }
    final last = DateTime.tryParse(schedule.last.expiryOn);
    return last == null
        ? benefitFinalExpiryDate(p)
        : DateTime(last.year, last.month, last.day);
  }

  /// 当前生效到期日字符串（YYYY-MM-DD）；未设置或非法返回 null。
  String? benefitExpiryYmd(BenefitPkg p, {DateTime? today}) {
    final d = benefitExpiryDate(p, today: today);
    return d == null ? null : _benefitYmd(d);
  }

  /// 末期满期字符串（YYYY-MM-DD），用于展示整包周期终点。
  String? benefitFinalExpiryYmd(BenefitPkg p) {
    final d = benefitFinalExpiryDate(p);
    return d == null ? null : _benefitYmd(d);
  }

  /// 距离到期还有多少天：负数=已过期天数，0=今天到期，null=未设置。
  int? benefitExpiryDaysLeft(BenefitPkg p, {DateTime? today}) {
    final e = benefitExpiryDate(p, today: today);
    if (e == null) return null;
    final n = today ?? DateTime.now();
    final d0 = DateTime(n.year, n.month, n.day);
    return e.difference(d0).inDays;
  }

  /// 到期状态：none（未设置）/ expired（已过期）/ expiring（7 天内）/ active。
  String benefitExpiryState(BenefitPkg p, {DateTime? today}) {
    final left = benefitExpiryDaysLeft(p, today: today);
    if (left == null) return 'none';
    if (left < 0) return 'expired';
    if (left <= kBenefitExpiryWarnDays) return 'expiring';
    return 'active';
  }

  /// 是否还有未用完的权益：普通券包按已用张数，多选权益包按可选次数。
  bool benefitHasRemaining(BenefitPkg p) {
    if (isChoiceBenefit(p)) {
      final opts = p.raw['choiceOptions'] as List;
      final limit = (num.tryParse('${p.raw['choiceLimit'] ?? 1}') ?? 1).toInt();
      final selected =
          opts.where((o) => o is Map && o['selected'] == true).length;
      return selected < (limit < 1 ? 1 : limit);
    }
    if (p.total <= 0) return false;
    return benefitUsedCount(p.id) < p.total;
  }

  /// 需要提醒的券包：已过期或 withinDays 天内到期，且还有未用完的权益。
  List<BenefitPkg> benefitExpiryReminders(
      {DateTime? today, int withinDays = kBenefitExpiryWarnDays}) {
    final out = <BenefitPkg>[];
    for (final p in benefitPackages) {
      if (p.archived) continue; // 归档券包不再提醒
      final left = benefitExpiryDaysLeft(p, today: today);
      if (left == null) continue;
      if (!benefitHasRemaining(p)) continue;
      if (left <= withinDays) out.add(p);
    }
    out.sort((a, b) {
      final la = benefitExpiryDaysLeft(a, today: today) ?? 0;
      final lb = benefitExpiryDaysLeft(b, today: today) ?? 0;
      return la.compareTo(lb);
    });
    return out;
  }
}

/// store 内用的轻量数字格式化（避免依赖 UI 层的 fmtMoney）
String fmtNumSimple(num v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

/// 自然月加法：目标月没有对应日时收敛到该月最后一天（如 1-31 + 1 月 = 2-28）。
DateTime _benefitAddMonths(DateTime d, int months) {
  final total = (d.year * 12 + (d.month - 1)) + months;
  final year = total ~/ 12;
  final month = total % 12 + 1;
  final lastDay = DateTime(year, month + 1, 0).day;
  return DateTime(year, month, d.day > lastDay ? lastDay : d.day);
}

String _benefitYmd(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';
