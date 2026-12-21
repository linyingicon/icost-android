import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/cloudbase.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/remote_config.dart';
import 'package:youshu_app/data/datasources/store.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('RemoteConfigData.fromJson 解析版本/汇率/分类，过滤非法值', () {
    final d = RemoteConfigData.fromJson(<String, dynamic>{
      'version': 3,
      'notice': '测试',
      'rates': <String, dynamic>{'USD': 7.1, 'HKD': 0.9, 'BAD': 'x', 'ZERO': 0},
      'categories': <dynamic>[
        <String, dynamic>{'id': 'a', 'name': '甲'},
        <String, dynamic>{'id': '', 'name': '无 id'},
      ],
    });
    expect(d.version, 3);
    expect(d.notice, '测试');
    expect(d.rates['USD'], 7.1);
    expect(d.rates.containsKey('BAD'), isFalse);
    expect(d.rates.containsKey('ZERO'), isFalse);
    expect(d.categories.length, 1);
  });

  test('应用远程配置：汇率写入 autoRates，手动 rates 不被覆盖', () {
    final c = _c();
    final store = c.store!;
    // 用户手动把 USD 设成 6.5
    store.state.settings.raw['rates'] = <String, dynamic>{'USD': 6.5};
    final cfg = RemoteConfigData(
      version: 1,
      rates: const <String, double>{'USD': 7.2, 'HKD': 0.91},
      categories: const <Map<String, dynamic>>[],
    );
    expect(store.applyRemoteConfig(cfg), isTrue);

    // 手动值保持 6.5，rateOf 仍优先手动
    expect(store.state.settings.raw['rates']['USD'], 6.5);
    expect(store.rateOf('USD'), 6.5);
    // 自动槽拿到新汇率，HKD 生效
    final auto = store.state.settings.raw['autoRates'] as Map;
    expect((auto['rates'] as Map)['USD'], 7.2);
    expect(store.rateOf('HKD'), 0.91);
    expect(store.remoteConfigVersion, 1);
  });

  test('分类按 id 去重追加，不覆盖用户已有分类、不删除', () {
    final c = _c();
    final store = c.store!;
    final before = store.state.categories.length;
    // 云端下发的 a 与用户已有 id 冲突，b 是新增
    final firstCat = store.state.categories.first;
    final existing = firstCat.raw['id'];
    final originalName = firstCat.name;
    final cfg = RemoteConfigData(
      version: 1,
      categories: <Map<String, dynamic>>[
        <String, dynamic>{'id': existing, 'name': '不应覆盖', 'type': 'income'},
        <String, dynamic>{
          'id': 'remote_new',
          'name': '新分类',
          'type': 'expense',
          'icon': 'assets/icons/cat_other.webp',
          'color': '#123456',
          'parentId': null
        },
      ],
    );
    store.applyRemoteConfig(cfg);
    expect(store.state.categories.length, before + 1);
    final added = store.category('remote_new');
    expect(added, isNotNull);
    expect(added!.name, '新分类');
    // 原同名 id 分类没被改（名称保持原值）
    expect(store.category(existing)!.name, originalName);
  });

  test('幂等：相同/更低版本不再应用', () {
    final c = _c();
    final store = c.store!;
    final cfg =
        RemoteConfigData(version: 2, rates: const <String, double>{'EUR': 8.0});
    expect(store.applyRemoteConfig(cfg), isTrue);
    final autoAfter = Map<String, dynamic>.from(
        (store.state.settings.raw['autoRates'] as Map)['rates'] as Map);
    // 再次应用同版本 → 不生效
    final cfg2 =
        RemoteConfigData(version: 2, rates: const <String, double>{'EUR': 9.9});
    expect(store.applyRemoteConfig(cfg2), isFalse);
    expect((store.state.settings.raw['autoRates'] as Map)['rates']['EUR'],
        autoAfter['EUR']);
    // 更低版本也不生效
    final cfg3 =
        RemoteConfigData(version: 1, rates: const <String, double>{'EUR': 7.7});
    expect(store.applyRemoteConfig(cfg3), isFalse);
  });

  test('Fetcher：登录 + 查询 icost_config，解析 payload', () async {
    final cfg = CloudBaseConfig(
        env: 'cloud1-x', username: 'u', password: 'p', deviceId: 'd');
    final payload = jsonEncode(<String, dynamic>{
      'version': 5,
      'notice': '新',
      'rates': <String, dynamic>{'USD': 7.3},
      'categories': <dynamic>[],
    });
    final requests = <http.Request>[];
    final client = MockClient((req) async {
      requests.add(req);
      if (req.url.path == '/auth/v1/signin') {
        return http.Response(
            jsonEncode(<String, dynamic>{'access_token': 'tok'}), 200);
      }
      expect(req.url.path, contains('/v1/rdb/rest/icost_config'));
      expect(req.url.query, contains('id=eq.config'));
      return http.Response.bytes(
        utf8.encode(jsonEncode(<dynamic>[
          <String, dynamic>{'version': 5, 'payload': payload}
        ])),
        200,
      );
    });
    final fetcher = RemoteConfigFetcher(cfg, client: client);
    final r = await fetcher.fetch();
    expect(r.ok, isTrue, reason: r.message);
    expect(r.data!.version, 5);
    expect(r.data!.rates['USD'], 7.3);
    expect(requests.length, 2);
    fetcher.close();
  });

  test('Fetcher：401 登录失败给出中文提示', () async {
    final cfg = CloudBaseConfig(
        env: 'cloud1-x', username: 'u', password: 'bad', deviceId: 'd');
    final client = MockClient((req) async {
      if (req.url.path == '/auth/v1/signin') {
        return http.Response(
            jsonEncode(<String, dynamic>{'message': 'invalid credentials'}),
            401);
      }
      return http.Response('[]', 200);
    });
    final fetcher = RemoteConfigFetcher(cfg, client: client);
    final r = await fetcher.fetch();
    expect(r.ok, isFalse);
    expect(r.message, contains('云账号登录失败'));
    fetcher.close();
  });
}
