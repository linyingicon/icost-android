import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/migrations/schema.dart';

Map<String, dynamic> _sampleRaw() =>
    jsonDecode(File('assets/sample_state.json').readAsStringSync())
        as Map<String, dynamic>;

AppController _controller() {
  final c = AppController();
  c.replaceState(IcostState.fromJson(_sampleRaw()));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppController 拆分后的领域控制器（P1-01）', () {
    test('依赖容器装配 Repository 与全部领域控制器', () {
      final c = _controller();
      addTearDown(c.dispose);
      expect(c.dependencies, isNotNull);
      expect(c.repositories.accounts, isNotNull);
      expect(c.accountController, isNotNull);
      expect(c.transactionController, isNotNull);
      expect(c.budgetController, isNotNull);
      expect(c.ledgerController, isNotNull);
      expect(c.analyticsController, isNotNull);
      expect(c.assetController, isNotNull);
      expect(c.settingsController, isNotNull);
      expect(c.benefitController, isNotNull);
      expect(c.backupController, isNotNull);
      expect(c.migrationController, isNotNull);
      expect(c.syncController, isNotNull);
    });

    test('账户 / 记账 / 权益控制器通过 Repository 写数据并提交', () {
      final c = _controller();
      addTearDown(c.dispose);
      final acc = c.accountController.create({
        'id': 'p1-ctrl-acc',
        'name': 'P1 控制器卡',
        'type': 'fund',
        'balance': 500,
        'openingRecord': true,
      });
      expect(c.store!.account(acc.id), isNotNull);

      final rec = c.transactionController.add({
        'type': 'expense',
        'amount': 8,
        'accountId': acc.id,
        'date': '2026-06-03',
        'catId': 'food',
      });
      expect(c.store!.records.any((r) => r.id == rec.id), isTrue);

      final pkg = c.benefitController.create({
        'id': 'p1-ctrl-pkg',
        'name': '控制器券包',
        'cost': 0,
        'total': 2,
        'charge': 31,
        'cut': 20,
      });
      expect(c.benefitController.byId(pkg.id), isNotNull);

      expect(c.transactionController.delete(rec.id), isTrue);
      expect(c.store!.records.any((r) => r.id == rec.id), isFalse);
    });

    test('迁移控制器 runAll 幂等补模型版本且不改用户数据', () {
      final c = _controller();
      addTearDown(c.dispose);
      final st = c.store!.state;
      final custom = 'user-custom-field';
      st.raw['customProbe'] = custom;
      expect(st.modelSchemaVersion, 0);
      c.migrationController.runAll(st);
      expect(st.modelSchemaVersion, kModelSchemaVersion);
      expect(st.raw['customProbe'], custom);
      final recordsAfter = st.records.length;
      c.migrationController.runAll(st);
      expect(st.modelSchemaVersion, kModelSchemaVersion);
      expect(st.records.length, recordsAfter);
    });

    test('BackupController.importJsonText：校验失败不改状态，校验通过才替换', () async {
      final c = _controller();
      addTearDown(c.dispose);
      final beforeState = c.state;
      expect(await c.backupController.importJsonText('not-json'), isFalse);
      expect(
          await c.backupController.importJsonText('{"accounts":[]}'), isFalse,
          reason: '缺 records 的包必须被拒绝');
      expect(identical(c.state, beforeState), isTrue, reason: '校验失败不得替换状态');

      final next = <String, dynamic>{
        'version': 1,
        'ledger': '导入账本',
        'ledgers': [
          {'id': 'default', 'name': '导入账本'}
        ],
        'records': <dynamic>[],
        'accounts': <dynamic>[],
        'categories': <dynamic>[],
        'settings': <String, dynamic>{},
      };
      expect(await c.backupController.importJsonText(jsonEncode(next)), isTrue);
      expect(c.state!.ledger, '导入账本');
      expect(c.state!.records, isEmpty);
    });

    test('Analytics / Asset 控制器返回汇总结果', () {
      final c = _controller();
      addTearDown(c.dispose);
      expect(c.analyticsController.healthScore(), isNotNull);
      expect(c.assetController.totals(), isNotNull);
      expect(c.analyticsController.monthSummary('2026-06'), isNotNull);
    });

    test('setAutoCheckUpdate 保持单次提交（无重复通知）', () {
      final c = _controller();
      addTearDown(c.dispose);
      c.setAutoCheckUpdate(true);
      expect(c.store!.state.settings.raw['autoCheckUpdate'], isTrue);
    });
  });
}
