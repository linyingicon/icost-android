import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Map<String, dynamic> _fixture() =>
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('补齐老账单缺失的币种 / 收支预算标记', () {
    final raw = _fixture();
    // 造一条缺币种、缺统计标记的老账单
    raw['records'].add(<String, dynamic>{
      'id': 'legacy-1',
      'type': 'expense',
      'amount': 99,
      'catId': 'food',
      'accountId': 'alipay',
      'date': '2024-01-01T10:00',
    });
    final store = Store(IcostState.fromJson(raw));
    final rec =
        store.currentLedgerRecords().firstWhere((r) => r.id == 'legacy-1');

    expect(rec.raw.containsKey('currency'), isFalse);
    expect(rec.raw.containsKey('excludeFromStats'), isFalse);

    final changed = store.normalizeRulesToCurrent();
    expect(changed, isTrue);

    final after =
        store.currentLedgerRecords().firstWhere((r) => r.id == 'legacy-1');
    expect('${after.raw['currency']}'.isNotEmpty, isTrue);
    expect(after.raw['excludeFromStats'], false);
    expect(after.raw['excludeFromBudget'], false);
  });

  test('转账老账单默认不计收支 / 不计预算', () {
    final raw = _fixture();
    raw['records'].add(<String, dynamic>{
      'id': 'legacy-tr',
      'type': 'transfer',
      'amount': 50,
      'catId': 'transfer',
      'accountId': 'alipay',
      'toAccountId': 'cmb',
      'date': '2024-01-01T10:00',
    });
    final store = Store(IcostState.fromJson(raw));
    store.normalizeRulesToCurrent();
    final tr =
        store.currentLedgerRecords().firstWhere((r) => r.id == 'legacy-tr');
    expect(tr.raw['excludeFromStats'], true);
    expect(tr.raw['excludeFromBudget'], true);
  });

  test('规范化幂等：第二次调用不再改动', () {
    final store = Store(IcostState.fromJson(_fixture()));
    // 先把已有账单的字段补全
    store.normalizeRulesToCurrent();
    final second = store.normalizeRulesToCurrent();
    expect(second, isFalse, reason: '已经规范化的不应再报告改动');
  });

  test('系统账单被补为不计收支 / 不计预算', () {
    final raw = _fixture();
    raw['records'].add(<String, dynamic>{
      'id': 'legacy-sys',
      'type': 'income',
      'amount': 10,
      'catId': 'other',
      'note': '余额调整',
      'accountId': 'alipay',
      'date': '2024-01-01T10:00',
      'extra': {'adjustment': true},
    });
    final store = Store(IcostState.fromJson(raw));
    store.normalizeRulesToCurrent();
    final sys =
        store.currentLedgerRecords().firstWhere((r) => r.id == 'legacy-sys');
    expect(sys.raw['excludeFromStats'], true);
    expect(sys.raw['excludeFromBudget'], true);
  });

  test('恢复 / 导入的老数据会自动按最新规则规范化', () {
    final raw = _fixture();
    raw['records'].add(<String, dynamic>{
      'id': 'restored-legacy',
      'type': 'expense',
      'amount': 77,
      'catId': 'food',
      'accountId': 'alipay',
      'date': '2023-05-01T10:00',
    });
    final c = AppController();
    c.replaceState(IcostState.fromJson(raw));
    final rec = c.store!
        .currentLedgerRecords()
        .firstWhere((r) => r.id == 'restored-legacy');
    expect('${rec.raw['currency']}'.isNotEmpty, isTrue, reason: '恢复的老账单应被补齐币种');
    expect(rec.raw['excludeFromStats'], false, reason: '恢复的老账单应被补齐统计标记');
    expect(c.store!.state.raw['ruleSchemaVersion'], 8,
        reason: '应记录已同步的规则版本（当前 v8，含 2027 内地加码重算）');
  });

  test('不覆盖用户已有的币种与统计设定', () {
    final raw = _fixture();
    raw['records'].add(<String, dynamic>{
      'id': 'legacy-custom',
      'type': 'expense',
      'amount': 20,
      'currency': 'HKD',
      'catId': 'food',
      'accountId': 'alipay',
      'date': '2024-01-01T10:00',
      'excludeFromStats': true,
      'excludeFromBudget': true,
    });
    final store = Store(IcostState.fromJson(raw));
    store.normalizeRulesToCurrent();
    final c =
        store.currentLedgerRecords().firstWhere((r) => r.id == 'legacy-custom');
    expect(c.raw['currency'], 'HKD');
    expect(c.raw['excludeFromStats'], true);
    expect(c.raw['excludeFromBudget'], true);
  });

  test('v5 老数据启动时清理误算到系统账单上的 RC 积分', () {
    final raw = _fixture();
    raw['ruleSchemaVersion'] = 5;
    raw['records'].add(<String, dynamic>{
      'id': 'legacy-balance-adj',
      'type': 'expense',
      'amount': 1000,
      'currency': 'HKD',
      'catId': '',
      'accountId': 'pulse',
      'note': '余额调整',
      'rcAccountId': 'rc',
      'rcPoints': 4.0,
      'rcStatus': 'pending',
    });
    final c = AppController();
    c.replaceState(IcostState.fromJson(raw));
    // 版本已升级到 v8，触发迁移
    expect(c.store!.state.raw['ruleSchemaVersion'], 8);
    final adj =
        c.store!.records.firstWhere((r) => r.id == 'legacy-balance-adj');
    expect(adj.raw.containsKey('rcAccountId'), isFalse,
        reason: '启动时迁移应清掉系统账单上误算的积分字段');
    expect(adj.raw.containsKey('rcPoints'), isFalse);
  });
}
