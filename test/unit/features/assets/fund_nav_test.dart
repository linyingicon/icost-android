import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/investments/data/stock.dart';
import 'package:youshu_app/data/datasources/store.dart';

/// 用假客户端返回天天基金历史净值，避免测试依赖真实网络
class _FundClient extends http.BaseClient {
  final Map<String, List<Map<String, dynamic>>> data;

  _FundClient(this.data);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final code = request.url.queryParameters['fundCode'] ?? '';
    final rows = data[code] ?? const <Map<String, dynamic>>[];
    final body = jsonEncode({
      'Data': {'LSJZList': rows},
      'ErrCode': 0,
      'ErrMsg': null,
    });
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      200,
      headers: const {'content-type': 'application/json'},
    );
  }
}

AppController _controller() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  final acc = c.store!.addAccount({
    'name': '基金账户',
    'type': 'invest',
    'icon': 'svg:fund',
    'balance': 10000,
    'currency': 'CNY',
  });
  acc.raw['stockCash'] = 10000;
  acc.raw['holdings'] = [
    {
      'id': 'h1',
      'code': '000001',
      'name': '华夏成长',
      'market': 'cn',
      'shares': 1000,
      'cost': 1.0,
      'price': 1.0,
      'currency': 'CNY',
    },
  ];
  c.commit();
  return c;
}

Account _fundAcc(AppController c) =>
    c.store!.state.accounts.firstWhere((a) => a.name == '基金账户');

List _rawRecords(AppController c) => c.store!.state.raw['records'] as List;

Map<String, dynamic> _row(String date, String nav, String pct) => {
      'FSRQ': date,
      'DWJZ': nav,
      'JZZZL': pct,
      'LJJZ': '3.6',
      'NAVTYPE': '1',
      'SGZT': '开放申购',
      'SHZT': '开放赎回',
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('fetchFundNavs 解析最新净值与前一交易日净值', () async {
    final client = _FundClient({
      '000001': [
        _row('2026-12-04', '1.0300', '-1.72'),
        _row('2026-12-03', '1.0480', '-1.23'),
      ],
    });
    final c = _controller();
    final quotes =
        await fetchFundNavs(stockHoldings(_fundAcc(c)), client: client);

    expect(quotes.length, 1);
    final q = quotes['h1']!;
    expect(q.nav, closeTo(1.03, 0.0001));
    expect(q.prevNav, closeTo(1.048, 0.0001));
    expect(q.navDate, '2026-12-04');
    expect(q.changePct, closeTo(-1.72, 0.0001));
  });

  test('applyFundNavs 写回净值，generateFundDailyPnl 生成盈亏且按净值日去重', () {
    final c = _controller();
    final acc = _fundAcc(c);
    final quotes = {
      'h1': const FundNavQuote(
        nav: 1.03,
        prevNav: 1.048,
        navDate: '2026-12-04',
        changePct: -1.72,
      ),
    };

    expect(applyFundNavs(acc, quotes), 1);
    final h = stockHoldings(acc).first;
    expect(h.price, closeTo(1.03, 0.0001));
    expect(h.raw['navDate'], '2026-12-04');

    final before = _rawRecords(c).length;
    expect(generateFundDailyPnl(c.store!, acc, quotes), 1);
    expect(_rawRecords(c).length, before + 1);

    final rec = _rawRecords(c).first as Map<String, dynamic>;
    // (1.048 - 1.03) * 1000 份 = 18 元亏损
    expect(rec['type'], 'expense');
    expect(rec['amount'], closeTo(18.0, 0.01));
    expect(rec['note'], '基金当日盈亏·华夏成长');
    expect(rec['excludeFromStats'], true);
    expect(rec['stockPnl'], true, reason: '系统生成的盈亏记录不允许删除');

    // 同一净值日重复调用不再记账
    expect(generateFundDailyPnl(c.store!, acc, quotes), 0);
    expect(_rawRecords(c).length, before + 1);
  });

  test('净值上涨生成收入记录，换成新净值日可再记一笔', () {
    final c = _controller();
    final acc = _fundAcc(c);
    final up = {
      'h1': const FundNavQuote(nav: 1.08, prevNav: 1.03, navDate: '2026-12-05'),
    };
    final before = _rawRecords(c).length;
    expect(generateFundDailyPnl(c.store!, acc, up), 1);
    final rec = _rawRecords(c).first as Map<String, dynamic>;
    expect(rec['type'], 'income');
    expect(rec['amount'], closeTo(50.0, 0.01));

    // 新净值日可以再记一笔，旧的不再重复
    final next = {
      'h1': const FundNavQuote(nav: 1.10, prevNav: 1.08, navDate: '2026-12-08'),
    };
    expect(generateFundDailyPnl(c.store!, acc, next), 1);
    expect(generateFundDailyPnl(c.store!, acc, next), 0);
    expect(_rawRecords(c).length, before + 2);
  });

  test('接口只有一条净值时不生成盈亏，非法基金代码被跳过', () async {
    final c = _controller();
    final acc = _fundAcc(c);
    final single = {
      'h1': const FundNavQuote(nav: 1.03, prevNav: 0, navDate: '2026-12-04'),
    };
    final before = _rawRecords(c).length;
    expect(generateFundDailyPnl(c.store!, acc, single), 0);
    expect(_rawRecords(c).length, before);

    // 非 6 位数字代码不发请求，返回空
    acc.raw['holdings'] = [
      {
        'id': 'h2',
        'code': 'ABC',
        'name': '非法',
        'shares': 1,
        'cost': 1,
        'price': 1
      },
    ];
    c.commit();
    final client = _FundClient({
      '000001': [_row('2026-12-04', '1.0300', '-1.72')],
    });
    final quotes = await fetchFundNavs(stockHoldings(acc), client: client);
    expect(quotes, isEmpty);
  });
}
