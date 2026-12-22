import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

/// 回归：v1.6.6 转账换汇损益单曾漏写 id，导致账单列表能看到、
/// 但点进去按 id 查不到（详情页显示「账单不存在」）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AppController buildController() {
    final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
        as Map<String, dynamic>;
    final c = AppController();
    c.replaceState(IcostState.fromJson(d));
    return c;
  }

  test('跨币转账生成的换汇损益单带唯一 id 且进入索引', () {
    final s = buildController().store!;
    final cny = s.state.accounts.firstWhere((a) => a.currency == 'CNY');
    final hkd = s.state.accounts.firstWhere((a) => a.currency == 'HKD');

    final t = s.addRecord({
      'type': 'transfer',
      'amount': 1000,
      'currency': 'CNY',
      'accountId': cny.id,
      'toAccountId': hkd.id,
      'toCurrency': 'HKD',
      // 人为抬高实际到账制造汇兑收益
      'toAmount': 1300,
      'date': '2026-12-22T14:00',
      'note': '购汇测试',
      'ledger': s.state.ledger,
      'fee': 0,
      'discount': 0,
      'tagIds': <String>[],
    });

    final fx = s.state.records
        .where((r) => r.companionOf == t.id && r.raw['fxPnl'] == true)
        .toList();
    expect(fx, isNotEmpty, reason: '应生成汇兑损益单');
    for (final r in fx) {
      expect(r.id, isNotEmpty, reason: '损益单必须有 id');
      expect(s.index.byId[r.id], isNotNull, reason: '损益单必须进入 id 索引');
    }
  });

  test('repairMissingRecordIds 给历史空 id 账单补不重复的 id', () {
    final c = buildController();
    final s = c.store!;
    final list = s.state.raw['records'] as List;
    list.add(<String, dynamic>{
      // 模拟 v1.6.6 漏 id 的换汇损失单
      'type': 'expense',
      'amount': 8.8,
      'currency': 'CNY',
      'catId': 'other',
      'note': '换汇损失',
      'date': '2026-12-22T14:00',
      'companionOf': 'whatever',
      'fxPnl': true,
      'noBalance': true,
    });
    s.markRecordsChanged();

    final fixed = s.repairMissingRecordIds();
    expect(fixed, greaterThanOrEqualTo(1));

    final ids = s.state.records.map((r) => r.id).toList();
    expect(ids.any((id) => id.isEmpty), isFalse);
    expect(ids.toSet().length, ids.length, reason: '补的 id 不能与已有 id 重复');

    // 幂等：再跑一次不改动
    expect(s.repairMissingRecordIds(), 0);
  });

  test('空 id 损益单修复并序列化重载后仍可按 id 定位', () {
    final c = buildController();
    final s = c.store!;
    (s.state.raw['records'] as List).add(<String, dynamic>{
      'type': 'income',
      'amount': 6.6,
      'currency': 'CNY',
      'catId': 'other_i',
      'note': '换汇收益',
      'date': '2026-12-22T14:00',
      'fxPnl': true,
      'noBalance': true,
    });
    s.repairMissingRecordIds();
    final newId = s.state.records.firstWhere((r) => r.note == '换汇收益').id;

    final json =
        jsonDecode(jsonEncode(s.state.toJson())) as Map<String, dynamic>;
    final c2 = AppController();
    c2.replaceState(IcostState.fromJson(json));
    final s2 = c2.store!;
    expect(s2.index.byId[newId], isNotNull);
  });
}
