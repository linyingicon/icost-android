import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/account_icons.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/assets/presentation/pages/assets_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  group('brandIconFor 按账户名映射真实品牌图（与添加账户同款）', () {
    test('常见品牌映射到对应 app_/bank_ 真实图', () {
      expect(brandIconFor('支付宝', 'fund', 'svg:wallet'),
          'assets/icons/app_alipay.webp');
      expect(brandIconFor('PayPal', 'fund', 'svg:wallet'),
          'assets/icons/app_paypal.webp');
      expect(brandIconFor('招商银行', 'fund', 'svg:bank'),
          'assets/icons/bank_zhaoshang.webp');
      expect(brandIconFor('汇丰 Pulse 信用卡', 'credit', 'svg:card'),
          'assets/icons/bank_huifeng.webp');
      expect(brandIconFor('信银国际信用卡', 'credit', 'svg:card'),
          'assets/icons/bank_zhongxinguoji.webp');
      // 截图里显示成线性图标的账户：长桥 / 京东基金 / 八达通 / 中信银行(国际)
      expect(brandIconFor('长桥', 'fund', 'svg:chart'),
          'assets/icons/bank_longjiang.webp');
      expect(brandIconFor('京东基金', 'fund', 'svg:chart'),
          'assets/icons/app_jd.webp');
      expect(brandIconFor('八达通', 'fund', 'svg:wallet'),
          'assets/icons/app_octopus.webp');
      expect(brandIconFor('中信银行(国际)信用卡', 'credit', 'svg:card'),
          'assets/icons/bank_zhongxinguoji.webp');
      // Reward+ 应命中积分专属图，不能被泛词「汇丰」抢先
      expect(brandIconFor('Reward+', 'rc', 'svg:gift'),
          'assets/icons/app_hsbcrewards.webp');
    });

    test('已是真实图的账户保持不变，未知名称回退原图标', () {
      expect(brandIconFor('支付宝', 'fund', 'assets/icons/app_alipay.webp'),
          'assets/icons/app_alipay.webp');
      expect(brandIconFor('我的小金库', 'fund', 'svg:pocket'), 'svg:pocket');
    });
  });

  test('样例数据已把预置账户图标升级为真实品牌图', () {
    final c = _c();
    final byName = {for (final a in c.state!.accounts) a.name: a.icon};
    expect(byName['支付宝'], 'assets/icons/app_alipay.webp');
    expect(byName['招商银行'], 'assets/icons/bank_zhaoshang.webp');
    expect(byName['Reward+'], 'assets/icons/app_hsbcrewards.webp');
  });

  testWidgets('资产页账户行渲染真实品牌图（Image.asset），不再是线性图标', (tester) async {
    _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AssetsPage(controller: c))));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 资产页应渲染出真实品牌 logo 图片（支付宝/招商/汇丰等）
    // 图标按显示尺寸解码后，imageProvider 外面会包一层 ResizeImage，这里解包后再判断。
    String? assetNameOf(ImageProvider provider) {
      if (provider is ResizeImage) {
        final inner = provider.imageProvider;
        return inner is AssetImage ? inner.assetName : null;
      }
      return provider is AssetImage ? provider.assetName : null;
    }

    final brandImgs = find.byWidgetPredicate((w) =>
        w is Image && (assetNameOf(w.image)?.contains('app_alipay') ?? false));
    expect(brandImgs, findsWidgets,
        reason: '资产页应渲染真实支付宝 logo，而不是 svg:wallet 线性图标');
  });
}
