import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/accounts/presentation/pages/brand_picker_page.dart';

AppController _c() {
  final c = AppController();
  c.replaceState(/* 用最小可用状态，品牌选择器只读 controller */ _minimalState());
  return c;
}

IcostState _minimalState() => IcostState.fromJson({
      'version': 1,
      'accounts': <dynamic>[],
      'categories': <dynamic>[],
      'records': <dynamic>[],
    });

Future<void> _size(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  group('品牌数据', () {
    test('三类品牌列表都包含主流品牌且名称非空', () {
      expect(kTransitCards.length, greaterThan(10));
      expect(kStockBrokers.length, greaterThan(10));
      expect(kFundCompanies.length, greaterThan(10));
      for (final b in [...kTransitCards, ...kStockBrokers, ...kFundCompanies]) {
        expect(b.name.isNotEmpty, isTrue);
        expect(b.short.isNotEmpty, isTrue);
        expect(b.color.isNotEmpty, isTrue);
      }
    });

    test('所有交通卡集中在品牌列表内（含八达通），都带真实图标', () {
      for (final name in [
        '八达通',
        '澳门通',
        '羊城通',
        '深圳通',
        '北京一卡通',
        '上海交通卡',
        'Suica',
        'ICOCA',
        'PASMO',
        'Tmoney',
        'WOWPASS',
      ]) {
        expect(kTransitCards.any((b) => b.name == name), isTrue,
            reason: '交通卡 $name 应集中在品牌列表里');
      }
      final oct = kTransitCards.firstWhere((b) => b.name == '八达通');
      expect(oct.region, 'hk');
      expect(oct.icon, contains('app_octopus.webp'));
      final suica = kTransitCards.firstWhere((b) => b.name == 'Suica');
      expect(suica.region, 'jp');
      expect(suica.icon, contains('app_suica.webp'));
    });

    test('所有品牌都指向真实 App 图标，不再有自绘兜底（icon 为空）', () {
      for (final b in [...kTransitCards, ...kStockBrokers, ...kFundCompanies]) {
        expect(b.icon, isNotNull, reason: '${b.name} 应使用真实 App 图标');
        expect(b.icon, contains('webp'), reason: '${b.name} 图标应为 webp 资源而非自绘');
      }
    });

    test('券商列表包含主流香港券商', () {
      for (final name in [
        '富途牛牛',
        '老虎证券',
        '长桥证券',
        '耀才证券',
        '致富证券',
        '艾德证券',
        '辉立证券',
        '时富证券',
        '大华继显',
        '中信证券(香港)',
        '国泰君安国际',
        '海通国际',
        '中银国际',
        '摩根士丹利',
        '瑞银',
      ]) {
        final b = kStockBrokers.where((x) => x.name == name);
        expect(b, isNotEmpty, reason: '券商列表应包含 $name');
        expect(b.first.region, 'hk');
      }
    });

    test('stock/fund 类别落库 type 均为 invest，交通卡为 recharge', () {
      expect(BrandKind.transit.type, 'recharge');
      expect(BrandKind.stock.type, 'invest');
      expect(BrandKind.fund.type, 'invest');
      expect(BrandKind.stock.fallbackIcon, 'svg:stock');
      expect(BrandKind.fund.fallbackIcon, 'svg:fund');
    });
  });

  group('品牌选择器交互', () {
    testWidgets('交通卡页标题正确，搜索可筛选，点品牌返回带图标与地区', (tester) async {
      await _size(tester);
      Map<String, String>? picked;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                picked = await Navigator.of(ctx).push<Map<String, String>>(
                  MaterialPageRoute(
                    builder: (_) => BrandPickerPage(
                        controller: _c(), kind: BrandKind.transit),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      expect(find.text('选择交通卡'), findsOneWidget);
      expect(find.text('八达通'), findsOneWidget, reason: '八达通已移入品牌列表');
      expect(find.text('羊城通'), findsOneWidget);

      // 搜索 Suica 只留下匹配项
      await tester.enterText(find.byType(TextField), 'suica');
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      expect(find.text('Suica'), findsOneWidget);
      expect(find.text('八达通'), findsNothing);

      await tester.tap(find.text('Suica'));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      expect(picked, isNotNull);
      expect(picked!['type'], 'recharge');
      expect(picked!['name'], 'Suica');
      expect(picked!['icon'], contains('app_suica.webp'));
      expect(picked!['region'], 'jp');
    });

    testWidgets('股票品牌点选返回 invest 且带自动加持仓标记', (tester) async {
      await _size(tester);
      Map<String, String>? picked;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                picked = await Navigator.of(ctx).push<Map<String, String>>(
                  MaterialPageRoute(
                    builder: (_) => BrandPickerPage(
                        controller: _c(), kind: BrandKind.stock),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      expect(find.text('选择股票账户'), findsOneWidget);
      expect(find.text('华泰证券'), findsOneWidget);

      await tester.tap(find.text('华泰证券'));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      expect(picked!['type'], 'invest');
      expect(picked!['name'], '华泰证券');
      expect(picked!['_autoAddHoldings'], '1');
    });

    testWidgets('基金「其他」手动添加返回空名与类别图标', (tester) async {
      await _size(tester);
      Map<String, String>? picked;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                picked = await Navigator.of(ctx).push<Map<String, String>>(
                  MaterialPageRoute(
                    builder: (_) =>
                        BrandPickerPage(controller: _c(), kind: BrandKind.fund),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      expect(find.text('其他基金账户'), findsOneWidget);
      await tester.tap(find.text('其他基金账户'));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      expect(picked!['type'], 'invest');
      expect(picked!['name'], '');
      expect(picked!['icon'], 'svg:fund');
    });
  });
}
