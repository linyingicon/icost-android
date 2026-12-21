import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Map<String, dynamic> _fixture() =>
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  late Store store;

  setUp(() {
    store = Store(IcostState.fromJson(_fixture()));
  });

  test('新增分类：子类继承父类的类型与图标，同名不同类允许', () {
    final parent = store.addCategory(name: '宠物');
    expect(parent, isNotNull);
    expect(parent!.parentId, isNull);
    final kid = store.addCategory(name: '猫粮', parentId: parent.id);
    expect(kid!.type, parent.type);
    expect(kid.icon, parent.icon);
    expect(
        store.state.categories.where((c) => c.parentId == parent.id).length, 1);
    store.renameCategory(parent.id, '宠物用品');
    expect(store.category(parent.id)!.name, '宠物用品');
  });

  test('删除分类：子类连删，账单改挂兜底分类，不丢记录', () {
    final food = store.category('food');
    expect(food, isNotNull);
    final before = store.state.records.length;
    final spentBefore = store.catMonthSpend('food', '2026-11');
    final ok = store.deleteCategory('food');
    expect(ok, true);
    // category() 找不到时会兜底第一个（与 Web 同款），所以按 id 判断
    expect(store.state.categories.any((c) => c.id == 'food'), false);
    // 早餐是 food 的子类，应一起被删
    expect(store.state.categories.any((c) => c.parentId == 'food'), false);
    expect(store.state.records.length, before);
    // 记录被改挂到 other，原分类不再有任何一笔
    expect(store.state.records.any((r) => r.catId == 'food'), false);
    expect(spentBefore > 0, true);
  });

  test('账本改名：账单与当前账本同步更新', () {
    final layout = store.state.ledgers.first;
    final oldName = layout.name;
    final wasCurrent = store.state.ledger == oldName;
    store.renameLedger(layout.id, '日常');
    expect(store.state.ledgers.first.name, '日常');
    expect(
        store.state.records.any((r) => '${r.raw['ledger']}' == oldName), false);
    if (wasCurrent) expect(store.state.ledger, '日常');
    expect(store.ledgerCount('日常') > 0, true);
  });

  test('删除账本：账单搬到另一个账本，最后一个不允许删', () {
    final target = store.state.ledgers.first;
    final targetName = target.name;
    final before = store.state.records.length;
    expect(store.deleteLedger(target.id), true);
    expect(store.state.ledgers.length >= 1, true);
    expect(store.state.records.length, before);
    expect(store.state.records.any((r) => '${r.raw['ledger']}' == targetName),
        false);
    expect(store.deleteLedger(store.state.ledgers.first.id), false);
  });

  test('标签：重复名拒绝，删除会从账单上摘掉', () {
    expect(store.addTag('出差'), isNotNull);
    expect(store.addTag('出差'), isNull);
    final tag = store.state.tags.firstWhere((t) => t.name == '出差');
    final rec = store.state.records.first;
    final ids =
        (rec.raw['tagIds'] as List?) ?? (rec.raw['tagIds'] = <dynamic>[]);
    ids.add(tag.id);
    expect(store.removeTag(tag.id), true);
    expect(store.state.tags.any((t) => t.id == tag.id), false);
    expect((rec.raw['tagIds'] as List).contains(tag.id), false);
  });

  test('模板：新增后可读，按 id 删除', () {
    final t = store.addTemplate({
      'id': 'tpl1',
      'name': '早餐',
      'amount': 18,
      'catId': 'food',
      'accountId': 'alipay'
    });
    expect(t, isNotNull);
    expect(store.state.templates.length, 1);
    expect(store.removeTemplate('tpl1'), true);
    expect(store.state.templates.length, 0);
    expect(store.removeTemplate('tpl1'), false);
  });

  test('外观：theme 写入后随 toJson 一起落盘', () {
    store.state.raw['theme'] = 'dark';
    final json = store.state.toJson();
    expect(json['theme'], 'dark');
    expect(
        IcostState.fromJson(
                jsonDecode(jsonEncode(json)) as Map<String, dynamic>)
            .theme,
        'dark');
  });
}
