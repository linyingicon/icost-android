import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/features/records/presentation/pages/record_detail_page.dart';

AppController _controller() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<AppController> _openDetail(WidgetTester t, {String id = 'r001'}) async {
  final c = _controller();
  await t.pumpWidget(
      MaterialApp(home: RecordDetailPage(controller: c, recordId: id)));
  await t.pumpAndSettle(const Duration(milliseconds: 200));
  return c;
}

Record _rec(AppController c) =>
    c.store!.state.records.firstWhere((r) => r.id == 'r001');

void main() {
  testWidgets('分类/账户/标签点击就地弹层，不跳完整编辑页', (tester) async {
    await _openDetail(tester);
    expect(find.text('账单详情'), findsOneWidget);
    expect(find.byType(EditorPage), findsNothing);

    await tester.tap(find.text('分类'));
    await tester.pumpAndSettle();
    expect(find.text('选择分类'), findsOneWidget);
    expect(find.byType(EditorPage), findsNothing);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    expect(find.text('选择账户'), findsOneWidget);
    expect(find.byType(EditorPage), findsNothing);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('标签'));
    await tester.pumpAndSettle();
    expect(find.text('选择标签'), findsOneWidget);
    expect(find.byType(EditorPage), findsNothing);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
  });

  testWidgets('账户就地选择后写回记录', (tester) async {
    final c = await _openDetail(tester);
    final cur = _rec(c).accountId;
    final target = c.store!.state.accounts.firstWhere((a) =>
        a.id != cur &&
        !a.hidden &&
        a.selectable &&
        a.type != 'rc' &&
        a.type != 'receivable' &&
        a.type != 'payable');
    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(target.name));
    await tester.pumpAndSettle();
    expect(_rec(c).accountId, target.id, reason: '点选账户后应直接写回原账单');
  });

  testWidgets('标签就地多选后写回记录', (tester) async {
    final c = await _openDetail(tester);
    final tag =
        c.store!.state.tags.firstWhere((t) => !_rec(c).tagIds.contains(t.id));
    await tester.tap(find.text('标签'));
    await tester.pumpAndSettle();
    // 标签名可能与备注内容重复，取最后一个（弹层内的标签行）点选
    await tester.tap(find.text(tag.name).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(_rec(c).tagIds, contains(tag.id), reason: '勾选标签后应写回');
  });

  testWidgets('分类就地选择二级后写回记录', (tester) async {
    final c = await _openDetail(tester);
    // 先点一个有二级分类的一级分类（餐饮），展开二级面板
    await tester.tap(find.text('分类'));
    await tester.pumpAndSettle();
    expect(find.text('选择分类'), findsOneWidget);
    // 当前 r001 是 food_break（餐饮的二级），面板应已展开
    final sub = c.store!.state.categories
        .firstWhere((x) => x.parentId == 'food' && x.id != 'food_break');
    await tester.tap(find.text(sub.name));
    await tester.pumpAndSettle();
    expect(_rec(c).catId, sub.id, reason: '点选二级分类后应写回');
  });

  testWidgets('余额调整账单：类型是名字本身，只有金额和日期可改', (tester) async {
    final c = _controller();
    final acc = c.store!.account('alipay') ?? c.store!.state.accounts.first;
    final rec = c.store!.addBalanceAdjustment(acc, 'CNY', 500)!;
    await tester.pumpWidget(
        MaterialApp(home: RecordDetailPage(controller: c, recordId: rec.id)));
    await tester.pumpAndSettle();

    // 类型标签就是「余额调整」，不再显示支出/收入分类
    expect(find.text('类型'), findsOneWidget);
    expect(find.text('分类'), findsNothing);

    // 退款 / 存模板 / 标签 / 账本 / 状态 全部隐藏
    expect(find.text('申请退款'), findsNothing);
    expect(find.text('存为模板'), findsNothing);
    expect(find.text('编辑'), findsNothing);
    expect(find.text('标签'), findsNothing);
    expect(find.text('账本'), findsNothing);
    expect(find.text('状态'), findsNothing);

    // 分类 / 账户 / 备注 不可点
    await tester.tap(find.text('账户'));
    await tester.pumpAndSettle();
    expect(find.text('选择账户'), findsNothing);

    // 金额仍可修改
    await tester.tap(find.text('金额'));
    await tester.pumpAndSettle();
    expect(find.text('修改金额'), findsOneWidget);
  });
}
