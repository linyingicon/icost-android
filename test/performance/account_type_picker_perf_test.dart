import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/features/accounts/presentation/pages/bank_picker_page.dart';
import 'package:youshu_app/features/accounts/presentation/pages/brand_picker_page.dart';
import '../source_reader.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  test('类型选择页预设图标已暴露供预热', () {
    final icons = AccountTypePicker.presetIcons;
    expect(icons, isNotEmpty);
    expect(icons.any((e) => e.endsWith('.webp')), isTrue);
    expect(icons.toSet().length, greaterThan(20));
  });

  test('银行 / 品牌页预设图标已暴露供预热', () {
    expect(kBankPresetIcons, isNotEmpty);
    expect(kBankPresetIcons.every((e) => e.endsWith('.webp')), isTrue);
    // 含信用卡 -credit 变体，数量应大于银行数
    expect(kBankPresetIcons.length, greaterThan(150));
    expect(kBrandPresetIcons, isNotEmpty);
    expect(kBrandPresetIcons.every((e) => e.endsWith('.webp')), isTrue);
  });

  test('启动预热把预设图标按列表实际尺寸(31/32)一起解码', () {
    final shell = File('lib/app/app_shell.dart').readAsStringSync();
    expect(shell.contains('AccountTypePicker.presetIcons'), isTrue,
        reason: 'AppShell 启动预热应包含类型选择页预设图标');
    expect(
        shell.contains(
            'precacheIconAssets(context, AccountTypePicker.presetIcons, size: 31)'),
        isTrue,
        reason: '应按列表实际显示尺寸 31 预热，才能命中 ResizeImage 缓存');
    expect(
        shell.contains(
            'precacheIconAssets(context, kBankPresetIcons, size: 32)'),
        isTrue,
        reason: '银行页上百家 logo 应按尺寸 32 预热');
    expect(
        shell.contains(
            'precacheIconAssets(context, kBrandPresetIcons, size: 32)'),
        isTrue,
        reason: '品牌页 logo 应按尺寸 32 预热');
  });

  test('类型选择页用 ListView.builder 懒构建，不再一次性铺开全部行', () {
    final src = readDartWithParts(
        'lib/features/accounts/presentation/pages/accounts_page.dart');
    expect(
        src.contains('itemBuilder: (context, i) => _group(groups[i])'), isTrue,
        reason: '类型选择页应按分组懒构建，减少首帧开销');
  });

  testWidgets('类型选择页正常渲染：分组标题 + 预设图标可见', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() => tester.view.reset());

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AccountTypePicker(controller: _c())),
    ));
    await tester.pumpAndSettle();

    expect(find.text('选择类型'), findsOneWidget);
    expect(find.text('资金账户'), findsOneWidget);
    expect(find.text('现金钱包'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
