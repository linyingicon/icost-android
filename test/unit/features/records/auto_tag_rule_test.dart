import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('P2 F3：多个关键词命中任意即返回标签', () {
    final s = _c().store!;
    final tag = s.addTag('餐饮')!;
    s.setAutoTagRule({
      'id': 'r1',
      'keywords': '午餐, 外卖；咖啡',
      'tagId': tag.id,
      'enabled': true,
    });
    expect(s.matchAutoTags('今天吃了午餐'), contains(tag.id));
    expect(s.matchAutoTags('叫个外卖'), contains(tag.id));
    expect(s.matchAutoTags('COFFEE 时间'), isEmpty, reason: '关键词是中文咖啡，英文不匹配');
    expect(s.matchAutoTags('打车'), isEmpty);
  });

  test('P2 F3：停用规则不命中，删除规则生效', () {
    final s = _c().store!;
    final tag = s.addTag('交通')!;
    s.setAutoTagRule({
      'id': 'r2',
      'keywords': '地铁,公交',
      'tagId': tag.id,
      'enabled': false,
    });
    expect(s.matchAutoTags('坐地铁'), isEmpty, reason: '停用规则不命中');
    s.setAutoTagRule({
      'id': 'r2',
      'keywords': '地铁,公交',
      'tagId': tag.id,
      'enabled': true,
    });
    expect(s.matchAutoTags('坐地铁'), contains(tag.id));
    s.removeAutoTagRule('r2');
    expect(s.matchAutoTags('坐地铁'), isEmpty, reason: '删除后不命中');
  });

  test('P2 F3：记账时备注命中自动打标签', () {
    final s = _c().store!;
    final tag = s.addTag('购物')!;
    s.setAutoTagRule({
      'id': 'r3',
      'keywords': '淘宝,京东',
      'tagId': tag.id,
      'enabled': true,
    });
    final r = s.addRecord({
      'type': 'expense',
      'amount': 100,
      'currency': 'CNY',
      'catId': 'shopping',
      'accountId': 'cmb',
      'note': '在淘宝买东西',
      'date': '2026-12-01T10:00',
    });
    final saved = s.records.firstWhere((x) => x.id == r.id);
    expect(saved.tagIds, contains(tag.id), reason: '自动标签应写入新记录');
  });
}
