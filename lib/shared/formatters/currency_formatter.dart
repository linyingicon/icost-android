/// 金额 / 币种展示格式化。
library;

import 'package:youshu_app/core/utils/money.dart';
import 'number_formatter.dart';

/// 金额展示（不带币种符号，保留千分位与小数位）。
String fmtMoney(num v, {bool group = true, int decimals = 2}) =>
    fmtNumber(v, group: group, decimals: decimals);

Map<String, String> kSymbols = kMoneySymbols;

String symbolOf(String code) => kMoneySymbols[code] ?? '';
