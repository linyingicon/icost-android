/// 多币种服务：币种注册表（内置 + 自定义）、交易时汇率快照解读、汇率历史。
library;

import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

class FxCurrency {
  final String code;
  final String name;
  final String symbol;
  final bool custom;
  const FxCurrency({
    required this.code,
    required this.name,
    required this.symbol,
    this.custom = false,
  });
}

class FxService {
  FxService._();

  static const List<FxCurrency> builtin = [
    FxCurrency(code: 'CNY', name: '人民币', symbol: '¥'),
    FxCurrency(code: 'USD', name: '美元', symbol: r'$'),
    FxCurrency(code: 'HKD', name: '港币', symbol: r'HK$'),
    FxCurrency(code: 'JPY', name: '日元', symbol: '¥'),
    FxCurrency(code: 'EUR', name: '欧元', symbol: '€'),
    FxCurrency(code: 'GBP', name: '英镑', symbol: '£'),
    FxCurrency(code: 'TWD', name: '新台币', symbol: r'NT$'),
    FxCurrency(code: 'SGD', name: '新加坡元', symbol: r'S$'),
    FxCurrency(code: 'AUD', name: '澳元', symbol: r'A$'),
    FxCurrency(code: 'CAD', name: '加元', symbol: r'C$'),
    FxCurrency(code: 'KRW', name: '韩元', symbol: '₩'),
    FxCurrency(code: 'MYR', name: '马来西亚林吉特', symbol: 'RM'),
    FxCurrency(code: 'THB', name: '泰铢', symbol: '฿'),
  ];

  static List<FxCurrency> all(Store store) {
    final list = <FxCurrency>[...builtin];
    final seen = {for (final c in builtin) c.code};
    for (final c in store.customCurrencies) {
      final code = '${c['code'] ?? ''}'.toUpperCase();
      if (code.isEmpty || seen.contains(code)) continue;
      seen.add(code);
      list.add(FxCurrency(
        code: code,
        name: '${c['name'] ?? code}',
        symbol: '${c['symbol'] ?? code}',
        custom: true,
      ));
    }
    // 账本里用到、但不在内置/自定义清单中的币种也列出来，避免漏认
    final used = <String>{};
    for (final a in store.state.accounts) {
      for (final s in a.subs) {
        used.add(s.code.toUpperCase());
      }
    }
    for (final r in store.records) {
      if (r.currency.trim().isNotEmpty) used.add(r.currency.toUpperCase());
    }
    for (final code in used) {
      if (code.isEmpty || seen.contains(code)) continue;
      seen.add(code);
      list.add(FxCurrency(code: code, name: code, symbol: code));
    }
    return list;
  }

  static FxCurrency? byCode(Store store, String code) {
    final c = code.trim().toUpperCase();
    for (final cur in all(store)) {
      if (cur.code == c) return cur;
    }
    return null;
  }

  static String symbolOf(Store store, String code) {
    final c = byCode(store, code);
    return c?.symbol ?? code;
  }

  static String nameOf(Store store, String code) {
    final c = byCode(store, code);
    return c?.name ?? code;
  }

  /// 某币种的汇率历史（新 → 旧）。
  static List<Map<String, dynamic>> historyOf(Store store, String code) {
    final c = code.trim().toUpperCase();
    return [
      for (final r in store.exchangeRates)
        if ('${r['code']}'.toUpperCase() == c) r
    ];
  }

  /// 交易时锁定的本位币金额与汇率（老账单没有这两个字段，返回 null）。
  static ({double baseAmount, double rate})? bookedSnapshot(
    Map<String, dynamic> raw,
  ) {
    final amt = raw['fxBaseAmount'];
    final rate = raw['fxRate'];
    if (amt is num && amt.isFinite) {
      return (
        baseAmount: amt.toDouble(),
        rate: rate is num && rate.isFinite ? rate.toDouble() : 0,
      );
    }
    return null;
  }

  /// 账单的多币种解读：原币金额 + 记账时折合本位币（老账单按当前汇率估算并标记）。
  static ({String code, double original, String base, double baseAmount, double rate, bool estimated}) breakdown(
      Store store, Record r) {
    final base = store.baseCurrency();
    final code = r.currency.trim().isEmpty ? base : r.currency.trim().toUpperCase();
    final original = r.amount.toDouble();
    final snap = bookedSnapshot(r.raw);
    if (snap != null) {
      return (
        code: code,
        original: original,
        base: base,
        baseAmount: snap.baseAmount,
        rate: snap.rate,
        estimated: false,
      );
    }
    final rate = code == base ? 1.0 : store.rateOf(code) / store.rateOf(base);
    return (
      code: code,
      original: original,
      base: base,
      baseAmount: store.toBase(r.amount, code),
      rate: rate,
      estimated: code != base,
    );
  }
}