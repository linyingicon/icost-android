/// 数字展示格式化（千分位、小数位、脏数据兜底）。
library;

/// 通用数字格式化：与 Web 端保持同样的分组与小数位习惯。
/// 脏数据（NaN / ±Infinity）回退为 0，避免页面 build 抛异常。
String fmtNumber(num v, {bool group = true, int decimals = 2}) {
  final d = v.toDouble();
  if (d.isNaN || d.isInfinite) {
    return decimals > 0 ? '0.${'0' * decimals}' : '0';
  }
  final neg = d < 0;
  final s = d.abs().toStringAsFixed(decimals);
  final parts = s.split('.');
  var intPart = parts[0];
  if (group) {
    final b = StringBuffer();
    for (var i = 0; i < intPart.length; i++) {
      if (i > 0 && (intPart.length - i) % 3 == 0) b.write(',');
      b.write(intPart[i]);
    }
    intPart = b.toString();
  }
  final digits =
      parts.length > 1 ? parts[1] : ('0' * (decimals > 0 ? decimals : 0));
  return '${neg ? '-' : ''}$intPart${decimals > 0 && digits.isNotEmpty ? '.$digits' : ''}';
}
