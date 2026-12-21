/// 统一金额精度工具（P1-03）。
///
/// 历史数据以「元」为单位的 JSON number 存储，为了不破坏旧版本兼容性，
/// 底层取整规则保持与 Web 端一致（JS `Math.round(x * 100) / 100`）。
/// 新代码建议使用整数分的 [Money] 进行加减与分摊，避免浮点累计误差；
/// [Money.fromYuan] / [Money.yuan] 负责与旧 JSON 金额的双向换算。

/// 与 JS `Math.round` 一致的取整：负数按「向 +∞ 方向」取半，
/// 而 Dart 的 `round()` 是「远离 0」，两端差异会导致同一笔金额差一分。
library;

int jsRoundImpl(num v) {
  final d = v.toDouble();
  if (d.isNaN || d.isInfinite) return 0;
  final floor = d.floor();
  return (d - floor >= 0.5) ? floor + 1 : floor;
}

/// 对应 JS 的 `Math.round(x * 100) / 100`，保留两位小数。
double round2Impl(num v) => jsRoundImpl(v.toDouble() * 100) / 100;

/// 以「分」为单位的不可变整数金额。
///
/// 例：`Money.fromYuan(12.345)` → `Money(1235)`（按 jsRound 规则）；
/// 支持加减、按比例换算（汇率 / 分摊），所有乘法都走整数分取整，不会产生浮点漂移。
class Money implements Comparable<Money> {
  const Money(this.cents);

  /// 金额（分）。负值表示支出 / 负债方向，由业务语义决定。
  final int cents;

  static const Money zero = Money(0);

  /// 从「元」金额换算为分（兼容旧 JSON 的元单位）。
  factory Money.fromYuan(num yuan) => Money(jsRoundImpl(yuan.toDouble() * 100));

  /// 从分构造。
  factory Money.fromCents(int cents) => Money(cents);

  /// 换算回「元」浮点值（仅用于展示 / 兼容旧接口，不要用于累加计算）。
  double get yuan => cents / 100;

  bool get isZero => cents == 0;
  bool get isNegative => cents < 0;
  bool get isPositive => cents > 0;

  Money operator +(Money other) => Money(cents + other.cents);
  Money operator -(Money other) => Money(cents - other.cents);
  Money operator -() => Money(-cents);

  /// 按比例换算并取整到分（如汇率换算、按比例退款）。
  Money multiply(num factor) {
    final d = factor.toDouble();
    if (d.isNaN || d.isInfinite) return Money.zero;
    return Money(jsRoundImpl(cents * d));
  }

  /// 等价于 [multiply]，语义更贴近汇率 / 利率场景。
  Money applyRate(double rate) => multiply(rate);

  /// 四舍五入（JS 口径）均分 [n] 份，返回每份金额；`n <= 0` 返回 0。
  Money divideBy(int n) {
    if (n <= 0) return Money.zero;
    return Money(jsRoundImpl(cents / n));
  }

  /// 以两位小数展示（不带符号）。
  String toFixed2() => (cents / 100).toStringAsFixed(2);

  @override
  int compareTo(Money other) => cents.compareTo(other.cents);

  @override
  bool operator ==(Object other) => other is Money && other.cents == cents;

  @override
  int get hashCode => cents.hashCode;

  @override
  String toString() => toFixed2();
}

/// 与 Web 端 (js/data.js) 一致的取整规则。
int jsRound(num v) => jsRoundImpl(v);

/// 对应 JS 的 Math.round(x * 100) / 100。
double round2(num v) => round2Impl(v);

/// 金额展示用：保留两位小数。
String fixed2(num v) => v.toDouble().toStringAsFixed(2);

/// 内置兜底汇率（1 单位外币 = 多少人民币），与 js/data.js 的 CURRENCIES 一致
const Map<String, double> kBuiltinRates = <String, double>{
  'CNY': 1,
  'USD': 6.66,
  'HKD': 0.8498,
  'EUR': 7.78,
  'JPY': 0.048,
  'GBP': 9.05,
  'KRW': 0.0053,
  'TWD': 0.22,
  'SGD': 5.3,
  'AUD': 4.72,
  'CAD': 5.22,
  'THB': 0.2,
};

/// 币种符号（与 Web 端 CURRENCIES 对齐）
const Map<String, String> kMoneySymbols = {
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

String currencySymbol(String code) => kMoneySymbols[code] ?? '';

/// 币种中文名（用于「原名 + 币种后缀」拆分多账户命名）
const Map<String, String> kCurrencyNames = <String, String>{
  'CNY': '人民币',
  'USD': '美元',
  'HKD': '港币',
  'EUR': '欧元',
  'JPY': '日元',
  'GBP': '英镑',
  'KRW': '韩元',
  'TWD': '台币',
  'SGD': '新加坡元',
  'AUD': '澳元',
  'CAD': '加元',
  'THB': '泰铢',
};

/// 取币种中文名，未收录时回退为币种代码本身
String currencyName(String code) => kCurrencyNames[code] ?? code;
