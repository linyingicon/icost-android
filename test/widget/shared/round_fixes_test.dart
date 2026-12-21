import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';
import 'package:youshu_app/features/categories/presentation/pages/categories_page.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

Future<void> _size(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

void main() {
  fixedMonth = '2026-11'; // 示例数据固定在 2026-11
  testWidgets('记账时选账本，记录里存的是账本名', (tester) async {
    await _size(tester);
    final c = _c();
    // 示例数据里「旅行账本」是封账状态，封账账本不允许在记账时选择；
    // 本用例只验证账本名保存口径，先解封再选。
    for (final l in c.store!.state.ledgers) {
      if (l.name == '旅行账本') l.raw.remove('closed');
    }
    c.store!.addLedger('旅行账本');
    await tester.pumpWidget(
        MaterialApp(home: EditorPage(controller: c, defaultMonth: nowMonth())));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.text('默认账本').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('选择账本'), findsOneWidget);
    await tester.tap(find.text('旅行账本'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 顶部按钮显示账本名（此前会写成 id）
    expect(find.text('旅行账本'), findsOneWidget);

    await tester.tap(find.text('7'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));

    // 记录按日期插入，不能只看 last；确认存在一条账本名为「旅行账本」的新记录
    final hit =
        c.store!.state.records.where((r) => r.ledger == '旅行账本').toList();
    expect(hit, isNotEmpty,
        reason:
            '新记录账本字段应为「旅行账本」，实际全部为 ${c.store!.state.records.map((r) => r.ledger).toSet()}');
  });

  testWidgets('点账单记录打开账单详情', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: BillsPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.text('早餐').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 500));

    expect(find.text('账单详情'), findsOneWidget);
    expect(find.text('快捷操作'), findsOneWidget);
    expect(find.text('基本信息'), findsOneWidget);
    expect(find.text('金额'), findsOneWidget);
    expect(find.text('账本'), findsOneWidget);
  });

  testWidgets('点二级分类进入可调色编辑页', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: CategoriesPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.text('早餐'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    expect(find.text('编辑分类'), findsOneWidget);
    // 「颜色」「图标」分组标题已按要求去掉，改为直接展示单行色块滑块与内嵌图标选择器
    expect(find.text('输入关键词'), findsOneWidget);
    // 底部操作按钮已移除，改为选中后由顶部保存统一生效
    expect(find.text('设为图标'), findsNothing);
    expect(find.text('添加为二级分类'), findsNothing);
  });
}

// —— v1.5.5 模板 & 类型切换 & 账单右对齐回归 ——

// 上面 main() 已闭合，这里用独立 main2 不行；改为在原有 main 内追加需重写，
// 故新建独立测试文件 account_template_test.dart（见下）。
