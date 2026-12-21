import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/online_rate.dart';
import 'package:youshu_app/data/datasources/store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 模拟 open.er-api.com：rates 为「1 CNY = ? 币种」
  http.Client mockClient() => MockClient((req) async {
        return http.Response(
          jsonEncode({
            'result': 'success',
            'rates': {'CNY': 1.0, 'USD': 0.14, 'HKD': 1.09, 'EUR': 0.13},
          }),
          200,
        );
      });

  test('在线汇率：换算为「1 外币 = ? 本位币」（本位币 CNY）', () async {
    final svc = OnlineRateService(client: mockClient());
    final rates =
        await svc.fetchRatesInBase('CNY', codes: {'USD', 'HKD', 'EUR'});
    // 1 USD = 1/0.14 CNY ≈ 7.142857
    expect(rates['USD']!, closeTo(1 / 0.14, 0.0001));
    // 1 HKD = 1/1.09 CNY ≈ 0.9174
    expect(rates['HKD']!, closeTo(1 / 1.09, 0.0001));
    expect(rates['CNY'], 1.0);
  });

  test('在线汇率：非 CNY 本位币按基准换算', () async {
    final svc = OnlineRateService(client: mockClient());
    // base=USD：1 HKD = ? USD = (1/1.09) CNY × 0.14 USD/CNY ≈ 0.1284
    final rates = await svc.fetchRatesInBase('USD', codes: {'HKD'});
    expect(rates['USD'], 1.0);
    expect(rates['HKD']!, closeTo(0.14 / 1.09, 0.0001));
  });

  test('接口非 200 / 格式错误时抛异常', () async {
    final svc = OnlineRateService(
        client: MockClient((_) async => http.Response('bad', 500)));
    expect(() => svc.fetchRatesAgainstCny(), throwsA(isA<Exception>()));
  });

  test('写入自动槽：手动汇率优先，不被在线值覆盖', () {
    final s = Store(IcostState.fromJson(<String, dynamic>{
      'settings': <String, dynamic>{
        'baseCurrency': 'CNY',
        'rates': <String, dynamic>{'HKD': 0.99}, // 手动值
      },
    }));
    s.applyOnlineRates({'HKD': 0.92, 'USD': 7.14});
    // 手动 HKD 优先
    expect(s.rateOf('HKD'), closeTo(0.99, 0.0001));
    // USD 无手动值，用在线值
    expect(s.rateOf('USD'), closeTo(7.14, 0.0001));
    final auto = s.state.settings.autoRates;
    expect(auto, isNotNull);
    expect(
        (auto!['rates'] as Map)['source'] == null || auto['source'] == 'online',
        isTrue);
  });
}
