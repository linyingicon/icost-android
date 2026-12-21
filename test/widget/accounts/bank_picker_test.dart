import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/accounts/presentation/pages/bank_picker_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t, [Size s = const Size(390, 844)]) async {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  group('银行选择页数据', () {
    test('覆盖中国大陆与中国香港主要银行', () {
      expect(kBanks.length, greaterThanOrEqualTo(70));
      final names = kBanks.map((b) => b.name).toList();
      // 大陆大行
      for (final n in ['工商银行', '建设银行', '招商银行', '中国银行', '农业银行', '交通银行']) {
        expect(names, contains(n), reason: '缺少大陆银行 $n');
      }
      // 香港银行
      for (final n in ['汇丰银行(香港)', '恒生银行', '渣打银行(香港)', '中银香港', '东亚银行']) {
        expect(names.any((x) => x.contains(n.replaceAll('中银香港', '中国银行(香港)'))),
            isTrue,
            reason: '缺少香港银行 $n');
      }
      // 内地补充银行：城商行 / 农商行 / 互联网银行 / 外资银行（中国）
      for (final n in [
        '广州银行',
        '湖北银行',
        '微众银行',
        '网商银行',
        '重庆农商银行',
        '汇丰银行(中国)',
        '渣打银行(中国)'
      ]) {
        expect(names, contains(n), reason: '缺少补充银行 $n');
      }
    });

    test('拼音首字母覆盖多个分组，信用卡专用图标变体存在', () {
      final letters = kBanks.map((b) => b.py[0].toUpperCase()).toSet();
      expect(letters.length, greaterThan(10));
      // 招商银行有信用卡变体
      final cmb = kBanks.firstWhere((b) => b.name == '招商银行');
      expect(cmb.hasCredit, isTrue);
      expect(cmb.icon(true), 'assets/icons/bank_zhaoshang-credit.webp');
      expect(cmb.icon(false), 'assets/icons/bank_zhaoshang.webp');
    });
  });

  testWidgets('储蓄卡银行选择页：显示搜索框、其他银行、银行列表与字母索引', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: BankPickerPage(controller: c, isCredit: false)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('选择储蓄卡'), findsOneWidget);
    expect(find.text('选发卡银行 · 可搜索或按字母跳转'), findsOneWidget);
    expect(find.text('搜索银行，如 招商、工商、汇丰'), findsOneWidget);
    expect(find.text('其他银行'), findsOneWidget);
    expect(find.text('北京银行'), findsOneWidget);
    expect(find.text('北京农商银行'), findsOneWidget);
    expect(find.text('渤海银行'), findsOneWidget);
  });

  testWidgets('搜索银行名可过滤列表', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(
        MaterialApp(home: BankPickerPage(controller: c, isCredit: false)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField), '招商');
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('招商银行'), findsOneWidget);
    expect(find.text('北京银行'), findsNothing);
  });

  testWidgets('点银行返回预填名称与图标（储蓄卡 / 信用卡）', (tester) async {
    await _size(tester);
    final c = _c();
    Map<String, String>? result;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: Builder(
          builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  result = await Navigator.of(ctx).push<Map<String, String>>(
                      MaterialPageRoute(
                          builder: (_) =>
                              BankPickerPage(controller: c, isCredit: true)));
                },
                child: const Text('open'),
              )),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    // 信用卡：点北京银行（拼音 B 组，列表顶部可见，且有信用卡专用图标）
    await tester.tap(find.text('北京银行'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(result, isNotNull);
    expect(result!['type'], 'credit');
    expect(result!['name'], '北京银行信用卡');
    expect(result!['icon'], 'assets/icons/bank_beijing-credit.webp');
  });
}
