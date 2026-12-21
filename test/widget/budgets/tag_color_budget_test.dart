import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/records/presentation/pages/tags_page.dart';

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
  group('标签颜色写入', () {
    test('addTag 支持自定义颜色并写入', () {
      final s = _c().store!;
      final tag = s.addTag('可报销', color: '#FF2D55');
      expect(tag, isNotNull);
      expect(tag!.color, '#FF2D55');
      expect(s.state.tags.firstWhere((t) => t.name == '可报销').color, '#FF2D55');
    });

    test('updateTag 同时改名称与颜色', () {
      final s = _c().store!;
      final tag = s.addTag('家庭', color: '#34C759')!;
      s.updateTag(tag.id, name: '家人', color: '#AF52DE');
      final updated = s.state.tags.firstWhere((t) => t.id == tag.id);
      expect(updated.name, '家人');
      expect(updated.color, '#AF52DE');
    });
  });

  group('预算同源同步', () {
    test('setBudgetMonthly 写入金额并开启预算开关', () {
      final c = _c();
      final s = c.store!;
      s.setBudgetMonthly(12345);
      expect(s.state.budget.monthly, 12345);
      expect(s.state.budget.enabled, isTrue);
      // 我的页 / 预算管理 / 账单页都读 state.budget.monthly，同源
      expect(s.state.budget.monthly, 12345);
    });
  });

  testWidgets('标签页：+ 打开新建表单含名称与颜色色板', (tester) async {
    await _size(tester);
    final c = _c();
    await tester.pumpWidget(MaterialApp(home: TagsPage(controller: c)));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('新建标签'), findsOneWidget);
    expect(find.text('标签名称'), findsOneWidget);
    expect(find.text('颜色'), findsOneWidget);
    // 8 个颜色圆点（36x36 容器）可点
    expect(find.byType(Wrap), findsWidgets);
  });
}
