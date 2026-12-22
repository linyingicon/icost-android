import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/automation/presentation/pages/arrivals_page.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(390, 1400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(() => t.view.reset());
}

List<String> _overflows(WidgetTester t) {
  final out = <String>[];
  while (true) {
    final e = t.takeException();
    if (e == null) break;
    final s = e.toString();
    if (s.contains('overflowed by') || s.contains('RenderFlex')) {
      out.add(s.split('\n').first);
    }
  }
  return out;
}

void main() {
  testWidgets('转账副标题账户名很长时不溢出，到账提示仍可见', (tester) async {
    _size(tester);
    final c = _c();
    final s = c.store!;
    final accs = s.state.accounts.where((a) => !a.hidden).toList();
    // 造两个超长账户名，复现「转出卡 → 转入卡」拼接冲出卡片
    final from = accs[0];
    final to = accs.length > 1 ? accs[1] : accs[0];
    from.raw['name'] = '众安银行储蓄卡港币账户长期闲置专用卡';
    to.raw['name'] = '邮储银行储蓄卡人民币主卡长期绑定账户';
    s.addRecord({
      'type': 'transfer',
      'amount': 598,
      'currency': from.currency,
      'date': '2026-12-22T16:33',
      'ledger': s.state.ledger,
      'accountId': from.id,
      'toAccountId': to.id,
      'pendingTransfer': true,
      'transferExpectedAt': '2027-01-10',
    });
    await tester.pumpWidget(MaterialApp(home: ArrivalsPage(controller: c)));
    await tester.pumpAndSettle();
    expect(_overflows(tester), isEmpty, reason: '待到账列表不应出现文字溢出');
    // 右侧到账提示固定显示，未被长文本挤出屏幕
    expect(find.textContaining('还有 '), findsWidgets);
  });

  testWidgets('折叠状态写入 settings 并在重建页面后恢复', (tester) async {
    _size(tester);
    final c = _c();
    final s = c.store!;
    final day = '2026-11-15';
    s.state.settings.billsCollapsedDays = <String>[];
    await tester.pumpWidget(MaterialApp(home: BillsPage(controller: c)));
    await tester.pumpAndSettle();

    // 直接验证持久化读写与默认值
    expect(s.state.settings.billsCollapsedDays, isEmpty);
    s.state.settings.billsCollapsedDays = <String>[day];
    expect(s.state.settings.billsCollapsedDays, contains(day));
    c.commit();
    await tester.pumpAndSettle();

    // 真正重建页面：initState 应从 settings 恢复折叠集合，
    // 该日的账单行明细不再显示（示例数据 2026-11-15 有账单）。
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(MaterialApp(home: BillsPage(controller: c)));
    await tester.pumpAndSettle();
    expect(c.store!.state.settings.billsCollapsedDays, contains(day),
        reason: '重建后应保留已折叠日期');
    // 折叠的日期行仍显示汇总，但明细被收起：注入一笔该日账单验证不显示其备注
    final probe = s.addRecord({
      'type': 'expense',
      'amount': 12.34,
      'currency': 'CNY',
      'date': day,
      'ledger': s.state.ledger,
      'catId': 'food',
      'note': '折叠日探针账单',
    });
    await tester.pumpAndSettle();
    expect(find.text('折叠日探针账单'), findsNothing,
        reason: '已折叠日期的明细不应展开');
    s.deleteRecord(probe.id);
  });
}
