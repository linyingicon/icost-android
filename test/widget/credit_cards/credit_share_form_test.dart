import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

/// 在示例数据基础上，先添加一张「中信银行信用卡」作为已有卡。
AppController _withCitic({String group = ''}) {
  final c = _c();
  c.store!.addAccount({
    'name': '中信银行信用卡 6666',
    'type': 'credit',
    'typeName': '中信银行信用卡',
    'currency': 'CNY',
    'balance': -1200,
    'limit': 50000,
    'billDay': 5,
    'dueDay': 25,
    'limitGroup': group,
  });
  c.commit();
  return c;
}

Future<void> _size(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 1200);
  t.view.devicePixelRatio = 1.0;
  await t.pump();
  addTearDown(() => t.view.reset());
}

Map<String, dynamic>? _saved;

/// 打开新建中信信用卡的表单（带 label，触发共享判断）
Future<void> _openFormPreset(
    WidgetTester t, AppController c, Map<String, String> preset) async {
  _saved = null;
  await t.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (ctx) => ElevatedButton(
          onPressed: () async {
            _saved = await Navigator.of(ctx).push<Map<String, dynamic>>(
              MaterialPageRoute(
                builder: (_) => Scaffold(
                  body: AccountFormSheet(controller: c, preset: preset),
                ),
              ),
            );
          },
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await t.tap(find.text('open'));
  await t.pumpAndSettle(const Duration(milliseconds: 400));
}

Future<void> _openForm(WidgetTester t, AppController c) async {
  await _openFormPreset(t, c, const {
    'type': 'credit',
    'name': '中信银行信用卡',
    'label': '中信银行',
    'icon': 'svg:card',
    'region': 'cn',
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('已有同银行信用卡时弹窗；选「共享」带出额度/账单日/还款日并设组名', (tester) async {
    await _size(tester);
    final c = _withCitic();
    await _openForm(tester, c);

    // 弹窗出现
    expect(find.text('共享额度'), findsOneWidget);
    await tester.tap(find.text('共享额度'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 带出的值在保存结果里统一断言（UI 展示格式可能带单位，不做脆弱匹配）

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(_saved, isNotNull);
    expect(_saved!['limit'], 50000, reason: '保存的额度应为 50000');
    expect(_saved!['billDay'], 5);
    expect(_saved!['dueDay'], 25);
    expect(_saved!['limitGroup'], '中信银行', reason: '共享组名应为银行名');
  });

  testWidgets('选「不共享」则额度/日期留空，组名为空', (tester) async {
    await _size(tester);
    final c = _withCitic();
    await _openForm(tester, c);

    expect(find.text('共享额度'), findsOneWidget);
    // AlertDialog 的取消按钮 = 不共享；表单头部没有"取消"，取最后一个
    await tester.tap(find.text('取消').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(_saved, isNotNull);
    expect(_saved!['limit'], 0, reason: '不共享时额度应为空→0');
    expect(_saved!['billDay'], 0);
    expect(_saved!['dueDay'], 0);
    expect(_saved!['limitGroup'], '', reason: '不共享时组名为空');
  });

  testWidgets('表单不再显示手填的「共用额度组」字段', (tester) async {
    await _size(tester);
    final c = _c(); // 无中信卡，不触发弹窗
    await _openForm(tester, c);
    expect(find.text('共用额度组'), findsNothing, reason: '共享额度组已改为弹窗自动管理，不应再有手填字段');
  });

  testWidgets('无同银行信用卡时不弹窗', (tester) async {
    await _size(tester);
    final c = _c(); // 示例数据没有中信卡
    await _openForm(tester, c);
    expect(find.text('共享额度'), findsNothing, reason: '没有同银行信用卡时不应弹共享询问');
  });

  testWidgets('信用卡编辑页不再显示「计入积分」开关', (tester) async {
    await _size(tester);
    final c = _c();
    await _openForm(tester, c);
    expect(find.text('计入汇丰 Rewards 积分'), findsNothing);
    expect(find.text('计入汇丰 Reward+ 积分'), findsNothing);
    expect(find.text('计入积分的信用卡'), findsNothing,
        reason: '积分来源入口只在 Reward+ 账户编辑里，信用卡表单不应出现');
  });

  testWidgets('Reward+ 账户编辑页显示「计入积分的信用卡」入口', (tester) async {
    await _size(tester);
    final c = _c();
    await _openFormPreset(tester, c, const {
      'type': 'rc',
      'name': 'Reward+',
      'icon': 'svg:star',
    });
    expect(find.text('计入积分的信用卡'), findsOneWidget,
        reason: '积分来源控制已移到 Reward+ 账户编辑页');
  });
}
