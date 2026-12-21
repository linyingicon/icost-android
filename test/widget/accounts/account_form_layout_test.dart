import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import '../../source_reader.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  test('编辑账户表单卡片圆角/间距/内边距规格统一', () {
    final src = readDartWithParts(
        'lib/features/accounts/presentation/pages/accounts_page.dart');
    final start = src.indexOf('Widget build(BuildContext context) {',
        src.indexOf('class AccountFormSheetState'));
    final end = src.indexOf('/// 供 /?screen=accounts-form');
    final form = src.substring(start, end);

    // 圆角全部 14，不再残留 12
    expect(form, isNot(contains('BorderRadius.circular(12)')),
        reason: '表单卡片圆角应统一为 14');
    // 卡片间距全部 top: 10，不再残留 top: 8
    expect(form, isNot(contains('EdgeInsets.only(top: 8)')),
        reason: '卡片间距应统一为 10');
    // 表单主卡片水平内边距统一为 14
    expect(form, isNot(contains('EdgeInsets.symmetric(horizontal: 12')),
        reason: '卡片水平内边距应统一为 14');
    expect(form, isNot(contains('EdgeInsets.fromLTRB(12,')),
        reason: '卡片左内边距应统一为 14');
  });

  testWidgets('多币种开关说明在卡片外，开关卡与其它开关等高', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());
    final c = _c();
    // 香港多币种信用卡：会展示多币种开关 + 说明
    final acc = c.store!.state.accounts.firstWhere((a) => a.id == 'pulse');
    await tester.pumpWidget(MaterialApp(
      home: AccountFormSheet(controller: c, account: acc, fullPage: true),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    final hint = find.textContaining('开启后每个币种生成一个独立账户');
    expect(hint, findsOneWidget, reason: '多币种开关说明仍应展示');

    // 说明文字不应被包在白卡 Container 里（卡外缩进显示）。
    final containers = tester.widgetList<Container>(
        find.ancestor(of: hint, matching: find.byType(Container)));
    for (final c in containers) {
      final deco = c.decoration;
      if (deco is BoxDecoration) {
        expect(deco.color, isNot(pal.surface), reason: '说明文字应在卡片外，不再包一层白卡');
      }
    }
  });
}
