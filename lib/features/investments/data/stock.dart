import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/datasources/store.dart';

/// 股票持仓：数据直接挂在账户的 raw['holdings'] 里，
/// 与 Web 端 JSON 兼容，新增字段不会破坏旧数据。
class StockHolding {
  final Map<String, dynamic> raw;
  StockHolding(this.raw);

  String get id => _str(raw['id']);
  String get code => _str(raw['code']);
  String get name => _str(raw['name']);

  /// cn=沪深 A 股 / hk=港股 / us=美股
  String get market => _str(raw['market'], 'cn');
  num get shares => _num(raw['shares']);
  num get cost => _num(raw['cost']);
  num get price => _num(raw['price']);
  String get currency => _str(raw['currency'], stockCurrencyOf(market));
  String get updatedAt => _str(raw['updatedAt']);

  /// 持仓市值 / 成本（原始币种）
  double get marketValue => shares.toDouble() * price.toDouble();
  double get costValue => shares.toDouble() * cost.toDouble();
  double get profit => marketValue - costValue;

  Map<String, dynamic> toJson() => Map<String, dynamic>.from(raw);
}

num _num(dynamic v) {
  final n = v is num ? v : num.tryParse('$v') ?? 0;
  if (n.isNaN || n.isInfinite) return 0;
  return n;
}

String _str(dynamic v, [String fallback = '']) => v == null ? fallback : '$v';

/// 市场默认币种
String stockCurrencyOf(String market) {
  switch (market) {
    case 'hk':
      return 'HKD';
    case 'us':
      return 'USD';
    default:
      return 'CNY';
  }
}

/// 市场中文名
String stockMarketLabel(String market) {
  switch (market) {
    case 'hk':
      return '港股';
    case 'us':
      return '美股';
    default:
      return 'A股';
  }
}

/// 读取持仓（只读视图，列表里的 Map 与账户数据是同一份）
List<StockHolding> stockHoldings(Account acc) {
  final v = acc.raw['holdings'];
  if (v is! List) return const [];
  return [
    for (final e in v)
      if (e is Map) StockHolding(e is Map<String, dynamic> ? e : _toMap(e))
  ];
}

/// 可写持仓列表：确保 acc.raw['holdings'] 是 List<Map<String, dynamic>>，
/// 这样对元素字段的修改能落回账户数据。
List<Map<String, dynamic>> stockHoldingMaps(Account acc) {
  final existing = acc.raw['holdings'];
  final list = <Map<String, dynamic>>[];
  if (existing is List) {
    for (final e in existing) {
      if (e is Map<String, dynamic>) {
        list.add(e);
      } else if (e is Map) {
        list.add(_toMap(e));
      }
    }
  }
  acc.raw['holdings'] = list;
  return list;
}

Map<String, dynamic> _toMap(Map e) => e.map((k, v) => MapEntry('$k', v));

/// 股票账户里的现金（默认币种），与持仓市值一起构成账户余额。
num stockCash(Account acc) => _num(acc.raw['stockCash']);

void setStockCash(Account acc, num value) {
  acc.raw['stockCash'] = round2(value);
}

/// 东方财富 secid 候选：美股先用纳斯达克，查不到再用纽交所 / 美交所。
List<String> stockSecids(StockHolding h) {
  final code = h.code.trim().toUpperCase();
  if (code.isEmpty) return const [];
  switch (h.market) {
    case 'hk':
      return ['116.${code.padLeft(5, '0')}'];
    case 'us':
      return ['105.$code', '106.$code', '107.$code'];
    default:
      // 6 开头为沪市，其余（0/3 开头等）按深市
      return [code.startsWith('6') ? '1.$code' : '0.$code'];
  }
}

class StockQuote {
  final double price;
  final String name;

  /// 昨收价：用于计算当日盈亏，接口没有时返回 0。
  final double prevClose;

  /// 行情对应的真实交易时间（东财 f86 时间戳）。休市日接口返回的是上一交易日
  /// 的行情，其时间戳不是今天——据此判断「今天是否开市」，避免把上一交易日的
  /// 涨跌重复记成今日盈亏。可选：无时间戳时不做该校验（兼容手工行情/旧测试）。
  final DateTime? quoteAt;

