import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/features/accounts/presentation/pages/bank_picker_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('银行地区标记（储蓄卡/信用卡 × 内地/香港）', () {
    test('香港银行标记 hk，内地银行标记 cn', () {
      for (final n in ['汇丰银行(香港)', '恒生银行', '渣打银行(香港)', '中国银行(香港)', '东亚银行']) {
        final b = kBanks.firstWhere((x) => x.name == n);
        expect(b.region, 'hk', reason: '$n 应为香港');
        expect(b.isHk, isTrue);
      }
      for (final n in ['工商银行', '建设银行', '招商银行', '中国银行']) {
        final b = kBanks.firstWhere((x) => x.name == n);
        expect(b.region, 'cn', reason: '$n 应为内地');
        expect(b.isHk, isFalse);
      }
    });

    testWidgets('选香港银行回传 region=hk', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.reset());
      final c = _c();
      Map<String, String>? result;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
        body: Builder(
            builder: (ctx) => ElevatedButton(
                  onPressed: () async {
                    result = await Navigator.of(ctx).push<Map<String, String>>(
                        MaterialPageRoute(
                            builder: (_) => BankPickerPage(
                                controller: c, isCredit: false)));
                  },
                  child: const Text('open'),
                )),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      await tester.enterText(find.byType(TextField), '汇丰');
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      await tester.tap(find.text('汇丰银行(香港)'));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(result, isNotNull);
      expect(result!['region'], 'hk');
      expect(result!['name'], '汇丰银行(香港)储蓄卡');
    });
  });

  group('香港卡默认人民币余额 + 多币种', () {
    test('addAccount：香港卡写入 region/multiCur/subs(CNY+HKD)', () {
      final c = _c();
      final s = c.store!;
      final a = s.addAccount({
        'name': '汇丰银行(香港)储蓄卡',
        'type': 'fund',
        'currency': 'CNY',
        'balance': 0,
        'region': 'hk',
        'multiCur': true,
        'subs': [
          {'code': 'CNY', 'balance': 0.0},
          {'code': 'HKD', 'balance': 0.0}
        ],
      });
      expect(a.raw['region'], 'hk');
      expect(a.raw['multiCur'], isTrue);
      expect(s.accSubs(a).map((x) => x.code).toList(), ['CNY', 'HKD']);
      // 香港卡余额按人民币（本位币 CNY）口径
      expect(s.accTotalBase(a), 0.0);
    });

    test('addAccount：内地卡单币种，无 multiCur', () {
      final c = _c();
      final s = c.store!;
      final a = s.addAccount({
        'name': '招商银行储蓄卡',
        'type': 'fund',
        'currency': 'CNY',
        'balance': 100,
        'region': 'cn',
      });
      expect(a.raw['region'], 'cn');
      expect(a.raw['multiCur'] == true, isFalse);
      expect(s.accSubs(a).length, 1);
    });

    testWidgets('香港 preset 进入表单：默认主币种 CNY + 多币种开关开 + CNY/HKD 两行',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.reset());
      final c = _c();
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
        body: AccountFormSheet(controller: c, preset: {
          'type': 'fund',
          'name': '汇丰银行(香港)储蓄卡',
          'icon': 'svg:card',
          'region': 'hk',
        }),
      )));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      // 不再提供手选发卡地区的入口，完全后台判断
      expect(find.text('发卡地区'), findsNothing);
      expect(find.text('多币种账户'), findsOneWidget);
      // 香港储蓄卡也进入拆分模式，币种区标题为「各币种余额」
      expect(find.text('各币种余额'), findsOneWidget);
      // CNY 与 HKD 两行（CNY 第一行标"主"）
      expect(find.text('CNY'), findsWidgets);
      expect(find.text('HKD'), findsWidgets);
      // 多币种开关已改为自绘 iOS 胶囊开关，不再暴露 Material Switch；
      // 通过标题与 CNY/HKD 两行余额确认已开启
      expect(find.text('多币种账户'), findsOneWidget);
      expect(find.byType(Switch), findsNothing);
    });

    testWidgets('内地 preset 进入表单：不显示多币种开关/币种余额（无其他币种）', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.reset());
      final c = _c();
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
        body: AccountFormSheet(controller: c, preset: {
          'type': 'fund',
          'name': '招商银行储蓄卡',
          'icon': 'svg:card',
          'region': 'cn',
        }),
      )));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(find.text('发卡地区'), findsNothing);
      expect(find.text('多币种账户'), findsNothing);
      expect(find.text('币种余额'), findsNothing);
    });

    test('保存时后台按名称校正：内地名→单币种CNY，香港名→多币种', () {
      final c = _c();
      final s = c.store!;
      expect(s.regionByName('汇丰银行(香港)储蓄卡'), 'hk');
      expect(s.regionByName('招商银行储蓄卡'), 'cn');
      expect(s.regionByName('随便取的名字'), isNull);
    });

    testWidgets('编辑 HKD 为主的香港老卡：主币种保持 HKD，各币种余额原样保留', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.reset());
      final c = _c();
      final s = c.store!;
      // 模拟截图里的老卡：HKD 为主余额 100，CNY 副币种 0
      final old = s.addAccount({
        'name': '汇丰香港',
        'type': 'fund',
        'currency': 'HKD',
        'balance': 100,
        'region': 'hk',
        'multiCur': true,
        'subs': [
          {'code': 'HKD', 'balance': 100.0},
          {'code': 'CNY', 'balance': 0.0}
        ],
      });
      Map<String, dynamic>? saved;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
        body: Builder(
            builder: (ctx) => ElevatedButton(
                  onPressed: () async {
                    saved = await Navigator.of(ctx).push<Map<String, dynamic>>(
                        MaterialPageRoute(
                            builder: (_) => Scaffold(
                                body: AccountFormSheet(
                                    controller: c, account: old))));
                  },
                  child: const Text('open'),
                )),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      // 不再有单选下拉；主币种沿用账户原有的 HKD
      expect(find.byType(DropdownButton), findsNothing);
      expect(find.text('HKD'), findsWidgets);
      // 点「保存」拿回结果
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      expect(saved, isNotNull);
      expect(saved!['currency'], 'HKD', reason: '编辑不能把用户选的港币改成人民币');
      final outSubs = saved!['subs'] as List;
      expect(outSubs.first['code'], 'HKD'); // 主币种保持不变
      // 两个币种余额都原样保留（HKD 100 不折算、不丢失）
      final byCode = {for (final x in outSubs) x['code']: x['balance']};
      expect(byCode['HKD'], 100.0);
      expect(byCode['CNY'], 0.0);
    });

    testWidgets('多选币种：勾选 USD 后下方新增对应金额行', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.reset());
      final c = _c();
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
        body: AccountFormSheet(controller: c, preset: {
          'type': 'fund',
          'name': '汇丰银行(香港)储蓄卡',
          'icon': 'svg:card',
          'region': 'hk',
        }),
      )));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      // 打开币种多选弹层（点顶部币种行的 CNY chip）
      await tester.tap(find.text('CNY').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(find.text('选择币种'), findsOneWidget);
      // 勾选 USD（弹层内的币种行）
      final usdTile = find.text('USD').last;
      await tester.tap(usdTile);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      // 下方币种余额区出现 CNY、USD 两行（各有金额框），一一对应
      expect(find.text('CNY'), findsWidgets);
      expect(find.text('USD'), findsWidgets);
      expect(find.byKey(const ValueKey('sub-bal-CNY')), findsOneWidget);
      expect(find.byKey(const ValueKey('sub-bal-USD')), findsOneWidget);
    });
  });
}
