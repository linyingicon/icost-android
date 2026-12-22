/// 数据层核心。Store 类与数据模型在本文件，写操作按业务域拆到同目录的 part 文件：
/// store_helpers（库级工具）/ store_xborder（跨境换汇）/ store_rc（汇丰 RC 积分）
/// store_aa（AA 账单）/ store_arrival（到账与撤销）/ store_migration（数据迁移规范化）
/// store_accounts / store_categories / store_ledgers / store_tags / store_settings
/// store_records（收支 CRUD）/ store_analytics（统计）。
/// part 与主文件共享同一 library，私有成员与各 extension 方法可直接互调。
library;

import 'dart:math' as math;

import 'package:youshu_app/features/credit_cards/domain/entities/cashback.dart';
import 'package:youshu_app/data/models/category_icons.dart'
    show categoryLinearIconFor, autoCategoryIconFor;
import 'package:youshu_app/core/utils/date_keys.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/credit_cards/domain/entities/rc_rewards.dart';
import 'package:youshu_app/features/automation/domain/entities/automation_rule.dart';
import 'package:youshu_app/data/cache/record_index.dart';

part 'store_helpers.dart';
part 'store_xborder.dart';
part 'store_rc.dart';
part 'store_aa.dart';
part 'store_arrival.dart';
part 'store_migration.dart';
part 'store_accounts.dart';
part 'store_categories.dart';
part 'store_ledgers.dart';
part 'store_tags.dart';
part 'store_settings.dart';
part 'store_records.dart';
part 'store_benefits.dart';
part 'store_analytics.dart';
part 'store_credit_bills.dart';
part 'store_automation.dart';
part 'store_finance.dart';

/// 跨境往返配对：一笔香港→内地的回程，对应之前内地→香港的一笔或多笔去程。
/// 用于回答「这次回到的人民币，比当初换港币花的人民币多还是少」。
/// 多次换汇（每笔汇率不同）后再一次性转回时，[outbounds] 汇总所有参与配对的
/// 去程，按各自实际汇率整体计算投入，避免只匹配单笔导致损益失真。
class CrossBorderRoundTrip {
  /// 主去程（最早的一笔）：内地 CNY → 香港 HKD，兼容旧的单笔展示
  final Record outbound;

  /// 参与本次配对的全部去程（含 [outbound]），按日期升序
  final List<Record> outbounds;

  /// 回程：香港 HKD → 内地 CNY
  final Record inbound;

  /// 去程投入的人民币合计（按本次回程港币占比折算，部分回程时小于去程总额）
  final double spentCny;

  /// 本次回程实际到账的人民币
  final double receivedCny;

  /// 参与配对的去程到账港币合计（可换回的港币总量，用于判断 partial）
  final double outHkd;

  /// 本次回程转出的港币
  final double usedHkd;

  /// 实际取用的去程港币（凑够回程用量的部分，用于加权汇率计算）
  final double pickedHkd;

  /// 是否来自已保存的整体汇率快照（没有可匹配去程时复用历史汇率）
  final bool fromSaved;

  /// 快照保存时间（来自已保存汇率时）
  final String? savedAt;

  /// 差额：到账人民币 − 投入人民币（正数=赚，负数=汇率损失）
  double get diff => round2(receivedCny - spentCny);

  /// 差额百分比（相对去程投入）
  double get diffPct => spentCny > 0 ? diff / spentCny * 100 : 0;

  /// 是否只回程了部分港币（按港币金额占比折算投入）
  bool get partial => (outHkd - usedHkd).abs() > 0.01;

  /// 是否由多笔去程整体配对
  bool get multi => outbounds.length > 1;

  /// 去程整体汇率：1 人民币换多少港币（按实际取用部分加权）
  double get outRate => spentCny > 0 ? pickedHkd / spentCny : 0;

  /// 回程汇率：1 港币换多少人民币
  double get backRate => usedHkd > 0 ? receivedCny / usedHkd : 0;

  CrossBorderRoundTrip({
    required this.outbound,
    List<Record>? outbounds,
    required this.inbound,
    required this.spentCny,
    required this.receivedCny,
    required this.outHkd,
    required this.usedHkd,
    double? pickedHkd,
    this.fromSaved = false,
    this.savedAt,
  })  : outbounds = outbounds ?? const [],
        pickedHkd = pickedHkd ?? outHkd;
}

/// 多币种净资产明细：某币种下的账户余额合计与折合本位币金额。
class CurrencyNetPosition {
  final String code;
  final double balance; // 该币种原始余额合计
  final double baseValue; // 折合本位币金额
  final int accountCount;

  const CurrencyNetPosition({
    required this.code,
    required this.balance,
    required this.baseValue,
    required this.accountCount,
  });
}

/// 换汇盈亏总账：把所有香港→内地回程的往返损益聚合在一起。
class CrossBorderPnlLedger {
  /// 每笔回程对应的往返，按回程日期倒序
  final List<CrossBorderRoundTrip> trips;

  /// 累计投入人民币
  final double spentCny;

  /// 累计到账人民币
  final double receivedCny;

  /// 累计转回港币
  final double usedHkd;

  const CrossBorderPnlLedger({
    required this.trips,
    required this.spentCny,
    required this.receivedCny,
    required this.usedHkd,
  });

  /// 累计盈亏：到账 − 投入（正数=汇率上赚，负数=亏）
  double get diff => round2(receivedCny - spentCny);

  /// 累计盈亏百分比（相对总投入）
  double get diffPct => spentCny > 0 ? diff / spentCny * 100 : 0;

  bool get isEmpty => trips.isEmpty;
}

class CreditUsage {
  final Account account;
  final List<Account> members;
  final String? group;
  final String cur;
  final num limitNative;
  final num usedNative;
  final num limit;
  final num used;
  final num available;
  final num ratio;
  final bool multi;

  CreditUsage({
    required this.account,
    required this.members,
    this.group,
    required this.cur,
    required this.limitNative,
    required this.usedNative,
    required this.limit,
    required this.used,
    required this.available,
    required this.ratio,
    required this.multi,
  });
}

/// 信用卡账期：按账单日 / 还款日切分本期与未出账。
class CreditStatement {
  /// 外币卡按币种分别计算
  final String currency;

  /// 本期账期起止（含首尾）
  final DateTime periodStart;
  final DateTime periodEnd;

  /// 出账日与还款日
  final DateTime statementDate;
  final DateTime? dueDate;

  /// 本期应还：账单日前的欠款，扣掉账单日后的还款 / 退款
  final double amount;

  /// 未出账：账单日后的新增消费，下一期才需要还
  final double unbilled;

  /// 当前总欠款
  final double totalDebt;

