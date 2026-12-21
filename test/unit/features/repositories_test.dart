import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/core/errors/app_exception.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/repositories/repositories.dart';
import 'package:youshu_app/data/datasources/store.dart';

IcostState _sample() => IcostState.fromJson(
    jsonDecode(File('assets/sample_state.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Store store;
  late AppRepositories repos;

  setUp(() {
    store = Store(_sample());
    repos = AppRepositories(storeProvider: () => store);
  });

  group('AccountRepository', () {
    test('创建 / 更新 / 查询', () {
      final a = repos.accounts.create({
        'id': 'p1-acc',
        'name': 'P1 测试卡',
        'type': 'fund',
        'balance': 100,
        'openingRecord': true,
      });
      expect(a.name, 'P1 测试卡');
      expect(store.account(a.id), isNotNull);
      expect(repos.accounts.list().any((x) => x.id == a.id), isTrue);
      expect(repos.accounts.update(a.id, {'name': '改名卡'}), isTrue);
      expect(store.account(a.id)!.name, '改名卡');
      expect(repos.accounts.update('missing-id', {'name': 'x'}), isFalse);
      expect(repos.accounts.byId('missing-id'), isNull);
    });
  });

  group('TransactionRepository', () {
    test('新增 / 更新 / 删除 / 月度汇总', () {
      final acc = repos.accounts
          .list()
          .firstWhere((a) => a.type == 'fund' && a.selectable);
      final before = repos.transactions.all().length;
      final r = repos.transactions.add({
        'type': 'expense',
        'amount': 12.5,
        'accountId': acc.id,
        'date': '2026-06-01',
        'catId': 'food',
        'note': 'P1 测试流水',
      });
      expect(repos.transactions.all().length, before + 1);
      expect(r.amount, 12.5);
      expect(repos.transactions.monthSummary('2026-06'), isNotNull);
      expect(repos.transactions.summaryOf([r]), isNotNull);

      final upd = repos.transactions.update(r.id, {'note': '改了备注'});
      expect(upd, isNotNull);
      expect(upd!.note, '改了备注');

      expect(repos.transactions.delete(r.id), isTrue);
      expect(repos.transactions.all().length, before);
    });
  });

  group('Ledger / Budget / Category / Asset / Settings 仓库', () {
    test('账本：创建后可切换、可查询记录数', () {
      final l = repos.ledgers.create('P1新账本');
      expect(l, isNotNull);
      expect(repos.ledgers.list().any((x) => x.name == 'P1新账本'), isTrue);
      repos.ledgers.select('P1新账本');
      expect(repos.ledgers.current, 'P1新账本');
      expect(repos.ledgers.countOf('P1新账本'), 0);
    });

    test('预算：设置月预算总额写入 budget 分区', () {
      repos.budgets.setMonthlyTotal(1234.5);
      final raw = store.state.raw['budget'] as Map;
      expect(raw['monthly'], 1234.5);
      expect(repos.budgets.monthSpend('2026-06'), isA<double>());
    });

    test('分类：创建与查询', () {
      final c = repos.categories.create(name: 'P1分类', type: 'expense');
      expect(c, isNotNull);
      expect(repos.categories.list().any((x) => x.name == 'P1分类'), isTrue);
    });

    test('资产：汇总返回非空对象，净资产可计算', () {
      final totals = repos.assets.totals();
      expect(totals.net, isA<double>());
      expect(repos.assets.liquidTotal(), isA<double>());
      expect(repos.assets.healthCheck(), isA<List>());
      expect(repos.assets.categoryBreakdown('2026-06'), isA<List>());
    });

    test('设置：读写安全快照与资料名', () {
      repos.settings.setProfileName('测试昵称');
      expect(store.state.profile.name, '测试昵称');
      final snap = repos.settings.securitySnapshot();
      expect(snap, isA<Map<String, dynamic>>());
    });
  });

  group('BenefitRepository', () {
    test('创建券包（成本可为 0）并查询净赚 / 剩余成本', () {
      final p = repos.benefits.create({
        'id': 'p1-benefit',
        'name': '免费领券包',
        'cost': 0,
        'total': 5,
        'charge': 31,
        'cut': 20,
      });
      expect(p.id, 'p1-benefit');
      expect(repos.benefits.byId('p1-benefit')!.cost, 0);
      expect(repos.benefits.remainingCost(p), 0);
      expect(repos.benefits.net('p1-benefit'), 0);
    });

    test('数据层 StateError 归类为 ValidationException（统一错误处理）', () {
      expect(
        () => repos.benefits.recordPurchase(
            packageId: 'not-exist', accountId: 'x', date: '2026-06-01'),
        throwsA(isA<ValidationException>()),
      );
    });
  });

  group('BackupRepository 与事务', () {
    test('备份完整性校验：合法 JSON 保留未知字段，缺 records / 类型错拒绝', () {
      final ok = repos.backups.decodeValidatedPayload(
          jsonEncode({'records': [], 'accounts': [], 'futureField': 1}));
      expect(ok, isNotNull);
      expect(ok!.raw['futureField'], 1);

      expect(repos.backups.decodeValidatedPayload('not-json'), isNull);
      expect(repos.backups.decodeValidatedPayload('{"accounts":[]}'), isNull,
          reason: '缺 records 必须拒绝');
      expect(
          repos.backups.decodeValidatedPayload('{"records":"oops"}'), isNull);
      expect(
          repos.backups
              .decodeValidatedPayload('{"records":[],"accounts":"oops"}'),
          isNull);
      expect(repos.backups.decodeValidatedPayload(null), isNull);
    });

    test('事务回滚把受影响分区恢复到开始前', () {
      final before = (store.state.raw['accounts'] as List).length;
      final tx =
          repos.transactionsScope.begin('rollback-test', const ['accounts']);
      store.state.raw['accounts'] = <dynamic>[];
      expect((store.state.raw['accounts'] as List), isEmpty);
      tx.rollback();
      expect((store.state.raw['accounts'] as List).length, before);
    });

    test('runInTransaction 异常时回滚并继续抛出', () {
      final before = (store.state.raw['records'] as List).length;
      expect(
        () => repos.runInTransaction('fail-test', const ['records'], () {
          store.state.raw['records'] = <dynamic>[];
          throw StateError('boom');
        }),
        throwsStateError,
      );
      expect((store.state.raw['records'] as List).length, before);
    });

    test('runInTransaction 成功提交保留改动', () {
      repos.runInTransaction('ok-test', const ['budget'], () {
        store.state.raw['budget'] = <String, dynamic>{'monthly': 999};
      });
      expect((store.state.raw['budget'] as Map)['monthly'], 999);
    });
  });
}