  const StockQuote({
    required this.price,
    required this.name,
    this.prevClose = 0,
    this.quoteAt,
  });
}

/// 股票搜索结果（东方财富联想接口）
class StockSearchItem {
  final String code;
  final String name;
  final String market;
  final String label;

  const StockSearchItem({
    required this.code,
    required this.name,
    required this.market,
    required this.label,
  });
}

/// 按代码 / 名称 / 拼音搜索 A 股、港股、美股，供「添加持仓」直接选择。
Future<List<StockSearchItem>> searchStocks(String keyword,
    {http.Client? client}) async {
  final kw = keyword.trim();
  if (kw.isEmpty) return const [];
  final uri = Uri.https('searchapi.eastmoney.com', '/api/suggest/get', {
    'input': kw,
    'type': '14',
    'token': 'D43BF722C8E33BDC906FB84D85E326E8',
    'count': '12',
  });
  final c = client ?? http.Client();
  try {
    final res = await c.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('搜索接口返回 ${res.statusCode}');
    }
    final data = jsonDecode(utf8.decode(res.bodyBytes));
    final table = (data is Map) ? data['QuotationCodeTable'] : null;
    final list = (table is Map) ? table['Data'] : null;
    if (list is! List) return const [];
    final seen = <String>{};
    final out = <StockSearchItem>[];
    for (final e in list) {
      if (e is! Map) continue;
      final code = _str(e['Code']).trim();
      final name = _str(e['Name']).trim();
      final type = _str(e['SecurityTypeName']);
      if (code.isEmpty || name.isEmpty) continue;
      String market;
      if (type == '港股') {
        market = 'hk';
      } else if (type == '美股') {
        market = 'us';
      } else if (type == '沪A' ||
          type == '深A' ||
          type == '京A' ||
          type.contains('A股')) {
        market = 'cn';
      } else {
        continue;
      }
      if (!seen.add('$market.$code')) continue;
      out.add(
          StockSearchItem(code: code, name: name, market: market, label: type));
      if (out.length >= 10) break;
    }
    return out;
  } finally {
    if (client == null) c.close();
  }
}

/// 拉取实时行情。返回 holdingId -> 最新价。
/// 网络失败 / 接口无数据时抛出异常，由页面决定是否提示。
Future<Map<String, StockQuote>> fetchStockQuotes(
  List<StockHolding> holdings, {
  http.Client? client,
}) async {
  final candidates = <String, String>{}; // secid -> holdingId
  for (final h in holdings) {
    for (final secid in stockSecids(h)) {
      candidates[secid] = h.id;
    }
  }
  if (candidates.isEmpty) return const {};

  final uri = Uri.parse('https://push2.eastmoney.com/api/qt/ulist.np/get')
      .replace(queryParameters: {
    'fltt': '2',
    'secids': candidates.keys.join(','),
    // f86 = 行情时间戳（秒），用于判断行情是否为今日（是否开市）
    'fields': 'f2,f12,f13,f14,f18,f86',
  });

  final c = client ?? http.Client();
  try {
    final res = await c.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('行情接口返回 ${res.statusCode}');
    }
    // 接口是 UTF-8，但部分平台会按 latin1 解码，显式转一次
    final text = utf8.decode(res.bodyBytes);
    final data = jsonDecode(text);
    final diff = (data is Map) ? (data['data']?['diff']) : null;
    if (diff is! List) throw Exception('行情接口无数据');

    final out = <String, StockQuote>{};
    for (final item in diff) {
      if (item is! Map) continue;
      final price = _num(item['f2']);
      if (price <= 0) continue;
      final code = _str(item['f12']).toUpperCase();
      final market = _str(item['f13']);
      final hid = candidates['$market.$code'];
      if (hid == null) continue;
      // f86 是秒级时间戳（个别接口返回毫秒），据此还原行情的真实交易时刻
      final tsRaw = _num(item['f86']);
      DateTime? quoteAt;
      if (tsRaw > 0) {
        final ms = tsRaw > 100000000000 ? tsRaw : tsRaw * 1000;
        quoteAt = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
      }
      out.putIfAbsent(
        hid,
        () => StockQuote(
          price: price.toDouble(),
          name: _str(item['f14']),
          prevClose: _num(item['f18']).toDouble(),
          quoteAt: quoteAt,
        ),
      );
    }
    return out;
  } finally {
    if (client == null) c.close();
  }
}