  CreditStatement({
    required this.currency,
    required this.periodStart,
    required this.periodEnd,
    required this.statementDate,
    required this.dueDate,
    required this.amount,
    required this.unbilled,
    required this.totalDebt,
  });
}

class Summary {
  final double expense;
  final double income;
  final double transfer;
  final double balance;

  Summary(
      {required this.expense,
      required this.income,
      required this.transfer,
      required this.balance});

  @override
  String toString() =>
      'expense=$expense income=$income transfer=$transfer balance=$balance';
}

class AccountTotals {
  final double assets;
  final double debts;
  final double net;

  AccountTotals({required this.assets, required this.debts, required this.net});
}

/// 数据体检问题（对齐 Web healthCheck 的 issue 对象）
class HealthIssue {
  final String key;
  final String label;
  final String level;

  HealthIssue({required this.key, required this.label, required this.level});
}

/// 月度 / 年度回顾数据（对齐 Web reviewData）
class ReviewData {
  final List<Record> recs;
  final Summary sum;
  final List<({Category? cat, double value})> top;
  final List<({Account acc, double value})> accChanges;
  final Record? biggest;

  ReviewData({
    required this.recs,
    required this.sum,
    required this.top,
    required this.accChanges,
    required this.biggest,
  });
}

/// 月度洞察：分类环比异常、大额单笔、收支为负
class ReviewInsight {
  final String key;
  final String title;
  final String detail;
  final double amount;
  final bool warn;

  ReviewInsight({
    required this.key,
    required this.title,
    required this.detail,
    required this.amount,
    this.warn = false,
  });
}

/// 与 js/data.js 中 Store 的口径一一对应。
/// 设计原则：所有计算入口都写明对应的 JS 方法名，便于两端逐项对照。
class Store {
  IcostState state;

  Store(this.state);

  // ---- 记录索引缓存 ----
  //
  // `records` 每次访问都会把 raw list 重新映射成 List<Record>，
  // 一次全量对象重建。一个页面里会反复访问几十次（列表、统计、图表、
  // 余额核对），账单上千条时是主要的卡顿来源。
  //
  // 这里按 raw list 的内容签名缓存索引：长度或列表身份变化即自动重建，
  // 不依赖调用方手动失效，也不会读到脏数据。
  RecordIndex? _indexCache;

  /// 记录结构变更版本号（O(1) 递增）；所有改记录集合/分组字段的写路径
  /// 都调用 [markRecordsChanged] 使索引缓存失效，避免每次访问索引都 O(n)
  /// 全量扫描校验（10 万条账本每次约 17ms）。
  int _recordsRev = 0;
  int get recordsRevision => _recordsRev;

  /// 标记账单数据已变：立即丢弃索引缓存，下次访问按需重建。
  void markRecordsChanged() {
    _recordsRev++;
    _indexCache = null;
  }

  /// 当前账单索引（自动维护缓存）
  RecordIndex get index {
    final raw = state.raw['records'];
    final cached = _indexCache;
    // 快路径 O(1)：账本名一致、raw 列表仍是同一对象且长度未变。
    // 任何记录增删改都会通过写路径显式调用 markRecordsChanged 失效缓存；
    // 切换账本/替换整包状态也会使 ledgerName 或列表身份变化。
    if (cached != null &&
        cached.ledgerName == state.ledger &&
        identical(cached.source, raw) &&
        cached.sourceLength == (raw is List ? raw.length : 0)) {
      return cached;
    }
    final built = RecordIndex.build(raw, state.ledger);
    _indexCache = built;
    return built;
  }

  /// 账单列表（走缓存，避免重复全量重建）
  List<Record> get records => index.records;

  // ---- 基础查询 ----

  String baseCurrency() => state.settings.baseCurrency;

  /// O(1)：走 id 索引（原来每次全量重建 accounts 列表再线性扫描）。
  /// 行渲染里每行都要查一次账户，是列表滑动的热点之一。
  Account? account(String? id) {
    if (id == null || id.isEmpty) return null;
    return state.accountById[id];
  }

  /// O(1)：走 id 索引。找不到时兜底第一个分类（与原线性扫描口径一致）。
  Category? category(String? id) {
    if (id == null) return null;
    final hit = state.categoryById[id];
    if (hit != null) return hit;
    return state.categories.isEmpty ? null : state.categories.first;
  }

  /// O(1)：走 id 索引（原来 searchRecords 每条记录都 where 扫一遍 tags）。
  Tag? tag(String? id) {
    if (id == null || id.isEmpty) return null;
    return state.tagById[id];
  }

  /// 当前账本下的账单（对齐 currentLedgerRecords）
  ///
  /// 走索引直接取账本分组，避免每次都过滤一遍全量账单。
  List<Record> currentLedgerRecords() {
    // 家庭共享账本：未授权成员看不到别人的私人账本（未启用家庭时恒为 true）
    if (householdEnabled && !canAccessLedger(state.ledger)) {
      return const <Record>[];
    }
    return index.ledgerRecords(state.ledger);
  }

  /// 账单实际归属的账本：空值视为当前账本（旧数据 / 自动生成记录可能没写）
  String _recordLedger(Record r) => r.ledger.isEmpty ? state.ledger : r.ledger;

  /// 账本是否已封账（只读）。空名视为当前账本，与 _recordLedger 口径一致。
  /// 封账后该账本账单不可新增 / 修改 / 删除，但切换过去查看仍允许。
  /// 所有写入路径（记账保存、编辑、删除、到期自动生成、到账收入）统一走这里。
  bool ledgerIsClosed(String ledger) {
    final name = ledger.isEmpty ? state.ledger : ledger;
    for (final l in state.ledgers) {
      if (l.name == name) return l.closed;
    }
    return false;
  }

  /// 账户是否归属某个账本：空 = 全部账本；账本名在账本列表里已不存在时也视为
  /// 全部账本，避免清空后恢复旧备份、账户的账本标记失效时到处都看不到账户。
  /// 资产页与记账选择器必须共用这一口径，否则会出现「这里能看到、那里看不到」。
  bool accountInLedger(Account a, String ledger) {
    // 家庭共享：成员的私有账户对其他人不可见（未启用家庭时恒为 true）
    if (householdEnabled && !canAccessAccount(a)) return false;
    if (a.ledgerOf.isEmpty) return true;
    if (a.ledgerOf == ledger) return true;
    final names = {for (final l in state.ledgers) l.name};
    return !names.contains(a.ledgerOf);
  }

  /// 某月账单，按日期倒序（对齐 recordsForMonth）
  List<Record> recordsForMonth(String month) {
    final list =
        currentLedgerRecords().where((r) => r.monthKey == month).toList();
    list.sort((a, b) => a.date.compareTo(b.date) < 0 ? 1 : -1);
    return list;
  }

