part of 'store.dart';

/// RC 展示账单批处理索引。
///
/// 展示账单以 [rcCreditOf] 指向源消费单，幂等同步保证「每个源单最多一条」。
/// 迁移 / 重算会逐条调用 [StoreRc._syncRcCreditRecord]，若每条都倒序扫描
/// 整份 raw 列表（5 万条 → 25 亿次比较）会退化成 O(n²)。本类建表时一次性
/// O(n) 建立 srcId → 展示账单映射，把查找降到 O(1)，删除延迟到 [flush]
/// 批量执行。仅用于批量迁移 / 重算路径；单条到账等交互路径仍走原逻辑。
class RcCreditBatchIndex {
  RcCreditBatchIndex(this.list) {
    for (final e in list) {
      if (e is Map && e['rcCreditRecord'] == true) {
        final key = '${e['rcCreditOf'] ?? ''}';
        if (key.isNotEmpty) bySource.putIfAbsent(key, () => e);
      }
    }
  }

  /// 被索引的 raw 账单列表（与 state.raw['records'] 同一对象）。
  final List list;

  /// srcId → 展示账单原始 Map（保留原始对象引用，供批量删除精确匹配）。
  final Map<String, Map> bySource = <String, Map>{};

  final Set<Map> _pendingRemove = <Map>{};

  /// 取源单对应的展示账单视图；不存在返回 null。
  Map<String, dynamic>? target(String srcId) =>
      bySource[srcId]?.cast<String, dynamic>();

  /// 新增展示账单：同步进列表和索引。
  void add(String srcId, Map<String, dynamic> record) {
    list.add(record);
    bySource[srcId] = record;
  }

  /// 标记删除源单对应的展示账单；返回是否确实删掉了一条。
  bool remove(String srcId) {
    final m = bySource.remove(srcId);
    if (m == null) return false;
    _pendingRemove.add(m);
    return true;
  }

  /// 一次性落实删除（O(n) 一次），避免逐条 removeAt 的 O(n²) 搬移。
  void flush() {
    if (_pendingRemove.isEmpty) return;
    list.removeWhere((e) => _pendingRemove.contains(e));
    _pendingRemove.clear();
  }
}

extension StoreRc on Store {
  /// 找到这张卡的消费应计入哪个 Reward+ 积分账户。
  /// 优先用 Reward+ 里显式勾选的来源账户（rcSourceAccountIds）——
  /// 只要任一 rc 账户配了来源，就只认配置；否则回退卡名识别，兼容老数据。
  Account? _rcAccountFor(Account card, String ledger) {
    if (card.type != 'credit') return null;
    final lg = ledger.isEmpty ? state.ledger : ledger;
    final rcList = <Account>[];
    for (final a in state.accounts) {
      if (a.type != 'rc' || a.hidden) continue;
      if (!accountInLedger(a, lg)) continue;
      rcList.add(a);
    }
    // 显式配置优先
    final configured = rcList.where((a) {
      final src = a.raw['rcSourceAccountIds'];
      return src is List && src.isNotEmpty;
    }).toList();
    if (configured.isNotEmpty) {
      for (final a in configured) {
        final ids =
            (a.raw['rcSourceAccountIds'] as List).map((e) => '$e').toSet();
        if (ids.contains(card.id)) return a;
      }
      // 已配置来源账户，但本卡不在任何列表 → 不参与积分
      return null;
    }
    // 回退：旧的卡名识别（向后兼容）
    if (!isHsbcRewardsCard(card)) return null;
    Account? fallback;
    for (final a in rcList) {
      final name = a.name.toLowerCase();
      if (name.contains('汇丰') ||
          name.contains('滙豐') ||
          name.contains('hsbc') ||
          name.contains('rewards')) {
        return a;
      }
      fallback ??= a;
    }
    return fallback;
  }

  /// 重算未入账账单的奖赏钱字段（规则调整后的数据迁移）。
  /// 已入账积分已加进 Reward+ 余额，不回写，避免账实不一致。
  /// 同时清掉旧的自动到账日期（改为手动到账）、按余数累计规则重算。
  /// 通过前后指纹比较保证幂等：第二次运行时字段不再变化，返回 false。
  bool _migrateRcManualArrival() {
    bool hasPendingRc() => records.any((r) =>
        '${r.raw['rcAccountId'] ?? ''}'.isNotEmpty &&
        '${r.raw['rcStatus'] ?? ''}' == 'pending');
    // 老数据带 rcPostDate 的先清掉（改手动到账）
    var cleared = false;
    for (final r in records) {
      if (r.raw['rcPostDate'] != null) {
        r.raw.remove('rcPostDate');
        cleared = true;
      }
    }
    if (!hasPendingRc()) return cleared;

    String fingerprint() => records
        .where((r) => '${r.raw['rcStatus'] ?? ''}' == 'pending')
        .map((r) => '${r.id}:${r.raw['rcPoints']}:${r.raw['rcRemainder']}')
        .join('|');
    final before = fingerprint();
    recomputePendingRcPoints();
    markRecordsChanged();
    return cleared || fingerprint() != before;
  }

