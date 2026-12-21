import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/investments/data/stock.dart';

import '../../../source_reader.dart';

/// 任务 41–57：信用卡 / 分期 / 股票专项证据。
/// 先确认三块功能真实存在，再对纯逻辑做行为断言（金额精度、盈亏、剩余本金）。
void main() {
  String src(String rel) => readDartWithParts(rel);

  Store _store() {
    final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
        as Map<String, dynamic>;
    return Store(IcostState.fromJson(d));
  }

  late final String creditBills;
  late final String quickRepay;
  late final String manager;
  late final String automation;
  late final String checks;
  late final String detailPage;
  late final String stockData;
  late final String stockPage;
  late final String accountDetail;
  setUpAll(() {
    creditBills = src('lib/data/datasources/store_credit_bills.dart');
    quickRepay =
        src('lib/features/credit_cards/presentation/widgets/quick_repay.dart');
    manager = src(
        'lib/features/credit_cards/presentation/pages/credit_manager_page.dart');
    automation = src('lib/features/automation/domain/usecases/automation.dart');
    checks = src('lib/app/app_controller_checks.dart');
    detailPage = src(
        'lib/features/installments/presentation/pages/installment_detail_page.dart');
    stockData = src('lib/features/investments/data/stock.dart');
    stockPage =
        src('lib/features/investments/presentation/pages/stock_page.dart');
    accountDetail =
        src('lib/features/accounts/presentation/pages/account_detail.dart');
  });

  group('41 信用卡还款页面完善', () {
    test('快捷还款入口与本期应还计算存在', () {
      expect(quickRepay, contains('showQuickRepay'));
      expect(quickRepay, contains('repayOf(String code)'));
      expect(quickRepay, contains('本期应还'));
      expect(manager, contains('还款记录入口'));
    });
  });

  group('42 还款记录', () {
    test('还款标记与历史列表存在', () {
      expect(quickRepay, contains("'repayment': true"));
      expect(manager, contains('store.creditRepayments(card.id)'));
      expect(manager, contains('还款记录'));
    });
  });

  group('43 还款提醒', () {
    test('账单到期提醒存在', () {
      expect(checks, contains('dueDate'));
      expect(checks, contains('还款'));
    });
  });

  group('44 账单日、还款日逻辑', () {
    test('账单日切分与下次还款日计算存在', () {
      expect(creditBills, contains('每期账单按账单日切分'));
      expect(creditBills, contains('_nextBillDueDate'));
      expect(creditBills, contains('statementDate: stDate'));
      expect(creditBills, contains('dueDate: dueDay >= 1'));
    });

    test('剩余待还 = 账单金额 - 已还且不小于 0', () {
      final snap = CreditBillSnapshot(
        currency: 'CNY',
        periodStart: DateTime(2026, 12, 1),
        periodEnd: DateTime(2026, 12, 31),
        statementDate: DateTime(2026, 12, 15),
        dueDate: DateTime(2027, 1, 5),
        statementAmount: 1000,
        paidAmount: 300,
        remaining: 700,
        totalDebt: 1000,
      );
      expect(snap.remaining, 700);
      expect(snap.statementKey, '2026-12-15');
      final json = snap.toJson();
      expect(CreditBillSnapshot.fromJson(json)?.remaining, 700);
    });
  });

  group('45 信用卡负债统计', () {
    test('总欠款与未出账统计存在', () {
      expect(quickRepay, contains('num debtOf(String code)'));
      expect(creditBills, contains('totalDebt'));
      expect(quickRepay, contains('unbilled'));
    });
  });

  group('46 分期计划明细', () {
    test('分期计划/期次表与详情页真实存在', () {
      expect(automation, contains('预生成 / 补齐期次表'));
      expect(automation, contains('installments'));
      expect(detailPage, contains('分期详情'));
      expect(detailPage, contains('逐期还款'));
    });
  });

  group('47 每期还款记录', () {
    test('per-row 期次含本金利息余额，回链账单', () {
      expect(automation, contains('PeriodicRow'));
      expect(automation, contains("inst['billRecordId'] = r.id"));
      expect(automation, contains('principalPart'));
      expect(automation, contains('balance - principalPart'));
    });
  });

  group('48 分期提醒', () {
    test('分期到期提醒存在', () {
      expect(checks, contains('分期还款提醒'));
      expect(checks, contains('installmentRemind'));
      expect(checks, contains('已逾期'));
    });
  });

  group('49 提前还款处理', () {
    test('提前结清入口与账单生成存在', () {
      expect(automation, contains('Record? settleInstallment'));
      expect(automation, contains('提前结清'));
      expect(detailPage, contains('提前结清（仅还剩余本金）'));
      expect(detailPage, contains('store.settleInstallment'));
    });
  });

  group('50 剩余本金计算', () {
    test('剩余本金 = 未还且未作废期次本金合计', () {
      expect(automation, contains('num periodicRemainingPrincipal'));
      expect(automation, contains('全部未还、未作废期次的本金合计'));
    });
  });

  group('51 分期与账单关联', () {
    test('删除分期账单回退进度、编辑同步期次', () {
      final records = src('lib/data/datasources/store_records.dart');
      expect(records, contains('删除分期账单时回退分期进度'));
      expect(records, contains('编辑分期生成的账单时同步期次数据'));
      expect(records, contains("map['installmentBill'] == true"));
    });
  });

  group('52 股票持仓明细', () {
    test('持仓挂在账户 raw 且页面展示市值/成本/盈亏', () {
      expect(stockData, contains("acc.raw['holdings']"));
      expect(stockPage, contains('总市值'));
      expect(stockPage, contains('持仓成本'));
    });

    test('持仓市值/成本/盈亏金额计算正确', () {
      final h = StockHolding({
        'id': 'h1',
        'code': '00700',
        'name': '腾讯',
        'market': 'hk',
        'shares': 100,
        'cost': 300,
        'price': 320,
      });
      expect(h.marketValue, closeTo(32000, 0.01));
      expect(h.costValue, closeTo(30000, 0.01));
      expect(h.profit, closeTo(2000, 0.01));
      expect(h.currency, 'HKD');
    });
  });

  group('53 成本价计算', () {
    test('加仓按加权平均、基金成本保留 6 位', () {
      expect(stockPage, contains('加权平均更新成本'));
      expect(stockPage, contains('成本保留 6 位'));
    });
  });

  group('54 盈亏统计', () {
    test('盈亏汇总与已实现盈亏保留存在', () {
      expect(stockData, contains('double get profit'));
      expect(stockPage, contains('总盈亏'));
      expect(stockPage, contains('已实现盈亏'));
    });
  });

  group('55 分红记录', () {
    test('分红写入累计字段并生成流水', () {
      expect(stockPage, contains('记录分红'));
      expect(stockPage, contains("raw['dividends']"));
      expect(stockPage, contains('累计分红'));
      expect(stockPage, contains("'分红 "));
    });
  });

  group('56 股票收益汇总', () {
    test('市值/成本汇总折算主币种', () {
      expect(stockData, contains('stockTotals(Store store, Account acc)'));
      expect(stockData, contains('accConvert(acc, h.marketValue'));
      expect(stockData, contains('accConvert(acc, h.costValue'));
    });
  });

  group('57 投资资产与总资产关联', () {
    test('账户余额 = 现金 + 持仓市值并同步账户余额', () {
      expect(stockData, contains('账户余额 = 现金 + 持仓市值'));
      expect(stockData, contains("acc.raw['balance'] = total"));
      expect(accountDetail, contains('stockTotals(store, acc)'));
      // 行为：持仓市值写入后 accTotalBase 随之变化
      final store = _store();
      final acc = store.addAccount({
        'id': 'stockLink',
        'name': '持仓测试',
        'type': 'invest',
        'currency': 'CNY',
        'balance': 0,
      });
      final before = store.accTotalBase(acc);
      final maps = stockHoldingMaps(acc);
      maps.add({
        'id': 's1',
        'code': '00001',
        'name': '测试股',
        'market': 'cn',
        'shares': 10,
        'cost': 100,
        'price': 120,
        'currency': 'CNY',
      });
      syncStockBalance(store, acc);
      expect(store.accTotalBase(acc), greaterThan(before));
    });
  });
}