  // ---- 汇率 ----

  /// 手动值 > 每日自动值 > 内置兜底值（对齐 rateOf）
  double rateOf(String? code) {
    if (code == null || code.isEmpty) return 1;
    final custom = state.settings.rates[code];
    if (custom is num && custom > 0) return custom.toDouble();
    final autoRates = state.settings.autoRates;
    final auto = autoRates == null ? null : autoRates['rates'];
    if (auto is Map && auto[code] is num && (auto[code] as num) > 0) {
      return (auto[code] as num).toDouble();
    }
    return kBuiltinRates[code] ?? 1;
  }

  /// 折合本位币（对齐 toBase）
  double toBase(num amount, String? code) {
    final base = baseCurrency();
    final v = amount.toDouble();
    if (code == null || code.isEmpty || code == base) return v;
    return v * rateOf(code) / rateOf(base);
  }

  /// 币种互换（对齐 convert）。注意返回未取整，与 Web 端一致。
  double convert(num amount, String? fromCode, String? toCode) {
    if (toCode == null || toCode.isEmpty || fromCode == toCode)
      return amount.toDouble();
    final base = toBase(amount, fromCode);
    return base / rateOf(toCode);
  }

  /// 账户的币种余额（对齐 accSubs，老数据兜底为单币种）
  List<CurrencySub> accSubs(Account? a) {
    if (a == null) return const [];
    if (a.subs.isNotEmpty) return a.subs;
    return [
      CurrencySub({
        'code': a.currency.isEmpty ? baseCurrency() : a.currency,
        'balance': a.balance
      })
    ];
  }

  String accMain(Account a) =>
      accSubs(a).isNotEmpty ? accSubs(a).first.code : baseCurrency();

  /// 账户自定汇率优先（对齐 accRate）
  double accRate(Account? a, String? code) {
    if (a != null && code != null) {
      final own = a.rates?[code];
      if (own != null && own > 0) return own.toDouble();
    }
    return rateOf(code);
  }

  double accSubBase(Account a, CurrencySub sub) {
    final base = baseCurrency();
    final v = sub.balance.toDouble();
    if (sub.code == base) return v;
    return v * accRate(a, sub.code) / accRate(a, base);
  }

  /// 账户所有币种折本币合计（对齐 accTotalBase）
  double accTotalBase(Account a) =>
      accSubs(a).fold(0.0, (t, sub) => t + accSubBase(a, sub));

  double accConvert(Account a, num amount, String? from, String? to) {
    final v = amount.toDouble();
    if (to == null || from == null || to.isEmpty || from.isEmpty || from == to)
      return v;
    final base = baseCurrency();
    final inBase = (from == base) ? v : v * accRate(a, from) / accRate(a, base);
    if (to == base) return inBase;
    return inBase / accRate(a, to);
  }

  /// 账户所有币种折到指定币种（默认主币种），对齐 accTotalIn
  double accTotalIn(Account a, [String? code]) {
    final to = (code == null || code.isEmpty) ? accMain(a) : code;
    return accSubs(a).fold(0.0, (t, s) {
      final v = s.balance.toDouble();
      return t + (s.code == to ? v : accConvert(a, v, s.code, to));
    });
  }

  /// 净资产口径（对齐 accountTotals）：跳过隐藏 / 不计净资产 / 积分账户。
  ///
  /// 传入 [ledger] 时只统计该账本可见的账户（资产页必须与它下面列出的
  /// 账户同一口径），不传则维持全局净资产（我的页 / 净资产趋势用）。
  AccountTotals accountTotals({String? ledger}) {
    var assets = 0.0;
    var debts = 0.0;
    for (final a in state.accounts) {
      if (a.hidden || a.includeInNet == false) continue;
      if (a.type == 'rc') continue;
      // 权益账户不在余额里计入：买券成本已从付款账户扣除，余额常为 0。
      // 统一在下面按券包剩余权益成本计入，避免双重计算或与资产页口径不一致。
      if (a.type == 'benefit') continue;
      if (ledger != null && !accountInLedger(a, ledger)) continue;
      final bal = accTotalBase(a);
      if (a.isDebt) {
        if (bal < 0) {
          debts += -bal;
        } else {
          assets += bal;
        }
      } else {
        assets += bal;
      }
    }
    // 权益账户按其下券包的剩余成本计入总资产（随用券减少、归档归零）。
    assets += benefitRemainingCostInTotals(ledger: ledger);
    return AccountTotals(
      assets: round2(assets),
      debts: round2(debts),
      net: round2(assets - debts),
    );
  }

  // ---- 统计口径 ----

  double baseOf(Record? r) {
    if (r == null) return 0;
    return toBase(r.amount, r.currency.isEmpty ? baseCurrency() : r.currency);
  }

  /// 统计口径金额：部分退款按「原金额 - 已退金额」净额计入收支 / 预算 / 分类。
  /// 全额退款的原单由 isStatsNeutral 整笔排除；退款收入也由它排除，
  /// 因此不会出现「支出 1000、退款 300、再加一笔退款收入」的重复。
  double statBaseOf(Record? r) {
    if (r == null) return 0;
    var amount = r.amount;
    if (r.type == 'expense' && !r.refunded) {
      final refunded = r.refundArrivedAmount;
      if (refunded > 0) {
        amount = math.max(0, amount - refunded);
      }
    }
    return toBase(amount, r.currency.isEmpty ? baseCurrency() : r.currency);
  }

  /// 转账手续费单独记为本位币支出（对齐 feeBaseOf）
  double feeBaseOf(Record? r) {
    if (r == null || r.type != 'transfer' || r.feeIncluded) return 0;
    return toBase(r.fee, r.currency.isEmpty ? baseCurrency() : r.currency);
  }

  bool isRefundIncome(Record? r) =>
      r != null &&
      r.type == 'income' &&
      r.catId == 'refund' &&
      r.linkId != null;

  /// 已退款的原单与关联退款收入互相抵消（对齐 isStatsNeutral）
  bool isStatsNeutral(Record? r) =>
      r != null && ((r.type == 'expense' && r.refunded) || isRefundIncome(r));

  /// 未到账账单（延迟到账 / 转账在途）到账前不计收支与预算；
  /// 从属账单（优惠 / 手续费）跟随主单到账状态。
  /// [pendingIds] 为可选的主单 id 预扫描集合：批量过滤时先算一次
  /// `pendingParentIds()` 再传进来，避免每条从属账单都回扫全表（O(n²)）。
  bool isUnarrived(Record? r, {Set<String>? pendingIds}) {
    if (r == null) return false;
    if (r.pendingSettlement || r.pendingTransfer) return true;
    // 到账时一并登记的优惠 / 手续费是已实际发生的收支，立即计入统计，
    // 不随主单仍处的「部分到账」状态被跳过。
    if (r.raw['arrivalExtra'] == true) return false;
    final parentId = r.companionOf;
    if (parentId == null || parentId.isEmpty) return false;
    final ids = pendingIds ?? pendingParentIds();
    return ids.contains(parentId);
  }