/// 把行情写回持仓（价格 + 名称 + 更新时间），返回实际更新的条数。
int applyStockQuotes(Account acc, Map<String, StockQuote> quotes) {
  if (quotes.isEmpty) return 0;
  final now = DateTime.now();
  final stamp =
      '${now.year}-${_two(now.month)}-${_two(now.day)} ${_two(now.hour)}:${_two(now.minute)}';
  var n = 0;
  for (final h in stockHoldings(acc)) {
    final q = quotes[h.id];
    if (q == null) continue;
    h.raw['price'] = q.price;
    if (q.name.trim().isNotEmpty) h.raw['name'] = q.name.trim();
    h.raw['updatedAt'] = stamp;
    n++;
  }
  return n;
}

String _two(int v) => v.toString().padLeft(2, '0');

/// 持仓市值 / 成本合计，统一折算到账户主币种。
({double marketValue, double cost}) stockTotals(Store store, Account acc) {
  final main = store.accMain(acc);
  var mv = 0.0;
  var cost = 0.0;
  for (final h in stockHoldings(acc)) {
    mv += store.accConvert(acc, h.marketValue, h.currency, main);
    cost += store.accConvert(acc, h.costValue, h.currency, main);
  }
  return (marketValue: mv, cost: cost);
}

/// 账户余额 = 现金 + 持仓市值（折算主币种），写回 balance 与首个币种余额。
void syncStockBalance(Store store, Account acc) {
  final main = store.accMain(acc);
  final totals = stockTotals(store, acc);
  final cash = store.accConvert(acc, stockCash(acc), main, main);
  final total = round2(totals.marketValue + cash);
  acc.raw['balance'] = total;
  final subs = store.accSubs(acc);
  if (subs.isNotEmpty) subs.first.balance = total;
}

/// 各市场是否已收盘（本地时间）：A股 15:00、港股 16:00、美股次日 05:00。
/// 只认「今天收盘之后」，开盘前不生成，避免把昨天的涨跌记到今天。
bool stockMarketClosed(String market, DateTime now) {
  final m = now.hour * 60 + now.minute;
  switch (market) {
    case 'hk':
      return m >= 16 * 60;
    case 'us':
      return m >= 5 * 60 && m < 21 * 60 + 30;
    default:
      return m >= 15 * 60;
  }
}

/// 生成「股票当日盈亏」记录：每个市场每天只生成一次，闭市后首次打开时触发。
/// 金额只作展示，不改账户余额、不计收支与预算，也不允许编辑/删除。
/// 返回新生成的记录数。
int generateStockDailyPnl(
  Store store,
  Account acc,
  Map<String, StockQuote> quotes, {
  DateTime? at,
}) {
  final now = at ?? DateTime.now();
  final today = '${now.year}-${_two(now.month)}-${_two(now.day)}';
  // ① 周末任何市场都休市：直接不生成，避免把上一交易日的盈亏重复记到今天。
  //    （旧逻辑只看「几点收盘」，周六/周日过了收盘点也会生成一笔。）
  if (now.weekday == DateTime.saturday || now.weekday == DateTime.sunday) {
    return 0;
  }
  final marksRaw = acc.raw['stockPnlMarks'];
  final marks = <String, String>{};
  if (marksRaw is Map) {
    marksRaw.forEach((k, v) => marks['$k'] = '$v');
  }
  final byMarket = <String, double>{};
  for (final h in stockHoldings(acc)) {
    final market = h.market;
    if (!stockMarketClosed(market, now)) continue;
    if (marks[market] == today) continue;
    final q = quotes[h.id];
    if (q == null || q.prevClose <= 0) continue;
    // ② 行情新鲜度：非美股的行情必须是「今天」的，否则说明今天休市（法定节假日、
    //    临时停牌等），接口返回的是上一交易日数据，不能记成今日盈亏。
    //    美股因交易所时区与本地日期可能相差一天，仅用上面的周末判断，不做严格日期校验。
    final qa = q.quoteAt;
    if (qa != null && market != 'us') {
      final qday = '${qa.year}-${_two(qa.month)}-${_two(qa.day)}';
      if (qday != today) continue;
    }
    final pnl = store.accConvert(
        acc,
        (q.price - q.prevClose) * h.shares.toDouble(),
        h.currency,
        store.accMain(acc));
    byMarket[market] = (byMarket[market] ?? 0) + pnl;
  }
  if (byMarket.isEmpty) return 0;
  var created = 0;
  for (final e in byMarket.entries) {
    marks[e.key] = today;
    final pnl = round2(e.value);
    // 平盘不留记录，避免每天多一笔 0 元账单
    if (pnl.abs() < 0.005) continue;
    final income = pnl > 0;
    final type = income ? 'income' : 'expense';
    store.addRecord({
      'type': type,
      'amount': pnl.abs(),
      'currency': store.accMain(acc),
      'accountId': acc.id,
      'catId': _pnlCatId(store, type),
      'note': '股票当日盈亏·${stockMarketLabel(e.key)}',
      'excludeFromStats': true,
      'excludeFromBudget': true,
      'extra': {
        'noBalance': true,
        'stockPnl': true,
        'stockAccountId': acc.id,
      },
    });
    created++;
  }
  acc.raw['stockPnlMarks'] = marks;
  return created;
}

