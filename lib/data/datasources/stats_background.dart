import 'package:flutter/foundation.dart' show compute;

import 'package:youshu_app/core/utils/money.dart';

/// P2 C11：大型统计后台计算。
///
/// 把「10 万条账单的收支汇总 + 分类汇总 + 账户汇总」从 UI isolate 移到后台，
/// 避免阻塞 Flutter UI。所有输入都是可跨 isolate 传递的纯数据（List<Map> /
/// Map），计算逻辑与 Store.summary / statRecords 口径一致。
///
/// 约束：本函数只在后台 isolate 执行，失败时调用方直接抛错，
/// 不得回退主线程做同样的大计算（避免冻结 UI）。

/// 后台统计结果
class BackgroundStats {
  final double expense;
  final double income;
  final double transfer;
  final double balance;
  final Map<String, double> byCategory;
  final Map<String, double> byAccount;
  final int counted;

  BackgroundStats({
    required this.expense,
    required this.income,
    required this.transfer,
    required this.balance,
    required this.byCategory,
    required this.byAccount,
    required this.counted,
  });

  Map<String, dynamic> toJson() => {
        'expense': expense,
        'income': income,
        'transfer': transfer,
        'balance': balance,
        'byCategory': byCategory,
        'byAccount': byAccount,
        'counted': counted,
      };

  factory BackgroundStats.fromJson(Map<String, dynamic> m) => BackgroundStats(
        expense: (m['expense'] as num?)?.toDouble() ?? 0,
        income: (m['income'] as num?)?.toDouble() ?? 0,
        transfer: (m['transfer'] as num?)?.toDouble() ?? 0,
        balance: (m['balance'] as num?)?.toDouble() ?? 0,
        byCategory: {
          for (final e in (m['byCategory'] as Map<String, dynamic>?)?.entries ??
              const <MapEntry<String, dynamic>>[])
            e.key: (e.value as num?)?.toDouble() ?? 0
        },
        byAccount: {
          for (final e in (m['byAccount'] as Map<String, dynamic>?)?.entries ??
              const <MapEntry<String, dynamic>>[])
            e.key: (e.value as num?)?.toDouble() ?? 0
        },
        counted: (m['counted'] as num?)?.toInt() ?? 0,
      );
}

/// 后台计算的入参
class StatsArgs {
  /// 已按时间范围筛选的记录 raw 列表
  final List<Map<String, dynamic>> records;

  /// 本位币
  final String base;

  /// 自定义汇率（code → rate）
  final Map<String, double> rates;

  /// 网络自动汇率（settings.autoRates.rates），优先级低于自定义、高于内置
  final Map<String, double> autoRates;

  /// 待到账主单 id 集合（统计口径：未到账不计）
  final Set<String> pendingIds;

  StatsArgs({
    required this.records,
    required this.base,
    required this.rates,
    required this.pendingIds,
    this.autoRates = const {},
  });

  Map<String, dynamic> toJson() => {
        'records': records,
        'base': base,
        'rates': rates,
        'autoRates': autoRates,
        'pendingIds': pendingIds.toList(),
      };
}

double _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
bool _bool(dynamic v) => v == true;
String _str(dynamic v, [String d = '']) => v == null
    ? d
    : '$v'.isEmpty
        ? d
        : '$v';

/// 后台入口（直接在 isolate 内运行，接口供 compute 调用）
BackgroundStats computeStatsInBackground(Map<String, dynamic> args) {
  final base = _str(args['base'], 'CNY');
  final customRates = <String, double>{
    for (final e in (args['rates'] as Map<String, dynamic>?)?.entries ??
        const <MapEntry<String, dynamic>>[])
      e.key: _num(e.value)
  };
  final autoRates = <String, double>{
    for (final e in (args['autoRates'] as Map<String, dynamic>?)?.entries ??
        const <MapEntry<String, dynamic>>[])
      e.key: _num(e.value)
  };
  final pendingIds = <String>{
    for (final v in (args['pendingIds'] as List?) ?? const []) '$v'
  };

  double rateOf(String? code) {
    if (code == null || code.isEmpty) return 1;
    final c = customRates[code];
    if (c != null && c > 0) return c;
    final auto = autoRates[code];
    if (auto != null && auto > 0) return auto;
    return kBuiltinRates[code] ?? 1;
  }

  double toBase(num amount, String? code) {
    if (code == null || code.isEmpty || code == base) return amount.toDouble();
    return amount.toDouble() * rateOf(code) / rateOf(base);
  }

  var expense = 0.0;
  var income = 0.0;
  var transfer = 0.0;
  var counted = 0;
  final byCategory = <String, double>{};
  final byAccount = <String, double>{};

  for (final r in args['records'] ?? const []) {
    if (r is! Map) continue;
    final type = _str(r['type'], 'expense');
    final isDiscount = _bool(r['isDiscount']);
    final refunded = _bool(r['refunded']);
    final isRefundIncome = type == 'income' && _str(r['catId']) == 'refund';
    // 口径：已退款原单 + 关联退款收入互相抵消
    if ((type == 'expense' && refunded) || isRefundIncome) continue;
    // 口径：不计收支
    if (_bool(r['excludeFromStats'])) continue;
    // 口径：未到账不计（从属 arrivalExtra 立即计入）
    final companionOf = _str(r['companionOf']);
    final unarrived = _bool(r['pendingSettlement']) ||
        _bool(r['pendingTransfer']) ||
        (!_bool(r['arrivalExtra']) &&
            companionOf.isNotEmpty &&
            pendingIds.contains(companionOf));
    if (unarrived) continue;

    final amount = _num(r['amount']);
    final currency = _str(r['currency'], 'CNY');
    var baseAmount = amount;
    // 部分退款按净额
    if (type == 'expense' && !refunded) {
      final refundedAmt = _num(r['refundArrivedAmount']);
      if (refundedAmt > 0) {
        baseAmount = amount - refundedAmt < 0 ? 0 : amount - refundedAmt;
      }
    }
    final v = toBase(baseAmount, currency);
    counted += 1;

    if (isDiscount) {
      income += v;
    } else if (type == 'expense') {
      expense += v;
      final cat = _str(r['catId']);
      if (cat.isNotEmpty) byCategory[cat] = (byCategory[cat] ?? 0) + v;
      final acc = _str(r['accountId']);
      if (acc.isNotEmpty) byAccount[acc] = (byAccount[acc] ?? 0) + v;
    } else if (type == 'income') {
      income += v;
    } else {
      transfer += v;
      // 转账手续费按本位币计入支出
      final fee = _num(r['fee']);
      if (!_bool(r['feeIncluded'])) {
        expense += toBase(fee, currency);
      }
    }
  }

  return BackgroundStats(
    expense: round2(expense),
    income: round2(income),
    transfer: round2(transfer),
    balance: round2(income - expense),
    byCategory: {for (final e in byCategory.entries) e.key: round2(e.value)},
    byAccount: {for (final e in byAccount.entries) e.key: round2(e.value)},
    counted: counted,
  );
}

/// 后台计算封装：通过 compute 在后台 isolate 执行。
/// 失败时直接抛出，调用方不得回退主线程。
Future<BackgroundStats> computeStatsAsync(StatsArgs args) async {
  final result = await compute(computeStatsInBackground, args.toJson());
  return result;
}