  /// 预扫描所有「未到账主单」id，把逐条回扫降到一次 O(n)。
  /// 刻意每次重扫：待到账状态是就地改 map，缓存无法感知状态翻转，
  /// 统计口径必须始终反映最新状态。
  Set<String> pendingParentIds() => index.pendingParentIds;

  /// 收支口径：排除「不计收支」、已抵消退款对、未到账账单
  List<Record> statRecords(List<Record> records) {
    final pendingIds = pendingParentIds();
    return records
        .where((r) =>
            !r.excludeFromStats &&
            !isStatsNeutral(r) &&
            !isUnarrived(r, pendingIds: pendingIds))
        .toList();
  }

  /// 预算口径：额外排除「不计预算」与未到账账单
  List<Record> budgetSpendRecords(List<Record> records) {
    final pendingIds = pendingParentIds();
    return records
        .where((r) =>
            !r.excludeFromStats &&
            !r.excludeFromBudget &&
            !isStatsNeutral(r) &&
            !isUnarrived(r, pendingIds: pendingIds))
        .toList();
  }

  /// 某月「预算已用」唯一口径：账单页、预算管理、我的页、预算提醒共用，
  /// 避免有的地方按原金额、有的地方按净额导致剩余预算对不上。
  double monthBudgetSpend(String month) =>
      summary(budgetSpendRecords(recordsForMonth(month))).expense;

  /// 「按统计口径求和」的唯一入口：等价于 `summary(statRecords(recs))`。
  /// 页面不要再自己拼这两步，避免有的地方漏过滤、有的地方重复过滤。
  Summary summaryOf(Iterable<Record> recs) =>
      summary(statRecords(recs.toList()));

  Summary summary(List<Record> records) {
    var expense = 0.0;
    var income = 0.0;
    var transfer = 0.0;
    for (final r in records) {
      if (isStatsNeutral(r)) continue;
      final base = statBaseOf(r);
      // 优惠一律算收入，绝不抵减支出：支出是支出，收入是收入
      if (r.isDiscount) {
        income += base;
      } else if (r.type == 'expense') {
        expense += base;
      } else if (r.type == 'income') {
        income += base;
      } else {
        transfer += base;
        expense += feeBaseOf(r);
      }
    }
    return Summary(
      expense: round2(expense),
      income: round2(income),
      transfer: round2(transfer),
      balance: round2(income - expense),
    );
  }

  /// 数据体检（对齐 Web healthCheck）：重复 ID / 孤儿账户 / 无效账本 / 转账 / 币种 / 余额
  List<HealthIssue> healthCheck() {
    final issues = <HealthIssue>[];
    final accIds = {for (final a in state.accounts) a.id};
    final ledgerNames = {for (final l in state.ledgers) l.name};
    final ids = <String>{};
    var dup = 0, orphanAcc = 0, badLedger = 0, badTransfer = 0, badCurrency = 0;
    for (final r in records) {
      if (ids.contains(r.id)) {
        dup++;
      } else {
        ids.add(r.id);
      }
      if (r.accountId.isNotEmpty && !accIds.contains(r.accountId)) orphanAcc++;
      if (r.ledger.isNotEmpty && !ledgerNames.contains(r.ledger)) badLedger++;
      if (r.type == 'transfer' &&
          (r.toAccountId == null ||
              r.toAccountId!.isEmpty ||
              !accIds.contains(r.toAccountId) ||
              r.toAccountId == r.accountId)) {
        badTransfer++;
      }
      // 币种按原始字段判空：currency getter 缺省返回 'CNY'，直接用它永远查不出空值
      if ('${r.raw['currency'] ?? ''}'.trim().isEmpty) badCurrency++;
    }
    if (dup > 0)
      issues
          .add(HealthIssue(key: 'dup', label: '$dup 笔记录 ID 重复', level: 'high'));
    if (orphanAcc > 0)
      issues.add(HealthIssue(
          key: 'orphan', label: '$orphanAcc 笔账单的账户已被删除', level: 'high'));
    if (badLedger > 0)
      issues.add(HealthIssue(
          key: 'ledger', label: '$badLedger 笔账单属于不存在的账本', level: 'mid'));
    if (badTransfer > 0)
      issues.add(HealthIssue(
          key: 'transfer', label: '$badTransfer 笔转账缺少有效的转入账户', level: 'high'));
    if (badCurrency > 0)
      issues.add(HealthIssue(
          key: 'currency', label: '$badCurrency 笔旧账单缺少币种', level: 'low'));
    final badBal =
        state.accounts.where((a) => a.balance.isFinite == false).length;
    if (badBal > 0)
      issues.add(HealthIssue(
          key: 'balance', label: '$badBal 个账户余额不是有效数字', level: 'high'));
    if (records.isNotEmpty && state.accounts.isEmpty) {
      issues.add(HealthIssue(key: 'noacc', label: '有账单但没有任何账户', level: 'mid'));
    }
    return issues;
  }

  /// 月度 / 年度回顾数据（对齐 Web reviewData）
  ReviewData reviewData(String mode, String period) {
    final ledger = currentLedgerRecords();
    bool inMonth(Record r) => mode == 'year'
        ? (r.date.length >= 4 ? r.date.substring(0, 4) : '') == period
        : r.monthKey == period;
    final recs = statRecords(ledger.where(inMonth).toList());
    final sum = summary(recs);

    final spendMap = <String, double>{};
    for (final r in recs) {
      if (r.type == 'expense') {
        spendMap[r.catId] = (spendMap[r.catId] ?? 0) + statBaseOf(r);
      }
    }
    final top = spendMap.entries
        .map((e) => (cat: category(e.key), value: e.value))
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final delta = <String, double>{};
    void addD(String? id, double v) {
      if (id == null || id.isEmpty || account(id) == null) return;
      delta[id] = (delta[id] ?? 0) + v;
    }

    for (final r in ledger) {
      if (!inMonth(r)) continue;
      final base = baseOf(r);
      if (r.type == 'income') {
        addD(r.accountId, base);
      } else if (r.type == 'expense') {
        addD(r.accountId, -base);
      } else if (r.type == 'transfer') {
        addD(r.accountId, -base);
        addD(r.toAccountId,
            toBase(r.toAmount ?? base, r.toCurrency ?? r.currency));
      }
    }
    final accChanges = delta.entries
        .map((e) => (acc: account(e.key)!, value: e.value))
        .where((x) => x.value.abs() > 0.004)
        .toList()
      ..sort((a, b) => b.value.abs().compareTo(a.value.abs()));

    final biggest = recs.where((r) => r.type == 'expense').toList()
      ..sort((a, b) => baseOf(b).compareTo(baseOf(a)));
    return ReviewData(
      recs: recs,
      sum: sum,
      top: top,
      accChanges: accChanges,
      biggest: biggest.isEmpty ? null : biggest.first,
    );
  }