/// 基金净值报价（天天基金历史净值接口）
class FundNavQuote {
  /// 最新单位净值（DWJZ）
  final double nav;

  /// 上一交易日单位净值，用于计算当日盈亏；接口无数据时为 0
  final double prevNav;

  /// 最新净值日期 FSRQ（YYYY-MM-DD）
  final String navDate;

  /// 日增长率 JZZZL（%），接口没有时为 0
  final double changePct;

  const FundNavQuote({
    required this.nav,
    required this.prevNav,
    required this.navDate,
    this.changePct = 0,
  });
}

/// 拉取基金最新净值：按基金代码逐个请求天天基金历史净值接口。
/// 接口需要 Referer 头，一次取最近两个交易日以计算当日盈亏。
/// 返回 holdingId -> 净值报价；单只失败静默跳过，不影响其它基金。
Future<Map<String, FundNavQuote>> fetchFundNavs(
  List<StockHolding> holdings, {
  http.Client? client,
}) async {
  final c = client ?? http.Client();
  try {
    final entries = await Future.wait(holdings.map((h) async {
      final code = h.code.trim();
      if (!RegExp(r'^\d{6}$').hasMatch(code)) {
        return MapEntry<String, FundNavQuote?>(h.id, null);
      }
      final uri = Uri.https('api.fund.eastmoney.com', '/f10/lsjz', {
        'fundCode': code,
        'pageIndex': '1',
        'pageSize': '2',
      });
      try {
        final res = await c.get(uri, headers: const {
          'Referer': 'https://fundf10.eastmoney.com/',
          'User-Agent': 'Mozilla/5.0',
        }).timeout(const Duration(seconds: 10));
        if (res.statusCode != 200) {
          return MapEntry<String, FundNavQuote?>(h.id, null);
        }
        final data = jsonDecode(utf8.decode(res.bodyBytes));
        final list = (data is Map) ? (data['Data']?['LSJZList']) : null;
        if (list is! List || list.isEmpty) {
          return MapEntry<String, FundNavQuote?>(h.id, null);
        }
        final nav = _num(list.first['DWJZ']).toDouble();
        if (nav <= 0) return MapEntry<String, FundNavQuote?>(h.id, null);
        // 次新净值用于算当日盈亏；接口只返回一条时退化为 0（不生成盈亏）
        var prev = 0.0;
        if (list.length > 1) prev = _num(list[1]['DWJZ']).toDouble();
        return MapEntry<String, FundNavQuote?>(
          h.id,
          FundNavQuote(
            nav: nav,
            prevNav: prev,
            navDate: _str(list.first['FSRQ']),
            changePct: _num(list.first['JZZZL']).toDouble(),
          ),
        );
      } catch (_) {
        return MapEntry<String, FundNavQuote?>(h.id, null);
      }
    }));
    return <String, FundNavQuote>{
      for (final e in entries)
        if (e.value != null) e.key: e.value!,
    };
  } finally {
    if (client == null) c.close();
  }
}