  /// 迁移：金额零头按账单月累计（月内结转、月初清零，对齐汇丰月结单）：
  ///   remainder(本笔) = (上笔余数 + 本笔净额) % 250
  /// 按「账户 + 子币种 + 月份」分组重算并回填 rcCarryIn / rcCarryBonus。
  /// 另一套「积分小数结转」(rcFracIn/Out) 仍按时间链回填，不受影响。
  /// 已入账记录仅修余数与小数结转，不回溯扣减到账积分（避免破坏到账流水）；
  /// 待到账记录随后整体重算积分。幂等，可重复执行。
  bool repairRcRemainderCarry() {
    var changed = false;
    String fingerprint() => records
        .where((r) => '${r.raw['rcAccountId'] ?? ''}'.isNotEmpty)
        .map((r) => [
              r.id,
              r.raw['channel'],
              r.raw['rcPoints'],
              r.raw['rcBasePoints'],
              r.raw['rcRemainder'],
              r.raw['rcCarryIn'],
              r.raw['rcCarryBonus'],
              r.raw['rcRate'],
              r.raw['rcStatus'],
              r.raw['rcArrivedPoints'],
            ].join(':'))
        .join('|');
    final before = fingerprint();
    // 老数据可能只存了渠道标签、channel 为空：先按标签反推，
    // 否则补过 Apple Pay 标签的历史账单仍按 0.4% 基础档计算。
    for (final r in records) {
      final raw = r.raw;
      if ('${raw['type'] ?? ''}' != 'expense') continue;
      final tags = raw['tagIds'];
      if (tags is! List) continue;
      final derived = channelFromTagIds([for (final e in tags) '$e']);
      if (derived.isNotEmpty && derived != '${raw['channel'] ?? ''}') {
        raw['channel'] = derived;
        changed = true;
      }
    }
    // 按「账户 + 子币种 + 月份」分组重算月内累计余数（月初归零）。
    final groups = <String, List<(int, Record)>>{};
    for (var i = 0; i < records.length; i++) {
      final r = records[i];
      final raw = r.raw;
      if ('${raw['rcAccountId'] ?? ''}'.isEmpty) continue;
      if (raw['rcRemainder'] == null) continue;
      final dst = '${raw['currency'] ?? ''}' == 'CNY' ? 'CNY' : 'HKD';
      final d = '${raw['date'] ?? ''}';
      final ym = d.length >= 7 ? d.substring(0, 7) : '';
      groups
          .putIfAbsent('${raw['rcAccountId']}|$dst|$ym', () => [])
          .add((i, r));
    }
    for (final list in groups.values) {
      list.sort((a, b) {
        final c = a.$2.date.compareTo(b.$2.date);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
      num carry = 0; // 月内金额零头，每组（同月）从 0 开始
      for (final e in list) {
        final raw = e.$2.raw;
        final currency = '${raw['currency'] ?? ''}';
        // 余数按实际入账净额累计：原金额 + 手续费 - 优惠。
        final gross = round2(num.tryParse('${raw['amount']}') ?? 0);
        final fee = round2(num.tryParse('${raw['fee']}') ?? 0);
        final discount = round2(num.tryParse('${raw['discount']}') ?? 0);
        final amount = round2(math.max(0, gross + fee - discount));
        final hkd = (currency == 'HKD' || currency == 'CNY')
            ? amount
            : convert(amount, currency, 'HKD');
        final base = ((carry + hkd) / 250).floor();
        final rem = round2(carry + hkd - base * 250);
        final carryIn = round2(carry);
        final ownBase = (hkd / 250).floor();
        final recordedBase = num.tryParse('${raw['rcBasePoints'] ?? 0}') ?? 0;
        final bonus = round2(recordedBase - ownBase);
        // 待到账交给 recomputePendingRcPoints 统一重算；已入账只修正余数与继承字段。
        if ('${raw['rcStatus'] ?? ''}' == 'posted') {
          final old = num.tryParse('${raw['rcRemainder']}') ?? 0;
          if ((old - rem).abs() > 0.005) {
            raw['rcRemainder'] = rem;
            changed = true;
          }
          if ((num.tryParse('${raw['rcCarryIn'] ?? -1}') ?? -1) != carryIn) {
            raw['rcCarryIn'] = carryIn;
            changed = true;
          }
          final oldBonus = num.tryParse('${raw['rcCarryBonus'] ?? -1}') ?? -1;
          if (bonus > 0 && oldBonus != bonus) {
            raw['rcCarryBonus'] = bonus;
            changed = true;
          } else if (bonus <= 0 && oldBonus != 0) {
            raw['rcCarryBonus'] = 0;
            changed = true;
          }
          // 积分小数结转链保留：已入账记录的小数零头也要补上，
          // 否则下一笔拿不到结转值。注意这条链跨月连续，按账户+币种分组。
          final rp = num.tryParse('${raw['rcPoints'] ?? 0}') ?? 0;
          final ownFrac = round2(rp - rp.floor());
          if ((num.tryParse('${raw['rcFracOut'] ?? -1}') ?? -1) != ownFrac) {
            raw['rcFracOut'] = ownFrac;
            changed = true;
          }
        }
        carry = rem;
      }
    }
    // 积分小数的 rcFracIn 链跨月连续，单独按「账户 + 币种」回填。
    final fracGroups = <String, List<(int, Record)>>{};
    for (var i = 0; i < records.length; i++) {
      final r = records[i];
      final raw = r.raw;
      if ('${raw['rcAccountId'] ?? ''}'.isEmpty) continue;
      if (raw['rcRemainder'] == null) continue;
      final dst = '${raw['currency'] ?? ''}' == 'CNY' ? 'CNY' : 'HKD';
      fracGroups
          .putIfAbsent('${raw['rcAccountId']}|$dst', () => [])
          .add((i, r));
    }
    for (final list in fracGroups.values) {
      list.sort((a, b) {
        final c = a.$2.date.compareTo(b.$2.date);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
      num frac = 0;
      for (final e in list) {
        final raw = e.$2.raw;
        if ('${raw['rcStatus'] ?? ''}' == 'posted') {
          if ((num.tryParse('${raw['rcFracIn'] ?? -1}') ?? -1) != frac) {
            raw['rcFracIn'] = frac;
            changed = true;
          }
          final rp = num.tryParse('${raw['rcPoints'] ?? 0}') ?? 0;
          frac = round2(rp - rp.floor());
        }
      }
    }
    final pending = records.any((r) =>
        '${r.raw['rcAccountId'] ?? ''}'.isNotEmpty &&
        '${r.raw['rcStatus'] ?? ''}' == 'pending');
    if (pending) recomputePendingRcPoints();
    markRecordsChanged();
    return changed || fingerprint() != before;
  }

  bool recomputePendingRcPoints() {
    var changed = false;
    // 按时间正序重算：积分小数结转依赖前序记录，顺序不同结果不同
    final order = <String, int>{};
    for (var i = 0; i < records.length; i++) {
      order[records[i].id] = i;
    }
    final pending = records.where((r) {
      final raw = r.raw;
      if ('${raw['rcAccountId'] ?? ''}'.isEmpty) return false;
      // 建账户 / 手动录入的积分是确定值，不参与消费积分重算
      // （_applyRcPoints 会清掉非信用卡记录的 rc 字段，必须排除）。
      if (isManualRcPoints(raw)) return false;
      return '${raw['rcStatus'] ?? ''}' == 'pending';
    }).toList()
      ..sort((a, b) {
        final c = a.date.compareTo(b.date);
        return c != 0 ? c : (order[a.id] ?? 0).compareTo(order[b.id] ?? 0);
      });
    final batch =
        RcCreditBatchIndex(state.raw['records'] as List? ?? <dynamic>[]);
    for (final r in pending) {
      _applyRcPoints(r.raw, account('${r.raw['accountId'] ?? ''}'));
      _syncRcCreditRecord(r.raw, batch: batch);
      changed = true;
    }
    batch.flush();
    markRecordsChanged();
    return changed;
  }

  /// Reward+ 来源账户配置变化后重算积分。
  /// 与 [recomputePendingRcPoints] 只重算已挂 rc 账户的 pending 不同，
  /// 这里覆盖所有信用卡支出（含从未算分的、被移出来源需清分的）。
  /// 安全边界：已到账（posted）或已有到账明细的记录一律不动，避免账实不符。
  bool recomputeRcForSourceAccounts() {
    var changed = false;
    final order = <String, int>{};
    for (var i = 0; i < records.length; i++) {
      order[records[i].id] = i;
    }
    final targets = records.where((r) {
      final raw = r.raw;
      if ('${raw['type']}' != 'expense') return false;
      if (raw['companionOf'] != null || raw['periodicId'] != null) return false;
      // 已到账 / 有到账明细的保持原样
      if ('${raw['rcStatus'] ?? ''}' == 'posted') return false;
      if ((num.tryParse('${raw['rcArrivedPoints'] ?? 0}') ?? 0) > 0) {
        return false;
      }
      final from = account('${raw['accountId'] ?? ''}');
      return from != null && from.type == 'credit';
    }).toList()
      ..sort((a, b) {
        final c = a.date.compareTo(b.date);
        return c != 0 ? c : (order[a.id] ?? 0).compareTo(order[b.id] ?? 0);
      });
    final batch =
        RcCreditBatchIndex(state.raw['records'] as List? ?? <dynamic>[]);
    for (final r in targets) {
      _applyRcPoints(r.raw, account('${r.raw['accountId'] ?? ''}'));
      _syncRcCreditRecord(r.raw, batch: batch);
      changed = true;
    }
    batch.flush();
    markRecordsChanged();
    return changed;
  }

  void _applyRcPoints(Map<String, dynamic> rec, Account? from,
      {bool followArrived = false}) {
    rec.remove('rcAccountId');
    rec.remove('rcPoints');
    rec.remove('rcBasePoints');
    rec.remove('rcChoicePoints');
    rec.remove('rcChoiceEligible');
    rec.remove('rcMainlandPoints');
    rec.remove('rcMainlandEligible');
    rec.remove('rcTravelPoints');
    rec.remove('rcDiningPoints');
    rec.remove('rcRemainder');
    rec.remove('rcCarryIn');
    rec.remove('rcCarryBonus');
    rec.remove('rcPostPoints');
    rec.remove('rcFracIn');
    rec.remove('rcFracOut');
    rec.remove('rcSubCurrency');
    rec.remove('rcPostDate');
    rec.remove('rcStatus');
    // 系统账单（账户创建的期初流水 / 手动改余额的「余额调整」）只是余额流水，
    // 不是真实消费，即便挂在信用卡上也不参与 RC 积分计算。放在清除字段之后，
    // 顺带把历史误算到这类账单上的积分字段一并抹掉。
    if (_isSystemRecordRaw(rec)) return;
    if ('${rec['type']}' != 'expense') return;
    if (rec['companionOf'] != null || rec['periodicId'] != null) return;
    // 奖赏钱积分只适用于信用卡，储蓄卡/借记卡一律不计算。
    // 是否参与积分、归属哪个 Reward+ 账户，统一由 _rcAccountFor 判定：
    // 优先读 Reward+ 编辑界面勾选的来源账户，未配置时回退卡名识别。
    if (from == null || from.type != 'credit') return;
    final ledger = '${rec['ledger'] ?? state.ledger}';
    final rc = _rcAccountFor(from, ledger);
    if (rc == null) return;

    final currency = '${rec['currency'] ?? ''}';
    // RC 按实际入账金额计算：原消费金额 + 手续费 - 优惠。
    // 手续费 / 优惠本身是拆出来的从属账单，不会重复计积分；
    // 这里只看主账单上的 fee/discount 字段，余额与统计口径也一致。
    final gross = round2(num.tryParse('${rec['amount']}') ?? 0);
    final fee = round2(num.tryParse('${rec['fee']}') ?? 0);
    final discount = round2(num.tryParse('${rec['discount']}') ?? 0);
    final amount = round2(math.max(0, gross + fee - discount));
    if (amount <= 0) return;
    // 港币 / 人民币 1:1，其它币种按汇率折港币
    final hkd = (currency == 'HKD' || currency == 'CNY')
        ? amount
        : convert(amount, currency, 'HKD');
    final date = DateTime.tryParse('${rec['date'] ?? ''}') ?? DateTime.now();
    final month = '${date.year}-${date.month.toString().padLeft(2, '0')}';
    final catKey = rcCategoryKey(category('${rec['catId'] ?? ''}')?.name ?? '');
    // 基础分按「账单月净消费总额」取整：月内零头逐笔累计到下笔凑分，
    // 月初归零（与汇丰月结单一致，如 11 月港币 19 笔合计 10,581.38 → 42 分）。
    // rcRemainder 存「截至本笔的月内累计余数」，作为下一笔的 carryIn。
    // 注意区分另一套机制：积分小数结转（fracIn/fracOut）——那是「精确积分
    // 296.6 → 入账 296，0.6 分留待下笔」，与本处的金额零头无关，需保留。
    final dstCurrency = currency == 'CNY' ? 'CNY' : 'HKD';
    final recDate = '${rec['date'] ?? ''}';
    final thisId = '${rec['id'] ?? ''}';
    // 本笔在全量账单中的位置：-1 表示尚未插入（新增场景）。
    // 同日期的先后顺序用它来判定，避免把「排在后面」的记录当成前序。
    final thisIndex =
        records.indexWhere((e) => '${e.raw['id'] ?? ''}' == thisId);
    // 积分小数结转：跨月连续，取时间上最后一笔前序的 rcFracOut。
    var fracDate = '';
    var fracIndex = -1;
    // 金额零头：只在同月内累计（月初归零），取同月最后一笔前序的 rcRemainder。
    var carryDate = '';
    var carryIndex = -1;
    num carryIn = 0;
    num fracIn = 0;
    // 只在「本 RC 账户 + 本子币种」的候选集里找前序，不再扫全量账单。
    // 重算整条积分链路时每笔都要找一次前序，原实现是 O(n²)。
    // 候选集是全量账单中「属于本 RC 账户」的子序列，顺序与全表一致，
    // 因此这里用候选集内的位置与本笔在候选集内的位置比较，
    // 语义与原来的全表下标比较完全等价。
    final rcCandidates = index.rcAccountRecords(rc.id);
    final thisCandidateIndex =
        thisIndex >= 0 ? rcCandidates.indexWhere((e) => e.id == thisId) : -1;
    for (var i = 0; i < rcCandidates.length; i++) {
      final other = rcCandidates[i];
      final o = other.raw;
      if ('${o['id'] ?? ''}' == thisId) continue;
      if (o['rcRemainder'] == null) continue;
      // 币种按目标子账户归类，避免港币零头混进人民币累计
      final oc = '${o['currency'] ?? ''}' == 'CNY' ? 'CNY' : 'HKD';
      if (oc != dstCurrency) continue;
      // 只取时间更早（同时间按记录顺序在前）的最后一笔
      final od = '${o['date'] ?? ''}';
      if (od.compareTo(recDate) > 0) continue;
      // 新增记录在 _applyRcPoints 之后才插入 records，此时本笔不在候选集里，
      // 同日期的已有记录都算前序；编辑已有记录时才按位置截断。
      if (thisCandidateIndex >= 0 && od == recDate && i > thisCandidateIndex) {
        continue;
      }
      // 积分小数结转：可跨月，取时间最后一笔前序
      if (od.compareTo(fracDate) >= 0 && (od != fracDate || i > fracIndex)) {
        fracDate = od;
        fracIndex = i;
        fracIn = num.tryParse('${o['rcFracOut']}') ?? 0;
      }
      // 金额零头：只取同月的最后一笔前序；跨月时 carryIn 保持 0（月初清零）
      if (od.startsWith(month) &&
          od.compareTo(carryDate) >= 0 &&
          (od != carryDate || i > carryIndex)) {
        carryDate = od;
        carryIndex = i;
        carryIn = num.tryParse('${o['rcRemainder']}') ?? 0;
      }
    }
    // 内地/澳门回赠：2026 年及之前 2%（每半年首 HK$80,000 封顶，仅限移动支付）；
    // 2027-01-01 起改为「特别奖赏」2.6%：须先在 Reward+ 登记、每历月合资格签账
    // 先满 CNY3,000，超出部分才计 2.6%，每月封顶 $100 奖赏钱（次月重置、不结转）。
    final mainlandRate = rcMainlandRateForDate(date);
    final isMainland2027 = date.year >= 2027;
    final points = computeRcPoints(
      amount: hkd,
      currency: currency,
      categoryKey: catKey,
      yourChoice: '${rc.raw['rcYourChoice'] ?? 'overseas'}',
      travelRate:
          (num.tryParse('${rc.raw['rcTravelGuru'] ?? 0}') ?? 0).toDouble(),
      carryIn: carryIn,
      // 2027 起内地加码走月度门槛 + 月封顶的单独算法，这里不再按比例直算
      mainlandRate: isMainland2027 ? 0 : mainlandRate,
    );
    var channel = '${rec['channel'] ?? ''}';
    // 老数据可能只有渠道标签、没有 channel 字段：先按标签反推，
    // 否则补了 Apple Pay 标签仍会被当成「未填渠道」。
    if (channel.isEmpty && rec['tagIds'] is List) {
      channel =
          channelFromTagIds([for (final e in rec['tagIds'] as List) '$e']);
    }
    num mainlandEligible = 0;
    double mainland = 0;
    if (isMainland2027) {
      // 2027 特别奖赏：须已登记（登记日及之后交易），且只认二维码 / 流动支付；
      // 合资格签账先扣月度 CNY3,000 门槛，超出部分按 2.6% 计分，月封顶 100 分。
      final eligible = rcMainland2027Registered(rc, recDate) &&
              (currency == 'CNY' || currency == 'MOP') &&
              rcMainland2027ChannelOk(channel)
          ? hkd
          : 0;
      mainlandEligible = eligible;
      final usedEligible = _rcMonthPrecedingSum(rc.id, month,
          'rcMainlandEligible', recDate, thisCandidateIndex, thisId);
      final usedPoints = _rcMonthPrecedingSum(rc.id, month, 'rcMainlandPoints',
          recDate, thisCandidateIndex, thisId);
      mainland = rcMainland2027Points(
        eligible: eligible,
        usedEligible: usedEligible,
        usedPoints: usedPoints,
        rate: mainlandRate,
      );
    } else {
      // 内地/澳门加码：仅限二维码 / 移动支付（Apple Pay、银联二维码、微信支付宝）
      final mobilePay = channel == 'applepay' ||
          channel == 'unionpay_qr' ||
          channel == 'wechat_alipay';
      // 未填渠道的历史账单按原口径视为移动支付
      final mobileOk = channel.isEmpty ? true : mobilePay;
      // 半年制推广，每个推广期首 HK$80,000 签账封顶
      mainlandEligible =
          (currency == 'CNY' || currency == 'MOP') && mobileOk ? hkd : 0;
      final half = date.month <= 6 ? 'H1' : 'H2';
      final mainlandCapSpend =
          num.tryParse('${rc.raw['rcMainlandCapSpend'] ?? 80000}') ?? 80000;
      final usedMainlandSpend = _rcHalfSum(rc.id, date.year, half, thisId);
      final remainMainlandSpend = mainlandCapSpend <= 0
          ? hkd
          : math.max(0, mainlandCapSpend - usedMainlandSpend);
      mainland = round2(
          mainlandRate * math.min(mainlandEligible, remainMainlandSpend));
    }

    // 最红自主奖赏：每个历年前 HK$100,000 合资格签账额外 2%（最多 2,000 分），
    // 与内地加码同口径，直接按比例计算，不再按 5X 基础积分取整。
    final yourChoice = '${rc.raw['rcYourChoice'] ?? 'overseas'}';
    final matched =
        yourChoice == 'overseas' ? currency != 'HKD' : yourChoice == catKey;
    final choiceCapSpend =
        num.tryParse('${rc.raw['rcChoiceCapSpend'] ?? 100000}') ?? 100000;
    final usedChoiceSpend = _rcPeriodSum(
        rc.id, '${date.year}', 'rcChoiceEligible', '${rec['id'] ?? ''}');
    final remainChoiceSpend = choiceCapSpend <= 0
        ? hkd
        : math.max(0, choiceCapSpend - usedChoiceSpend);
    final eligibleChoice = matched ? math.min(hkd, remainChoiceSpend) : 0;
    final choice = round2(eligibleChoice * 0.02);
    final diningUsed =
        _rcMonthSum(rc.id, month, 'rcDiningPoints', '${rec['id'] ?? ''}');
    final dining = rcDiningPoints(
      amount: hkd,
      currency: currency,
      categoryKey: catKey,
      monthMainlandSpend: _rcMonthMainlandSpend(
          rc.id,
          month,
          '${rec['id'] ?? ''}',
          (currency == 'CNY' || currency == 'MOP') ? hkd : 0),
      usedPoints: diningUsed,
      capPoints: (num.tryParse('${rc.raw['rcDiningCap'] ?? 80}') ?? 80),
      minSpend: (num.tryParse('${rc.raw['rcDiningMin'] ?? 1200}') ?? 1200),
      endDate: '${rc.raw['rcDiningEnd'] ?? '2027-12-31'}',
      date: '${rec['date'] ?? ''}'.length >= 10
          ? '${rec['date']}'.substring(0, 10)
          : '',
    );
    // 本笔「精确积分」= 各项按费率算到分 + 上一笔结转的小数零头。
    // 入账只认整数：向下取整入账，剩下的 0.x 分继续结转到下一笔，
    // 这样既不会每笔各自舍尾丢分，也不会出现「到账 215.6 分」这种小数余额。
    final totalExact = round2(
        points.base + choice + mainland + points.travel + dining + fracIn);
    final total = totalExact;
    final postPoints = (totalExact + 1e-9).floorToDouble();
    final fracOut = round2(totalExact - postPoints);
    // 余数为「截至本笔的月内累计余数」：上月或月初 carryIn=0，
    // 之后每笔把上笔余数接上，凑满 250 的部分转成 1 分，剩下继续结转。
    final remainder = round2(carryIn + hkd - points.base * 250);
    if (total <= 0 && remainder <= 0) return;
    rec['rcAccountId'] = rc.id;
    rec['rcSpendAmount'] = amount;
    rec['rcPoints'] = total;
    rec['rcPostPoints'] = postPoints;
    rec['rcFracIn'] = round2(fracIn);
    rec['rcFracOut'] = fracOut;
    rec['rcBasePoints'] = points.base;
    rec['rcChoicePoints'] = choice;
    rec['rcChoiceEligible'] = matched ? hkd : 0;
    // 本笔实际适用的基础档位：0.4 / 2.4 / 4.4（2027 内地 5.0）；餐饮 3% 另计
    rec['rcRate'] =
        0.4 + (choice > 0 ? 2.0 : 0) + (mainland > 0 ? mainlandRate * 100 : 0);
    rec['rcMainlandPoints'] = mainland;
    rec['rcMainlandEligible'] = mainlandEligible;
    rec['rcTravelPoints'] = points.travel;
    rec['rcDiningPoints'] = dining;
    rec['rcRemainder'] = remainder;
    // 本笔继承的月内零头，以及靠它多凑出来的基础分，
    // 供界面说明「这比分里有几分是靠之前零头凑出来的」。
    rec['rcCarryIn'] = round2(carryIn);
    rec['rcCarryBonus'] = round2(points.base - (hkd / 250).floor());
    // 人民币与港币的奖赏钱分属不同 RC 子账户
    rec['rcSubCurrency'] = dstCurrency;
    // 不设自动到账日期：汇丰按整数计算，零头要等下一笔凑整，
    // 因此积分到账一律由用户手动确认（延迟到账 → 待到账里点到账）。
    rec.remove('rcPostDate');
    // 0 分（只有零头结转）的记录不进待到账列表，仅用于携带余数
    if (total > 0) {
      rec['rcStatus'] = 'pending';
      // 总分变了，已到账也要跟着走：整数化 + 不超上限 + 非手动改过的
      // 自动对齐到「精确积分向下取整」，零头留给下一笔。
      _alignRcArrived(rec, following: followArrived);
    }
  }

  /// 同一 RC 账户、某半年内已累计的内地/澳门合资格签账
  ///
  /// 走索引按 RC 账户取候选集，不再扫全量账单。积分重算时每笔账单都要
  /// 调这几个汇总函数，原实现会让整条链路退化成 O(n²)。
  num _rcHalfSum(String rcId, int year, String half, String exceptId) {
    num sum = 0;
    for (final r in index.rcAccountRecords(rcId)) {
      final raw = r.raw;
      if ('${raw['id'] ?? ''}' == exceptId) continue;
      final d = '${raw['date'] ?? ''}';
      if (!d.startsWith('$year-')) continue;
      final m = int.tryParse(d.length >= 7 ? d.substring(5, 7) : '') ?? 0;
      if ((m <= 6 ? 'H1' : 'H2') != half) continue;
      sum += num.tryParse('${raw['rcMainlandEligible'] ?? 0}') ?? 0;
    }
    return sum;
  }

  /// 同一 RC 账户、某日期前缀（年 / 月）内某字段的累计值
  num _rcPeriodSum(String rcId, String prefix, String field, String exceptId) {
    num sum = 0;
    for (final r in index.rcAccountRecords(rcId)) {
      final raw = r.raw;
      if ('${raw['id'] ?? ''}' == exceptId) continue;
      if (!'${raw['date'] ?? ''}'.startsWith(prefix)) continue;
      sum += num.tryParse('${raw[field] ?? 0}') ?? 0;
    }
    return sum;
  }

  /// 同一 RC 账户、同一月份已累计的某档积分（用于月度上限）
  num _rcMonthSum(String rcId, String month, String field, String exceptId) {
    num sum = 0;
    for (final r in index.rcAccountRecords(rcId)) {
      final raw = r.raw;
      if ('${raw['id'] ?? ''}' == exceptId) continue;
      if (!'${raw['date'] ?? ''}'.startsWith(month)) continue;
      sum += num.tryParse('${raw[field] ?? 0}') ?? 0;
    }
    return sum;
  }

  /// 同一 RC 账户、同一月份内「排在本笔之前」的某字段累计。
  /// 2027 特别奖赏按交易先后逐笔占用月门槛与月上限，不能把同月后序记录也算进来，
  /// 否则每笔都会重复扣门槛 / 重复用额度。
  num _rcMonthPrecedingSum(String rcId, String month, String field,
      String recDate, int thisCandidateIndex, String exceptId) {
    num sum = 0;
    final list = index.rcAccountRecords(rcId);
    for (var i = 0; i < list.length; i++) {
      final raw = list[i].raw;
      if ('${raw['id'] ?? ''}' == exceptId) continue;
      final d = '${raw['date'] ?? ''}';
      if (!d.startsWith(month)) continue;
      if (d.compareTo(recDate) > 0) continue;
      if (thisCandidateIndex >= 0 && d == recDate && i > thisCandidateIndex) {
        continue;
      }
      sum += num.tryParse('${raw[field] ?? 0}') ?? 0;
    }
    return sum;
  }

  /// 当月中国内地累计签账（港币等值，人民币 1:1）
  num _rcMonthMainlandSpend(
      String rcId, String month, String exceptId, num current) {
    var sum = current;
    for (final r in index.rcAccountRecords(rcId)) {
      final raw = r.raw;
      if ('${raw['id'] ?? ''}' == exceptId) continue;
      if (!'${raw['date'] ?? ''}'.startsWith(month)) continue;
      if ('${raw['currency'] ?? ''}' != 'CNY') continue;
      sum += num.tryParse('${raw['amount'] ?? 0}') ?? 0;
    }
    return sum;
  }

  /// 追加一条 RC 积分到账明细（时间 + 分数），便于在原账单详情核对流水
  void _appendRcPostLog(Map<String, dynamic> raw, num points) {
    final logs = (raw['rcPostLogs'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e.cast<String, dynamic>()))
        .toList();
    logs.add({'at': isoNow(), 'points': round2(points)});
    raw['rcPostLogs'] = logs;
  }

  /// 核销历史「手动到账 + 自动到账」重复入账的积分。
  /// 旧版把全额 rcPoints 加进余额并覆盖 rcArrivedPoints，若已手动分批到账
  /// 就会重复入账（明细合计 > rcArrivedPoints）。
  /// 判定：明细合计 - rcArrivedPoints > 0 即多入账，扣回差额并把明细
  /// 合计校正到 rcArrivedPoints，保持幂等。返回是否发生修正。
  bool _repairDuplicateRcArrival(Map<String, dynamic> raw) {
    if ('${raw['rcStatus'] ?? ''}' != 'posted') return false;
    final accId = '${raw['rcAccountId'] ?? ''}';
    if (accId.isEmpty || account(accId) == null) return false;
    final arrived = round2(num.tryParse('${raw['rcArrivedPoints'] ?? 0}') ?? 0);
    if (arrived <= 0) return false;
    final logs = (raw['rcPostLogs'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e.cast<String, dynamic>()))
        .toList();
    if (logs.isEmpty) return false;
    // 只统计正向到账明细（更正 +/- 也计入，它们是真实加过/减过余额的）
    num logSum = 0;
    for (final l in logs) {
      logSum += num.tryParse('${l['points'] ?? 0}') ?? 0;
    }
    logSum = round2(logSum);
    final over = round2(logSum - arrived);
    if (over <= 0.005) return false; // 守恒，无重复

    // 扣回多入账的积分
    _addRcBalance(accId, -over, '${raw['rcSubCurrency'] ?? 'HKD'}');
    // 追加一条负数「核销」明细，使明细合计重新等于 rcArrivedPoints（可核对、幂等）
    logs.add({
      'at': isoNow(),
      'points': -over,
      'adjust': true,
      'fix': true,
      'to': arrived,
    });
    raw['rcPostLogs'] = logs;
    return true;
  }

  /// 幂等补齐：已入账但缺到账明细的历史账单补一条流水（只补展示用明细，不动余额）。
  /// 用于「到账必须产生记录」——老数据 / 导入数据 / 编辑重算后 rcStatus=posted 却无明细的情况。
  /// 返回本次是否补写。
  bool _ensureRcPostLog(Map<String, dynamic> raw) {
    if ('${raw['rcStatus'] ?? ''}' != 'posted') return false;
    final pts = rcPostablePoints(raw);
    if (pts <= 0) return false;
    final logs = raw['rcPostLogs'];
    if (logs is List && logs.isNotEmpty) return false;
    final arrived = num.tryParse('${raw['rcArrivedPoints'] ?? 0}') ?? 0;
    final posted = '${raw['rcPostedAt'] ?? ''}';
    final postDate = '${raw['rcPostDate'] ?? ''}';
    final at = posted.isNotEmpty
        ? posted
        : (postDate.isNotEmpty ? postDate : '${raw['date'] ?? ''}');
    raw['rcPostLogs'] = [
      {'at': at, 'points': round2(arrived > 0 ? arrived : pts)}
    ];
    return true;
  }

  /// 一笔账单的到账明细合计（含「更正」这类 adjust 流水）。
  num _rcLogSum(Map raw) {
    num sum = 0;
    final logs = raw['rcPostLogs'];
    if (logs is List) {
      for (final l in logs.whereType<Map>()) {
        sum += num.tryParse('${l['points'] ?? 0}') ?? 0;
      }
    }
    return round2(sum);
  }

  /// 抹掉旧版本「精确值入账 + 立即抹零」留下的痕迹：215.6 分后面跟一条
  /// -0.6 的更正，等价于一条 215 分，合并成一条让到账明细能一眼看懂。
  bool _flattenRcLogFractions(Map<String, dynamic> raw) {
    final src = raw['rcPostLogs'];
    if (src is! List || src.length < 2) return false;
    final out = <Map<String, dynamic>>[];
    var changed = false;
    for (var i = 0; i < src.length; i++) {
      final e = src[i];
      if (e is! Map) continue;
      final cur = Map<String, dynamic>.from(e.cast<String, dynamic>());
      final p = num.tryParse('${cur['points'] ?? 0}') ?? 0;
      final frac = round2(p - p.floorToDouble());
      if (p > 0 && frac > 0.005 && i + 1 < src.length) {
        final next = src[i + 1];
        if (next is Map && next['adjust'] == true) {
          final np = num.tryParse('${next['points'] ?? 0}') ?? 0;
          if ((np + frac).abs() <= 0.005) {
            cur['points'] = round2(p - frac);
            cur.remove('to');
            out.add(cur);
            i++; // 连带跳过那条只用来抹零的更正
            changed = true;
            continue;
          }
        }
      }
      out.add(cur);
    }
    if (!changed) return false;
    raw['rcPostLogs'] = out;
    return true;
  }

  /// 把累计已到账积分收敛到合法状态（幂等）。本笔最多到账 [rcPostablePoints]
  /// （精确积分向下取整，小数结转下笔）。到账额须满足：
  /// 1. 整数分，不出现 215.6 这种半截分；
  /// 2. 不超可入账上限，超出退回积分账户；
  /// 3. 用户未手改的账单，到账随上限自动对齐，避免界面停在旧快照；
  /// 4. 到账明细合计 == rcArrivedPoints，差额写一条
  ///    adjust「更正」流水，可核对、可重放）。
  bool _alignRcArrived(Map<String, dynamic> raw, {bool following = false}) {
    if (raw['rcCreditRecord'] == true) return false;
    final accId = '${raw['rcAccountId'] ?? ''}';
    if (accId.isEmpty || account(accId) == null) return false;
    if (raw['rcPoints'] == null) return false;
    // 先看痕迹再合并：合并会把「小数分」这个信号抹掉
    final legacyFractional =
        (raw['rcPostLogs'] as List? ?? const []).whereType<Map>().any((l) {
      final p = num.tryParse('${l['points'] ?? 0}') ?? 0;
      return (p - p.roundToDouble()).abs() > 0.005 || l['fix'] == true;
    });
    final flattened = _flattenRcLogFractions(raw);
    final cap = rcPostablePoints(raw);
    final cur = round2(num.tryParse('${raw['rcArrivedPoints'] ?? 0}') ?? 0);
    final logSum = _rcLogSum(raw);
    // 0 分记录只用来携带金额零头，不参与待到账列表，也不必写状态
    if (cap <= 0.005 && cur <= 0.005 && logSum <= 0.005) return false;
    // 什么时候允许把到账额改成「可入账」：
    // · 用户手动改过的（rcArrivedAuto == false）：完全不碰，平台给多少就是多少；
    // · 已到账的历史账单：不改写历史；
    // · 刚被编辑/重算过的（following）：总分变了，到账必须跟着走；
    // · 其余待到账账单：只在明细里留着「旧版把精确值原样入账」的痕迹时才修正
    //   （小数分或被抹零的 fix 明细），避免把用户手工核对过的数字冲掉。
    final manual = raw['rcArrivedAuto'] == false;
    final wasPosted = '${raw['rcStatus'] ?? ''}' == 'posted';
    final follow = !manual && !wasPosted && (following || legacyFractional);
    final credited = cur > 0.005 || logSum > 0.005;
    var next = 0.0;
    if (credited) {
      next = follow ? cap : cur;
    }
    if (next < 0) next = 0;
    var changed = flattened;
    if (num.tryParse('${raw['rcPostPoints'] ?? -1}') != cap) {
      raw['rcPostPoints'] = cap;
      changed = true;
    }
    // 明细是真正加过余额的凭证，先按明细把余额与到账额对齐
    final diff = round2(next - logSum);
    if (diff.abs() > 0.005) {
      final logs = (raw['rcPostLogs'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e.cast<String, dynamic>()))
          .toList();
      logs.add({'at': isoNow(), 'points': diff, 'adjust': true, 'to': next});
      raw['rcPostLogs'] = logs;
      _addRcBalance(accId, diff, '${raw['rcSubCurrency'] ?? 'HKD'}');
      changed = true;
    }
    if ((cur - next).abs() > 0.005) {
      if (next <= 0.005) {
        raw.remove('rcArrivedPoints');
      } else {
        raw['rcArrivedPoints'] = next;
      }
      changed = true;
    }
    final posted = next > 0.005 && cap > 0 && next + 0.005 >= cap;
    if (posted) {
      if (raw['rcStatus'] != 'posted') {
        raw['rcStatus'] = 'posted';
        changed = true;
      }
      if ('${raw['rcPostedAt'] ?? ''}'.isEmpty) {
        raw['rcPostedAt'] = isoNow();
        changed = true;
      }
    } else if (raw['rcStatus'] != 'pending' || raw['rcPostedAt'] != null) {
      raw['rcStatus'] = 'pending';
      raw.remove('rcPostedAt');
      changed = true;
    }
    return changed;
  }

  void _addRcBalance(String accountId, num delta, [String currency = 'HKD']) {
    final acc = account(accountId);
    if (acc == null || delta == 0) return;
    final subs = accSubs(acc);
    if (subs.isEmpty) {
      acc.raw['balance'] = round2(acc.balance + delta);
      return;
    }
    final code = currency == 'CNY' ? 'CNY' : 'HKD';
    var idx = subs.indexWhere((s) => s.code == code);
    if (idx < 0) {
      subs.add(CurrencySub({'code': code, 'balance': 0}));
      idx = subs.length - 1;
    }
    subs[idx].balance = round2(subs[idx].balance + delta);
    _syncAcc(acc, subs);
  }

  /// 积分账户「应有余额」：真正影响余额的流水（期初 / 余额调整 / 手工收支）
  /// 加上用户确认过的到账积分。RC 积分入账账单只是展示记录，不重复计入。
  Map<String, num> rcExpectedBalance(Account acc) {
    final expected = <String, num>{};
    void add(String code, num v) =>
        expected[code] = round2((expected[code] ?? 0) + v);
    for (final r in records) {
      final raw = r.raw;
      if ('${raw['accountId'] ?? ''}' != acc.id) continue;
      if (raw['noBalance'] == true || raw['rcCreditRecord'] == true) continue;
      final cur = '${raw['currency'] ?? acc.currency}';
      final amt = num.tryParse('${raw['amount'] ?? 0}') ?? 0;
      final type = '${raw['type'] ?? ''}';
      if (type == 'expense') {
        add(cur, -amt);
      } else if (type == 'income') {
        add(cur, amt);
      } else if (type == 'transfer') {
        add(cur, -amt);
        if ('${raw['toAccountId'] ?? ''}' == acc.id) {
          add('${raw['toCurrency'] ?? cur}',
              num.tryParse('${raw['toAmount'] ?? amt}') ?? amt);
        }
      }
    }
    for (final r in records) {
      final raw = r.raw;
      if ('${raw['rcAccountId'] ?? ''}' != acc.id) continue;
      final pts = rcPostablePoints(raw);
      final arrived = num.tryParse('${raw['rcArrivedPoints'] ?? 0}') ?? 0;
      final posted = '${raw['rcStatus'] ?? ''}' == 'posted';
      final credited = posted ? (arrived > 0 ? arrived : pts) : arrived;
      if (credited > 0) {
        add('${raw['rcSubCurrency'] ?? 'HKD'}', credited);
      }
    }
    return expected;
  }

  /// 余额与积分记录相差多少（按主币种合计），用于账户详情提示与一键校正。
  num rcBalanceGap(Account acc) {
    if (acc.type != 'rc') return 0;
    final code = accMain(acc);
    final expected = rcExpectedBalance(acc);
    final want = expected.entries
        .fold<double>(0, (t, e) => t + accConvert(acc, e.value, e.key, code));
    return round2(want - accTotalIn(acc, code));
  }

  /// 启动 / 恢复数据后自动校准所有积分账户。
  /// 只处理「有积分账单可核对」的账户，避免把历史遗留、没有账单的积分清零。
  int reconcileAllRcBalances() {
    var fixed = 0;
    for (final acc in state.accounts.where((a) => a.type == 'rc').toList()) {
      final hasBills =
          records.any((r) => '${r.raw['rcAccountId'] ?? ''}' == acc.id);
      if (!hasBills) continue;
      if (reconcileRcBalance(acc)) fixed++;
    }
    return fixed;
  }

  /// 按积分记录校正余额。只把「存储的余额」改回记录能解释的数值，
  /// 不额外生成流水——虚高来自历史上没有对应流水的加分，
  /// 补一条负数流水反而会让账实继续对不上。
  bool reconcileRcBalance(Account acc) {
    if (acc.type != 'rc') return false;
    final expected = rcExpectedBalance(acc);
    var fixed = false;
    final codes = <String>{
      ...accSubs(acc).map((s) => s.code),
      ...expected.keys,
    };
    for (final code in codes) {
      var actual = 0.0;
      for (final s in accSubs(acc)) {
        if (s.code == code) actual += s.balance;
      }
      final want = round2(expected[code] ?? 0);
      final diff = round2(want - actual);
      if (diff.abs() < 0.01) continue;
      _addRcBalance(acc.id, diff, code);
      fixed = true;
    }
    return fixed;
  }

  /// 编辑账单后重算积分。到账额由 [_alignRcArrived] 统一收敛：
  /// 整数化 + 不超「精确积分向下取整」+ 非手动改过的自动跟随总分。
  /// 差额会写一条 adjust「更正」明细，所以余额、明细、到账额三者始终守恒，
  /// 不会出现「余额比到账记录多一截」的虚高。
  void _updateRcPoints(Map<String, dynamic> next, Map old) {
    final oldAcc = '${old['rcAccountId'] ?? ''}';
    final oldCcy = '${old['rcSubCurrency'] ?? 'HKD'}';
    final oldPts = num.tryParse('${old['rcPoints'] ?? 0}') ?? 0;
    final wasPosted = '${old['rcStatus'] ?? ''}' == 'posted';
    // 余额里真实加过的积分以「到账明细」为准，旧数据可能只有 rcArrivedPoints
    final oldLogSum = _rcLogSum(old);
    final oldArrivedRaw = num.tryParse('${old['rcArrivedPoints'] ?? 0}') ?? 0;
    final oldCredit = round2(oldLogSum.abs() > 0.005
        ? oldLogSum
        : (oldArrivedRaw > 0 ? oldArrivedRaw : (wasPosted ? oldPts : 0)));

    _applyRcPoints(next, account('${next['accountId'] ?? ''}'),
        followArrived: true);
    final newAcc = '${next['rcAccountId'] ?? ''}';

    if (oldAcc.isNotEmpty && oldAcc != newAcc) {
      // 换卡 / 换币种子账户：已经到账的积分不能搬到另一个积分账户。
      // 先撤回刚才对齐进新账户的部分，再退回旧账户的到账额，新账户从头起算。
      if (newAcc.isNotEmpty) {
        final aligned = _rcLogSum(next);
        if (aligned.abs() > 0.005) {
          _addRcBalance(newAcc, -aligned, '${next['rcSubCurrency'] ?? 'HKD'}');
        }
      }
      if (oldCredit.abs() > 0.005) {
        _addRcBalance(oldAcc, -oldCredit, oldCcy);
      }
      next.remove('rcArrivedPoints');
      next.remove('rcPostLogs');
      next.remove('rcArrivedAuto');
      next.remove('rcPostedAt');
      if (newAcc.isEmpty) {
        next.remove('rcStatus');
      } else {
        next['rcStatus'] = 'pending';
      }
    }
    _syncRcCreditRecord(next);
    markRecordsChanged();
  }

  /// 到期把待入账积分转入 Reward+ 余额，返回本次入账笔数。
  int postPendingRcPoints({DateTime? at}) {
    final now = at ?? DateTime.now();
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    final today = '${now.year}-$m-$d';
    var posted = 0;
    final batch =
        RcCreditBatchIndex(state.raw['records'] as List? ?? <dynamic>[]);
    for (final r in records) {
      final raw = r.raw;
      if ('${raw['rcStatus'] ?? ''}' != 'pending') continue;
      // 没有到账日期的记录一律不自动入账：汇丰积分改为手动点到账
      final postDate = '${raw['rcPostDate'] ?? ''}';
      if (postDate.isEmpty) continue;
      if (postDate.compareTo(today) > 0) continue;
      final accId = '${raw['rcAccountId'] ?? ''}';
      final total = rcPostablePoints(raw);
      // 只入账「剩余未到账」部分：手动分批到账已加过的部分不能再加。
      // 旧实现直接加全额 pts 并覆盖 rcArrivedPoints，导致手动+自动重复入账。
      final already =
          round2(num.tryParse('${raw['rcArrivedPoints'] ?? 0}') ?? 0);
      final remain = round2(total - already);
      if (accId.isEmpty || remain <= 0.005) continue;
      _addRcBalance(accId, remain, '${raw['rcSubCurrency'] ?? 'HKD'}');
      _appendRcPostLog(raw, remain);
      final arrived = round2(already + remain);
      raw['rcArrivedPoints'] = arrived;
      // 全部到账后才标记 posted，并写入到账时间
      if (round2(total - arrived) <= 0.005) {
        raw['rcStatus'] = 'posted';
        raw['rcPostedAt'] = isoNow();
      }
      _syncRcCreditRecord(raw, batch: batch);
      posted += 1;
    }
    batch.flush();
    if (posted > 0) markRecordsChanged();
    return posted;
  }

  /// 为信用卡消费生成 / 更新「RC 积分入账」展示账单（挂到积分账户）。
  /// 余额已由 [_addRcBalance] 加过，这条只展示，必须 noBalance；
  /// 不计收支 / 预算；[rcCreditOf] 指向原消费单（不用 linkId 以免触发退款回退）；
  /// 幂等：同一原单只一条，分批到账 / 改积分时更新金额。
  /// 返回是否发生新增或金额变化。
  bool _syncRcCreditRecord(Map<String, dynamic> src,
      {RcCreditBatchIndex? batch}) {
    // 这条本身就是展示记录，不能再递归处理
    if (src['rcCreditRecord'] == true) return false;
    final srcId = '${src['id'] ?? ''}';
    if (srcId.isEmpty) return false;
    final rcId = '${src['rcAccountId'] ?? ''}';
    final expected = rcPostablePoints(src);
    final exact = round2(num.tryParse('${src['rcPoints'] ?? 0}') ?? 0);
    final arrived = round2(num.tryParse('${src['rcArrivedPoints'] ?? 0}') ?? 0);
    // 展示账单的唯一职责：在 Reward+ 流水里显示「已经到账」的积分。
    // 只要登记过入账（哪怕只入了一部分），就以「RC 积分入账」显示累计到账金额；
    // 完全没到账时才作为「RC 预计积分」保留但隐藏，改从总览「预计到账」格子查看。
    // 不能用 rcStatus=='posted' 判断可见性——部分到账仍是 pending，那样外面会空白。
    // 已到账额统一走 rcSettledPoints，与积分总览「已到账」格子共用同一口径，
    // 避免老数据（posted 无 rcArrivedPoints、明细不全）两处数字对不上。
    final effectiveArrived = rcSettledPoints(src);
    final hasArrived = effectiveArrived > 0;
    final shown = hasArrived ? effectiveArrived : exact;
    if (rcId.isEmpty || account(rcId) == null || shown <= 0) {
      if (batch != null) return batch.remove(srcId);
      return _removeRcCreditRecordBool(srcId);
    }

    final list = batch?.list ??
        (state.raw['records'] as List? ?? (state.raw['records'] = <dynamic>[]));
    Map<String, dynamic>? target;
    if (batch != null) {
      target = batch.target(srcId);
    } else {
      for (var i = 0; i < list.length; i++) {
        final e = list[i];
        if (e is Map && '${e['rcCreditOf'] ?? ''}' == srcId) {
          target = e.cast<String, dynamic>();
          break;
        }
      }
    }

    // 到账时间优先用 rcPostedAt，否则取最后一条到账明细时间，再回退原单日期
    var at = '${src['rcPostedAt'] ?? ''}';
    if (at.isEmpty) {
      final logs = src['rcPostLogs'];
      if (logs is List && logs.isNotEmpty) {
        at = '${(logs.last as Map)['at'] ?? ''}';
      }
    }
    if (at.isEmpty) at = '${src['date'] ?? isoNow()}';
    final currency = '${src['rcSubCurrency'] ?? 'HKD'}';
    final ledger = '${src['ledger'] ?? state.ledger}';
    final note = hasArrived ? 'RC 积分入账' : 'RC 预计积分';

    final base = <String, dynamic>{
      'type': 'income',
      'amount': round2(shown),
      'currency': currency,
      'catId': 'rc',
      'accountId': rcId,
      'toAccountId': null,
      'note': note,
      'date': at,
      'photo': null,
      'fee': 0.0,
      'discount': 0,
      'tagIds': <String>[],
      'ledger': ledger,
      'excludeFromStats': true,
      'excludeFromBudget': true,
      'noBalance': true,
      'rcCreditRecord': true,
      'rcCreditOf': srcId,
      'rcPendingRecord': !hasArrived,
      'rcExpectedPoints': expected,
      'rcArrivedShown': arrived,
    };

    if (target == null) {
      final created = <String, dynamic>{
        'id': _uid(),
        ...base,
      };
      if (batch != null) {
        batch.add(srcId, created);
      } else {
        list.add(created);
      }
      return true;
    }
    var changed = false;
    void put(String key, Object? value) {
      if (target![key] == value) return;
      target[key] = value;
      changed = true;
    }

    put('type', base['type']);
    put('amount', base['amount']);
    put('currency', base['currency']);
    put('catId', base['catId']);
    put('accountId', base['accountId']);
    put('note', base['note']);
    put('date', base['date']);
    put('excludeFromStats', true);
    put('excludeFromBudget', true);
    put('noBalance', true);
    put('rcPendingRecord', !hasArrived);
    put('rcExpectedPoints', expected);
    put('rcArrivedShown', arrived);
    return changed;
  }

  bool _removeRcCreditRecordBool(String srcId) {
    if (srcId.isEmpty) return false;
    final list = state.raw['records'] as List? ?? const [];
    var changed = false;
    for (var i = list.length - 1; i >= 0; i--) {
      final e = list[i];
      if (e is Map && '${e['rcCreditOf'] ?? ''}' == srcId) {
        list.removeAt(i);
        changed = true;
      }
    }
    return changed;
  }

  /// 手动把某笔待入账积分提前入账（可只入账部分积分）
  bool postRcPointsNow(String id, {num? points}) {
    for (final r in records) {
      final raw = r.raw;
      if ('${raw['id'] ?? ''}' != id) continue;
      if ('${raw['rcStatus'] ?? ''}' != 'pending') return false;
      final accId = '${raw['rcAccountId'] ?? ''}';
      final total = rcPostablePoints(raw);
      final arrived = num.tryParse('${raw['rcArrivedPoints'] ?? 0}') ?? 0;
      final remain = round2(total - arrived);
      if (accId.isEmpty || remain <= 0) return false;
      var take = points == null ? remain : rcIntegralPoints(points);
      if (take <= 0) return false;
      if (take > remain) take = remain;
      _addRcBalance(accId, take, '${raw['rcSubCurrency'] ?? 'HKD'}');
      _appendRcPostLog(raw, take);
      final next = round2(arrived + take);
      raw['rcArrivedPoints'] = next;
      if (round2(total - next) <= 0.005) {
        raw['rcStatus'] = 'posted';
        raw['rcPostedAt'] = isoNow();
        // 整笔一次性入满是常规到账：之后重算总分时到账额应自动跟随
        raw.remove('rcArrivedAuto');
      } else {
        // 只入了一部分属于人工分批到账，此后不再自动改写这个数字
        raw['rcArrivedAuto'] = false;
      }
      _syncRcCreditRecord(raw);
      markRecordsChanged();
      return true;
    }
    return false;
  }

  /// 手动更正 RC 积分的「累计已到账数量」（用户核对平台后操作）。
  /// 改少退回 pending、改到全额标记已入账、改 0 清空明细并删展示账单。
  /// 只动积分与 Reward+ 账户余额，不动订单本金 / 分类 / 账户。
  /// [newPoints] 为更正后的累计已到账积分；差额同步增减积分账户余额，
  /// 并追加一条 adjust 明细（可为负），保证
  /// rcPostLogs 合计 == rcArrivedPoints。返回是否修改成功。
  bool setRcArrivedPoints(String id, num newPoints) {
    if (newPoints < 0) return false;
    for (final r in records) {
      final raw = r.raw;
      if ('${raw['id'] ?? ''}' != id) continue;
      if (raw['rcCreditRecord'] == true) continue;
      final accId = '${raw['rcAccountId'] ?? ''}';
      // 可入账上限取「精确积分向下取整」：小数零头不落账，结转到下一笔
      final total = rcPostablePoints(raw);
      if (accId.isEmpty || total <= 0 || account(accId) == null) return false;
      // 人工核对平台后的更正原样保留：平台按自己口径给的数可能不是整数，
      // 也可能比 App 预估的多（例如多算了一档推广），一律照用户填的记。
      final target = round2(newPoints);
      final logs = (raw['rcPostLogs'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e.cast<String, dynamic>()))
          .toList();
      // 明细是真正加过余额的凭证：差额按「目标 - 明细合计」补，
      // 这样到账额、明细、余额三者永远守恒，旧数据里的小数分也会被抹平。
      final logSum = _rcLogSum(raw);
      raw['rcPostPoints'] = total;
      // 人工改过就不再自动跟随总分变化
      raw['rcArrivedAuto'] = false;
      if (target <= 0.005) {
        // 全部退回未到账：按明细合计退回余额，清空明细并撤掉展示账单
        if (logSum.abs() > 0.005) {
          _addRcBalance(accId, -logSum, '${raw['rcSubCurrency'] ?? 'HKD'}');
        }
        raw.remove('rcPostLogs');
        raw.remove('rcArrivedPoints');
        raw['rcStatus'] = 'pending';
        raw.remove('rcPostedAt');
        _syncRcCreditRecord(raw);
        markRecordsChanged();
        return true;
      }
      final diff = round2(target - logSum);
      if (diff.abs() > 0.005) {
        logs.add({
          'at': isoNow(),
          'points': diff,
          'adjust': true,
          'to': target,
        });
        raw['rcPostLogs'] = logs;
        _addRcBalance(accId, diff, '${raw['rcSubCurrency'] ?? 'HKD'}');
      }
      raw['rcArrivedPoints'] = target;
      // 还差一部分：退回待到账；已全部到账：标记已入账
      if (round2(total - target) <= 0.005) {
        raw['rcStatus'] = 'posted';
        raw['rcPostedAt'] = '${raw['rcPostedAt'] ?? isoNow()}';
      } else {
        raw['rcStatus'] = 'pending';
        raw.remove('rcPostedAt');
      }
      _syncRcCreditRecord(raw);
      markRecordsChanged();
      return true;
    }
    return false;
  }
}