  /// 月度洞察：分类环比涨幅 ≥30%、单笔远高于均值、本期收支为负。
  /// 只做相对判断，金额统一折算成本位币，避免受币种影响。
  List<ReviewInsight> reviewInsights(String month) {
    final ledger = currentLedgerRecords();
    final recs = statRecords(ledger.where((r) => r.monthKey == month).toList());
    if (recs.isEmpty) return const [];

    final out = <ReviewInsight>[];
    final sum = summary(recs);
    if (sum.expense > sum.income) {
      out.add(ReviewInsight(
        key: 'deficit',
        title: '本期收支为负',
        detail: sum.income > 0 ? '支出高于收入' : '本期没有收入记录',
        amount: sum.expense - sum.income,
        warn: true,
      ));
    }

    // 分类环比：上月有真实基数（≥200）且涨幅 ≥30%
    final prevKey = _prevMonthKey(month);
    final prev =
        statRecords(ledger.where((r) => r.monthKey == prevKey).toList());
    final curMap = <String, double>{};
    final prevMap = <String, double>{};
    void fill(List<Record> list, Map<String, double> m) {
      for (final r in list) {
        if (r.type != 'expense') continue;
        m[r.catId] = (m[r.catId] ?? 0) + statBaseOf(r);
      }
    }

    fill(recs, curMap);
    fill(prev, prevMap);
    final rises = <({String catId, double cur, double prev, double delta})>[];
    curMap.forEach((catId, cur) {
      final p = prevMap[catId] ?? 0;
      if (p < 200) return;
      final delta = cur - p;
      if (delta <= 0 || delta / p < 0.3) return;
      rises.add((catId: catId, cur: cur, prev: p, delta: delta));
    });
    rises.sort((a, b) => b.delta.compareTo(a.delta));
    for (final r in rises.take(3)) {
      final name = category(r.catId)?.name ?? '未分类';
      out.add(ReviewInsight(
        key: 'category',
        title: '$name 环比上涨 ${(r.delta / r.prev * 100).round()}%',
        detail: '较上月多花',
        amount: r.delta,
        warn: true,
      ));
    }

    // 大额单笔：本期至少 5 笔支出，且最大单笔超过均单笔 3 倍
    final exps = recs.where((r) => r.type == 'expense').toList();
    if (exps.length >= 5) {
      final amounts = exps.map(baseOf).toList()..sort((a, b) => b.compareTo(a));
      final total = amounts.fold<double>(0, (a, b) => a + b);
      final avg = total / amounts.length;
      final top = amounts.first;
      if (avg > 0 && top > avg * 3 && top - avg > 100) {
        final r = exps.firstWhere((e) => baseOf(e) == top);
        final label =
            r.note.isNotEmpty ? r.note : (category(r.catId)?.name ?? '未分类');
        out.add(ReviewInsight(
          key: 'big_one',
          title: '大额支出：$label',
          detail: '是本期均单笔的 ${(top / avg).round()} 倍',
          amount: top,
        ));
      }
    }
    return out;
  }