/// 把基金净值写回持仓（单位净值 + 净值日期 + 更新时间），返回实际更新条数。
int applyFundNavs(Account acc, Map<String, FundNavQuote> quotes) {
  if (quotes.isEmpty) return 0;
  final now = DateTime.now();
  final stamp =
      '${now.year}-${_two(now.month)}-${_two(now.day)} ${_two(now.hour)}:${_two(now.minute)}';
  var n = 0;
  for (final h in stockHoldings(acc)) {
    final q = quotes[h.id];
    if (q == null) continue;
    h.raw['price'] = q.nav;
    h.raw['navDate'] = q.navDate;
    h.raw['updatedAt'] = stamp;
    n++;
  }
  return n;
}

/// 按平台显示的「持有收益」反推精确成本单价，让 App 盈亏口径与平台对齐。
/// 平台把成本单价截断到 4 位显示（如 2.2882），但内部用更高精度计算收益，
/// 直接按 (市值 − 平台收益) ÷ 份额 反推，可还原平台真实成本。
/// 返回保留 6 位的成本单价（持仓原始币种）；参数无效返回 null。
/// [platformProfit] 带符号：盈利为正、亏损为负。
double? calibratedCostFromProfit({
  required num shares,
  required num price,
  required num platformProfit,
}) {
  final s = shares.toDouble();
  final p = price.toDouble();
  if (s <= 0 || p <= 0) return null;
  final marketValue = s * p;
  final totalCost = marketValue - platformProfit.toDouble();
  if (totalCost <= 0) return null;
  final unit = totalCost / s;
  if (!unit.isFinite || unit <= 0) return null;
  // 保留 6 位，抹掉浮点尾差，确保两位小数的盈亏显示与平台一致
  return (unit * 1000000).round() / 1000000;
}

/// 生成「基金当日盈亏」记录：每个基金每个净值日最多一笔，用净值日期去重。
/// 金额只作展示，不改账户余额、不计收支与预算，也不允许编辑/删除。
/// 返回新生成的记录数。
int generateFundDailyPnl(
  Store store,
  Account acc,
  Map<String, FundNavQuote> quotes,
) {
  final marksRaw = acc.raw['fundPnlMarks'];
  final marks = <String, String>{};
  if (marksRaw is Map) {
    marksRaw.forEach((k, v) => marks['$k'] = '$v');
  }
  var created = 0;
  for (final h in stockHoldings(acc)) {
    final q = quotes[h.id];
    if (q == null || q.prevNav <= 0 || q.navDate.isEmpty) continue;
    // 同一净值日已记过则跳过，避免重复打开页面重复记账
    if (marks[h.id] == q.navDate) continue;
    marks[h.id] = q.navDate;
    final pnl = store.accConvert(acc, (q.nav - q.prevNav) * h.shares.toDouble(),
        h.currency, store.accMain(acc));
    // 平盘不留记录，避免每天多一笔 0 元账单
    if (pnl.abs() < 0.005) continue;
    final income = pnl > 0;
    final type = income ? 'income' : 'expense';
    store.addRecord({
      'type': type,
      'amount': pnl.abs(),
      'currency': store.accMain(acc),
      'accountId': acc.id,
      'catId': _pnlCatId(store, type),
      'note': '基金当日盈亏·${h.name.isEmpty ? h.code : h.name}',
      'excludeFromStats': true,
      'excludeFromBudget': true,
      'extra': {
        'noBalance': true,
        'stockPnl': true, // 复用系统记录的删除保护
        'fundPnl': true,
        'stockAccountId': acc.id,
        'navDate': q.navDate,
      },
    });
    created++;
  }
  if (marks.isNotEmpty) acc.raw['fundPnlMarks'] = marks;
  return created;
}

String _pnlCatId(Store store, String type) {
  for (final c in store.state.categories) {
    if (c.type == type &&
        (c.id == 'other' || c.name == '其他' || c.name == '其它')) {
      return c.id;
    }
  }
  // 没有「其他」分类时取该类型下的第一个，避免 catId 失效被兜底成别的分类
  for (final c in store.state.categories) {
    if (c.type == type) return c.id;
  }
  return 'other';
}