  String _prevMonthKey(String month) {
    final y = int.tryParse(month.length >= 4 ? month.substring(0, 4) : '') ??
        DateTime.now().year;
    final m = int.tryParse(month.length >= 7 ? month.substring(5, 7) : '') ??
        DateTime.now().month;
    final d = DateTime(y, m - 1, 1);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}';
  }

  /// 分类在某月的已花金额，含二级分类（对齐 catMonthSpend）
  double catMonthSpend(String catId, String month) {
    final kids = <String>{catId};
    for (final c in state.categories) {
      if (c.parentId == catId) kids.add(c.id);
    }
    var sum = 0.0;
    final pendingIds = pendingParentIds();
    for (final r in currentLedgerRecords()) {
      if (r.type != 'expense') continue;
      if (r.monthKey != month) continue;
      if (!kids.contains(r.catId)) continue;
      if (r.excludeFromStats ||
          isStatsNeutral(r) ||
          isUnarrived(r, pendingIds: pendingIds)) continue;
      sum += statBaseOf(r);
    }
    return round2(sum);
  }

  /// 每日净资产快照，最多 800 天（对齐 snapNet）
  /// 返回是否写入；日期由调用方传入，便于测试固定时间。
  bool snapNet(String dayKey, {DateTime? keepAfter}) {
    final daily = state.settings.netDaily;
    final net = accountTotals().net;
    if (daily[dayKey] == net) return false;
    daily[dayKey] = net;
    if (daily.length > 800) {
      final keys = daily.keys.toList()..sort();
      for (final k in keys.take(keys.length - 800)) {
        daily.remove(k);
      }
    }
    return true;
  }

  /// 信用卡额度使用率，同一 limitGroup 共用额度（对齐 creditUtilizations）
  List<CreditUsage> creditUtilizations() {
    final base = baseCurrency();
    final groups = <String, _LimitGroup>{};
    final order = <String>[];
    for (final a in state.accounts) {
      if (a.hidden || a.type != 'credit') continue;
      final g = a.limitGroup.trim();
      final key = g.isNotEmpty ? 'g:$g' : 'a:${a.id}';
      final grp = groups.putIfAbsent(key, () => _LimitGroup(key: key, name: g));
      if (grp.members.isEmpty) order.add(key);
      grp.members.add(a);
    }

    final list = <CreditUsage>[];
    for (final key in order) {
      final G = groups[key]!;
      for (final a in G.members) {
        final subs = accSubs(a);
        if (a.limits != null) {
          for (final x in subs) {
            final lim = (a.limits![x.code] ?? 0);
            final used = -x.balance;
            // 汇率按“这张卡自己”的折算设置算，组内其它卡的自定义汇率不影响它
            G.add(x.code, lim, used, accConvert(a, lim, x.code, base),
                accConvert(a, used, x.code, base));
          }
        } else {
          // 无 limits 的老卡：额度取顶层 limit 字段
          final lim = a.topLevelLimit ?? 0;
          final used = -a.balance;
          final code = accMain(a);
          G.add(code, lim, used, accConvert(a, lim, code, base),
              accConvert(a, used, code, base));
        }
      }
      final main = G.members.first;
      final codesUsed = <String>{};
      for (final a in G.members) {
        for (final x in accSubs(a)) {
          codesUsed.add(x.code);
        }
      }
      final multi = codesUsed.length > 1;
      for (final code in G.codes.keys) {
        final cell = G.codes[code]!;
        // 未配置该币种额度（limit=0）但有欠款时也要列出：
        // 否则多币种卡只配了主币种额度，其它币种的欠款会从
        // 「使用率 / 多卡负债汇总」里消失。
        if (!(cell.limitBase > 0) && cell.usedBase <= 0) continue;
        final limit = round2(cell.limitBase);
        final used = round2(cell.usedBase);
        if (limit == 0 && used <= 0) continue;
        list.add(CreditUsage(
          account: main,
          members: G.members,
          group: G.name.isEmpty ? null : G.name,
          cur: code,
          limitNative: cell.limit,
          usedNative: cell.used,
          limit: limit,
          used: used,
          available: (limit - used) < 0 ? 0 : (limit - used),
          // 未配额度（limit=0）时不能除零：有欠款按满额展示，无欠款为 0
          ratio: limit > 0
              ? ((used < 0 ? 0 : used) / limit) * 100
              : (used > 0 ? 100 : 0),
          multi: multi,
        ));
      }
    }
    list.sort((x, y) => y.ratio.compareTo(x.ratio));
    return list;
  }

  static DateTime _dayInMonth(int year, int month, int day) {
    final last = DateTime(year, month + 1, 0).day;
    final d = day < 1 ? 1 : (day > last ? last : day);
    return DateTime(year, month, d);
  }

  static String _dateKey(DateTime d) => dateKey(d);

  /// 某笔账单对信用卡欠款的增减：正数=还款/退款（余额增加），负数=消费。
  double _cardDelta(Record r, Account card, String code) {
    if (r.raw['noBalance'] == true) return 0;
    final amt = r.amount.toDouble();
    if (r.type == 'transfer') {
      final feeSide = '${r.raw['feeSide'] ?? 'to'}';
      final discountSide = '${r.raw['discountSide'] ?? feeSide}';
      if (r.accountId == card.id) {
        // 从信用卡转出：手续费记转出卡则多扣、优惠记转出卡则少扣
        final srcCur = r.currency.isEmpty ? card.currency : r.currency;
        var src = amt +
            (feeSide == 'from' ? r.fee : 0) -
            (discountSide == 'from' ? r.discount : 0);
        if (src < 0) src = 0;
        return -convert(src, srcCur, code);
      }
      if (r.toAccountId == card.id) {
        // 在途转账尚未到账，不抵扣信用卡欠款
        if (r.raw['pendingTransfer'] == true) return 0;
        // 还款转入信用卡：手续费记转入卡则少收、优惠记转入卡则多收
        final srcCur = r.currency.isEmpty ? baseCurrency() : r.currency;
        final destCur =
            (r.toCurrency ?? '').isEmpty ? card.currency : r.toCurrency!;
        var net = amt -
            (feeSide == 'to' ? r.fee : 0) +
            (discountSide == 'to' ? r.discount : 0);
        if (net < 0) net = 0;
        final credit = r.toAmount ?? convert(net, srcCur, destCur);
        return convert(credit, destCur, code);
      }
      return 0;
    }
    if (r.accountId != card.id) return 0;
    final cur = r.currency.isEmpty ? card.currency : r.currency;
    final v = convert(amt, cur, code);
    if (r.type == 'expense') return r.isDiscount ? v : -v;
    if (r.type == 'income') return v;
    return 0;
  }

  /// 计算信用卡当前账期。
  /// 账单日 S 是最近一次已出账的日期；S 之后的消费属于「未出账」，
  /// S 之后的还款 / 退款从本期应还里扣除。账单日未设置时返回 null。
  CreditStatement? creditStatement(Account card,
      {String? currency, DateTime? now}) {
    if (card.type != 'credit' && card.type != 'huabei') return null;
    final billDay = card.billDay.toInt();
    if (billDay < 1) return null;
    final code =
        (currency == null || currency.isEmpty) ? accMain(card) : currency;
    CurrencySub? sub;
    for (final s in accSubs(card)) {
      if (s.code == code) {
        sub = s;
        break;
      }
    }
    if (sub == null) return null;

    final today = now ?? DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    var statement = _dayInMonth(todayDate.year, todayDate.month, billDay);
    if (statement.isAfter(todayDate)) {
      statement = _dayInMonth(todayDate.year, todayDate.month - 1, billDay);
    }
    final prevBill = _dayInMonth(statement.year, statement.month - 1, billDay);

    DateTime? due;
    final dueDay = card.dueDay.toInt();
    if (dueDay >= 1) {
      due = _dayInMonth(statement.year, statement.month, dueDay);
      if (!due.isAfter(statement)) {
        due = _dayInMonth(statement.year, statement.month + 1, dueDay);
      }
    }

    // 是否把账单日当天的消费算入本期（账户设置里的开关）
    final billInPeriod = card.billInPeriod;
    final sKey = _dateKey(statement);
    var balanceAtStatement = sub.balance.toDouble();
    var creditsAfter = 0.0;
    for (final r in records) {
      if (r.date.length < 10) continue;
      if (r.accountId != card.id && r.toAccountId != card.id) continue;
      final key = r.date.substring(0, 10);
      final after =
          billInPeriod ? key.compareTo(sKey) > 0 : key.compareTo(sKey) >= 0;
      if (!after) continue;
      final delta = _cardDelta(r, card, code);
      if (delta == 0) continue;
      balanceAtStatement -= delta;
      if (delta > 0) {
        creditsAfter += delta;
      }
    }

    final outstanding = -balanceAtStatement;
    final amount = outstanding - creditsAfter;
    final periodStart = billInPeriod
        ? DateTime(prevBill.year, prevBill.month, prevBill.day)
            .add(const Duration(days: 1))
        : prevBill;
    final periodEnd =
        billInPeriod ? statement : statement.subtract(const Duration(days: 1));

    final settledAmount = amount > 0 ? round2(amount) : 0.0;
    final totalDebt = sub.balance < 0 ? round2(-sub.balance) : 0.0;
    // 未出账 = 当前实际欠款中，扣掉本期应还后剩下的那部分。
    // 不能直接用「账单日后消费总额」：若用户的转账还款已经
    // 把账单日后的消费也一并还清（余额归零），就不该再对外显示「未出账」。
    final unbilled = (totalDebt - settledAmount).clamp(0.0, double.infinity);
    return CreditStatement(
      currency: code,
      periodStart: periodStart,
      periodEnd: periodEnd,
      statementDate: statement,
      dueDate: due,
      amount: settledAmount,
      unbilled: round2(unbilled.toDouble()),
      totalDebt: totalDebt,
    );
  }

  /// 近 N 个月净资产趋势（对齐 netTrend）：以当前净资产为终点倒推
  List<({String month, String label, double value})> netTrend(
      int count, DateTime now) {
    final months = <String>[];
    for (var i = count - 1; i >= 0; i--) {
      final d = DateTime(now.year, now.month - i, 1);
      months.add('${d.year}-${d.month.toString().padLeft(2, '0')}');
    }
    double flow(String m) {
      final recs = records.where((r) => r.monthKey == m).toList();
      final s = summaryOf(recs);
      return s.income - s.expense;
    }

    final vals = List<double>.filled(count, 0);
    vals[count - 1] = accountTotals().net;
    for (var i = count - 2; i >= 0; i--) {
      vals[i] = vals[i + 1] - flow(months[i + 1]);
    }
    return [
      for (var i = 0; i < count; i++)
        (
          month: months[i],
          label: '${int.parse(months[i].substring(5))}月',
          value: round2(vals[i])
        )
    ];
  }

  /// 近 N 个月的净流入均值（对齐 monthlyNetFlow，用于存钱计划预测）。
  /// 只统计「账本里已有数据之后」的月份：空月份按 0 计入分母，
  /// 否则只对活跃月份求平均会让支出空窗月的均值偏高。
  double monthlyNetFlow(int months, DateTime now) {
    final all = currentLedgerRecords();
    final pendingIds = pendingParentIds();
    final netByMonth = <String, double>{};
    for (final r in all) {
      if (r.type == 'transfer') continue;
      if (r.excludeFromStats) continue;
      if (r.extra['adjustment'] == true) continue;
      if (isUnarrived(r, pendingIds: pendingIds)) continue;
      final v =
          toBase(r.amount, r.currency.isEmpty ? baseCurrency() : r.currency);
      final sign = r.type == 'income' ? 1.0 : -1.0;
      netByMonth[r.monthKey] = (netByMonth[r.monthKey] ?? 0) + sign * v;
    }
    if (netByMonth.isEmpty) return 0;
    final earliest =
        netByMonth.keys.reduce((a, b) => a.compareTo(b) <= 0 ? a : b);
    var sum = 0.0;
    var n = 0;
    for (var i = 1; i <= months; i++) {
      final d = DateTime(now.year, now.month - i, 1);
      final key = '${d.year}-${d.month.toString().padLeft(2, '0')}';
      if (key.compareTo(earliest) < 0) continue; // 账本还没开始记账的月份不参与
      sum += netByMonth[key] ?? 0;
      n += 1;
    }
    if (n == 0) return 0;
    return round2(sum / n);
  }

  /// 支付渠道与标签一一对应（微信 / 支付宝合并为一个渠道标签）。
  /// 记账页选渠道时自动打标签，手动勾选渠道标签也能反推渠道。
  static const Map<String, String> channelTagNames = {
    'applepay': 'Apple Pay',
    'unionpay_qr': '银联二维码',
    'wechat_alipay': '微信/支付宝',
    'card': '线下刷卡',
  };

  /// 渠道标签名反查渠道值（普通标签返回空串）。
  /// 兼容用户手输的 applepay / ApplePay / apple pay 等写法，
  /// 否则手动补标签时 channel 仍为空，积分不会按 Apple Pay 档位重算。
  static String channelOfTagName(String name) {
    final n = name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
    if (n == 'applepay' || n == 'applepay标签') return 'applepay';
    if (n == '银联二维码' || n == '云闪付' || n == '银联') return 'unionpay_qr';
    if (n == '微信/支付宝' ||
        n == '微信支付宝' ||
        n == '微信' ||
        n == '支付宝' ||
        n == 'wechat/alipay') {
      return 'wechat_alipay';
    }
    if (n == '线下刷卡' || n == '刷卡' || n == 'card') return 'card';
    for (final e in channelTagNames.entries) {
      if (e.value.toLowerCase().replaceAll(RegExp(r'\s+'), '') == n)
        return e.key;
    }
    return '';
  }
}

class _LimitGroup {
  final String key;
  final String name;
  final List<Account> members = [];
  final Map<String, _LimitCell> codes = {};

  _LimitGroup({required this.key, required this.name});

  /// 额度取组内最高，已用累加（允许负数，溢缴款会把可用额度顶到额度之上）。
  /// base* 是本位币口径：按每张卡自己的汇率折算后累加，避免整组套用首张卡的汇率。
  void add(String code, num limit, num used, num limitBase, num usedBase) {
    final cell = codes.putIfAbsent(code, () => _LimitCell());
    cell.limit = cell.limit > limit ? cell.limit : limit.toDouble();
    cell.limitBase =
        cell.limitBase > limitBase ? cell.limitBase : limitBase.toDouble();
    cell.used += used.toDouble();
    cell.usedBase += usedBase.toDouble();
  }
}

class _LimitCell {
  double limit = 0;
  double limitBase = 0;
  double used = 0;
  double usedBase = 0;
}

/// ---- P1：写入路径（对齐 js/data.js 的 addRecord / _apply / refundRecord） ----

class TagStat {
  final Tag tag;
  int count = 0;
  double expense = 0;
  double income = 0;
  TagStat({required this.tag});
}

class SubItem {
  final String key;
  final String name;
  final String currency;
  final String catId;
  final String accountId;
  final double amount;
  final int count;
  final String next;
  final double? pct;
  final double prevAmount;
  final String lastDate;
  SubItem({
    required this.key,
    required this.name,
    required this.currency,
    required this.catId,
    required this.accountId,
    required this.amount,
    required this.count,
    required this.next,
    this.pct,
    required this.prevAmount,
    required this.lastDate,
  });
}

class HealthItem {
  final String k;
  final String v;
  final int score;
  final String note;
  HealthItem(this.k, this.v, this.score, this.note);
}

class HealthScore {
  final int? score;
  final String grade;
  final List<HealthItem> items;
  final String advice;

  /// P2 C10：参与评分的有效月份数（有收入或支出的月份）。
  final int validMonths;

  HealthScore(
      {required this.score,
      required this.grade,
      required this.items,
      required this.advice,
      this.validMonths = 0});
}

class CategorySlice {
  final String id;
  final String name;
  final double amount;
  CategorySlice(this.id, this.name, this.amount);
}

class TrendPoint {
  final String month;
  final double value;
  TrendPoint(this.month, this.value);
}

/// ---- P2：图表与资产页所需的口径 ----
extension StoreAnalytics on Store {
  /// 分类占比：父类汇总（子类并入父类），只算支出、排除不计收支、已抵消退款与未到账
  List<CategorySlice> categoryBreakdown(String month) {
    final agg = <String, double>{};
    final pendingIds = pendingParentIds();
    for (final r in currentLedgerRecords()) {
      if (r.type != 'expense') continue;
      if (r.monthKey != month) continue;
      if (r.excludeFromStats ||
          isStatsNeutral(r) ||
          isUnarrived(r, pendingIds: pendingIds)) continue;
      final c = category(r.catId);
      final key = (c?.parentId != null && c!.parentId!.isNotEmpty)
          ? c.parentId!
          : r.catId;
      agg[key] = (agg[key] ?? 0) + statBaseOf(r);
    }
    final list = <CategorySlice>[
      for (final e in agg.entries)
        CategorySlice(e.key, category(e.key)?.name ?? e.key, round2(e.value))
    ]..sort((a, b) => b.amount.compareTo(a.amount));
    return list;
  }

  /// 近 N 个月净资产趋势。
  ///
  /// 优先用每日净资产快照（`settings.netDaily`）：快照记录的是**真实净值**，
  /// 包含余额调整、汇率变动、账户新增等全部影响，与资产页净资产口径一致；
  /// 旧实现用「收支净流从当前净值倒推」，会漏掉这些不走收支统计的变化
  /// （例如把账户余额改成 10000 生成余额调整单，资产页净值 +10000 但曲线不动）。
  /// 快照覆盖不足（老数据 / 未开启）时回退原倒推逻辑，行为与旧版一致。
  List<TrendPoint> netTrend(int count, DateTime now) {
    final months = <String>[];
    for (var i = count - 1; i >= 0; i--) {
      final d = DateTime(now.year, now.month - i, 1);
      months.add('${d.year}-${d.month.toString().padLeft(2, '0')}');
    }
    final daily = state.settings.netDaily;
    if (daily.isNotEmpty) {
      final keys = daily.keys.toList()..sort();
      final vals = <double>[];
      var complete = true;
      for (final m in months) {
        String? hit;
        for (final k in keys) {
          if (k.startsWith(m)) {
            hit = k; // keys 升序，最后命中即该月最后一条快照
          } else if (k.compareTo('$m-31') > 0) {
            break;
          }
        }
        if (hit == null) {
          complete = false;
          break;
        }
        vals.add(daily[hit]!);
      }
      if (complete) {
        // 当前值用实时净值，保证曲线末点与资产页完全一致
        vals[count - 1] = accountTotals().net;
        return [
          for (var i = 0; i < count; i++) TrendPoint(months[i], round2(vals[i]))
        ];
      }
    }

    double flow(String m) {
      final recs = records.where((r) => r.monthKey == m).toList();
      final s = summaryOf(recs);
      return s.income - s.expense;
    }

    final vals = <double>[];
    for (var i = 0; i < count; i++) {
      vals.add(0);
    }
    vals[count - 1] = accountTotals().net;
    for (var i = count - 2; i >= 0; i--) {
      vals[i] = vals[i + 1] - flow(months[i + 1]);
    }
    return [
      for (var i = 0; i < count; i++) TrendPoint(months[i], round2(vals[i]))
    ];
  }
}

const Map<String, String> _kSymbols = {
  'CNY': '¥',
  'USD': r'$',
  'HKD': r'HK$',
  'EUR': '€',
  'JPY': 'JP¥',
  'GBP': '£',
  'KRW': '₩',
  'TWD': r'NT$',
  'SGD': r'S$',
  'AUD': r'A$',
  'CAD': r'C$',
  'THB': '฿',
};

String _curSymbol(String code) => _kSymbols[code] ?? '';

String _numText(num v) {
  final s = v.abs().toStringAsFixed(v == v.roundToDouble() ? 0 : 2);
  final parts = s.split('.');
  final b = StringBuffer();
  for (var i = 0; i < parts[0].length; i++) {
    if (i > 0 && (parts[0].length - i) % 3 == 0) b.write(',');
    b.write(parts[0][i]);
  }
  return '${v < 0 ? '-' : ''}$b${parts.length > 1 ? '.${parts[1]}' : ''}';
}

/// 一笔积分账单「最多能入账多少分」：优先用取整后的 rcPostPoints；
/// 老数据没有该字段时退回 rcPoints 向下取整，保证余额里永远不会出现小数分。
double rcPostablePoints(Map raw) {
  // 一律从精确积分取整，而不是信任缓存的 rcPostPoints：
  // 用户手动改过 rcPoints 或旧数据缺字段时，缓存值可能已经过期。
  final pts = num.tryParse('${raw['rcPoints'] ?? 0}') ?? 0;
  return rcIntegralPoints(pts);
}

/// 是否「建账户初始积分 / 手动录入积分」这类非消费积分。
/// 这类积分是用户给定的确定值，不是消费按规则算出的，一录入即已入账，
/// 不走「待到账 → 登记入账」。识别依据（纯字段判断）：
/// - 显式标记 [rcManual] == true，或 note 为「账户创建」；
/// - 必须挂了 rcAccountId 且有正数积分，且本身不是展示账单。
bool isManualRcPoints(Map raw) {
  if (raw['rcCreditRecord'] == true) return false;
  final rcId = '${raw['rcAccountId'] ?? ''}';
  if (rcId.isEmpty) return false;
  final pts = num.tryParse('${raw['rcPoints'] ?? 0}') ?? 0;
  if (pts <= 0) return false;
  // 显式手动标记
  if (raw['rcManual'] == true) return true;
  // 账户创建留痕（期初积分）
  if ('${raw['note'] ?? ''}'.contains('账户创建')) return true;
  // 消费自动积分一定记在信用卡支出上；非支出类型挂的积分只可能是
  // 期初 / 手动录入，不可能是按消费规则自动算出来的。
  if ('${raw['type'] ?? ''}' != 'expense') return true;
  return false;
}

/// 一笔 RC 源消费单「已到账」的积分。总览与流水展示必须共用此口径，
/// 否则同一笔在两处显示不同分数（如老数据 posted、明细不全时）。
/// - 建账户初始积分 / 手动录入积分：默认已入账，按可入账整数分全额计入；
/// - rcArrivedPoints > 0：以登记值为准（部分到账 / 全额到账）；
/// - 否则 posted：整笔已到账，按可入账整数分兜底（明细可能缺失或不全）；
/// - 否则：0（完全未到账）。
num rcSettledPoints(Map raw) {
  if (isManualRcPoints(raw)) return rcPostablePoints(raw);
  final arrived = round2(num.tryParse('${raw['rcArrivedPoints'] ?? 0}') ?? 0);
  if (arrived > 0) return arrived;
  if ('${raw['rcStatus'] ?? ''}' == 'posted') return rcPostablePoints(raw);
  return 0;
}

/// 某张信用卡（或共用额度组）的额度占用情况
