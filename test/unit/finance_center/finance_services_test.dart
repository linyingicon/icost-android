import 'package:flutter_test/flutter_test.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/finance_center/domain/anomaly_detector.dart';
import 'package:youshu_app/features/finance_center/domain/bank_import_service.dart';
import 'package:youshu_app/features/finance_center/domain/cashflow_forecast.dart';
import 'package:youshu_app/features/finance_center/domain/debt_service.dart';
import 'package:youshu_app/features/finance_center/domain/financial_advisor.dart';
import 'package:youshu_app/features/finance_center/domain/financial_health_engine.dart';
import 'package:youshu_app/features/finance_center/domain/financial_report_service.dart';
import 'package:youshu_app/features/finance_center/domain/fx_service.dart';
import 'package:youshu_app/features/finance_center/domain/household_service.dart';
import 'package:youshu_app/features/finance_center/domain/net_worth_service.dart';
import 'package:youshu_app/features/finance_center/domain/smart_bookkeeping.dart';
import 'package:youshu_app/features/import_export/domain/usecases/csv_import.dart';

Store _store({
  List<dynamic>? records,
  List<dynamic>? accounts,
  List<dynamic>? periodicBills,
  List<dynamic>? periodic,
  Map<String, dynamic>? settings,
  Map<String, dynamic>? extra,
}) {
  final raw = <String, dynamic>{
    'version': 1,
    'ledger': '默认账本',
    'records': records ?? <dynamic>[],
    'accounts': accounts ??
        <dynamic>[
          <String, dynamic>{
            'id': 'a1',
            'name': '储蓄卡',
            'type': 'fund',
            'currency': 'CNY',
            'balance': 10000,
            'subs': <dynamic>[
              <String, dynamic>{'code': 'CNY', 'balance': 10000}
            ],
          },
          <String, dynamic>{
            'id': 'card1',
            'name': '信用卡',
            'type': 'credit',
            'currency': 'CNY',
            'balance': -1500,
            'limits': <String, dynamic>{'CNY': 20000},
            'billDay': 10,
            'dueDay': 25,
            'subs': <dynamic>[
              <String, dynamic>{'code': 'CNY', 'balance': -1500}
            ],
          },
        ],
    'categories': <dynamic>[
      <String, dynamic>{'id': 'food', 'name': '餐饮', 'type': 'expense'},
      <String, dynamic>{
        'id': 'food_break',
        'name': '早餐',
        'type': 'expense',
        'parentId': 'food'
      },
      <String, dynamic>{'id': 'shopping', 'name': '购物', 'type': 'expense'},
      <String, dynamic>{'id': 'other', 'name': '其他', 'type': 'expense'},
      <String, dynamic>{'id': 'salary', 'name': '工资', 'type': 'income'},
    ],
    'ledgers': <dynamic>[
      <String, dynamic>{'id': 'default', 'name': '默认账本'},
    ],
    'periodicBills': periodicBills ?? <dynamic>[],
    'periodic': periodic ?? <dynamic>[],
    'settings': settings ??
        <String, dynamic>{
          'baseCurrency': 'CNY',
          'rates': <String, dynamic>{'USD': 7.0, 'HKD': 0.9},
        },
    ...?extra,
  };
  final c = AppController()..replaceState(IcostState.fromJson(raw));
  return c.store!;
}

Map<String, dynamic> _rec(
  String id,
  String type,
  double amount,
  String date, {
  String catId = 'food',
  String accountId = 'a1',
  String note = '',
}) =>
    <String, dynamic>{
      'id': id,
      'type': type,
      'amount': amount,
      'currency': 'CNY',
      'catId': catId,
      'accountId': accountId,
      'note': note,
      'date': date,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('个人净资产中心', () {
    test('净资产 = 总资产 - 总负债，含独立债务且资产/负债构成占比为 1', () {
      final store = _store();
      store.addDebtAccount({
        'name': '消费贷',
        'type': 'loan',
        'principalCents': 200000,
        'termMonths': 10,
        'firstDueDate': '2026-12-28',
      });
      final r = NetWorthService.build(store, now: DateTime(2026, 12, 21));
      expect(r.netWorth, closeTo(r.totalAssets - r.totalLiabilities, 0.011));
      expect(r.accountAssets, 10000.0);
      expect(r.accountLiabilities, 1500.0);
      expect(r.standaloneDebt, 2000.0);
      expect(r.totalLiabilities, 3500.0);
      expect(r.netWorth, 6500.0);
      expect(r.assetItems, isNotEmpty);
      expect(r.liabilityItems, isNotEmpty);
      final assetPct = r.assetItems.fold<double>(0, (s, e) => s + e.pct);
      expect(assetPct, closeTo(1.0, 1e-6));
      final liabPct = r.liabilityItems.fold<double>(0, (s, e) => s + e.pct);
      expect(liabPct, closeTo(1.0, 1e-6));
      expect(r.series, isNotEmpty);
    });
  });

  group('未来现金流预测', () {
    test('7/30/90 天：逐日余额、确定性/预测性事件区分、资金缺口识别', () {
      final store = _store(
        accounts: <dynamic>[
          <String, dynamic>{
            'id': 'a1',
            'name': '储蓄卡',
            'type': 'fund',
            'currency': 'CNY',
            'balance': 500,
            'subs': <dynamic>[
              <String, dynamic>{'code': 'CNY', 'balance': 500}
            ],
          },
        ],
        periodicBills: <dynamic>[
          <String, dynamic>{
            'id': 'pb_rent',
            'name': '房租',
            'type': 'expense',
            'amount': 2000,
            'currency': 'CNY',
            'freq': 'month',
            'interval': 1,
            'day': 1,
            'startDate': '2026-01-01',
            'enabled': true,
            'accountId': 'a1',
            'catId': 'shopping',
          },
          <String, dynamic>{
            'id': 'pb_salary',
            'name': '工资',
            'type': 'income',
            'amount': 8000,
            'currency': 'CNY',
            'freq': 'month',
            'interval': 1,
            'day': 25,
            'startDate': '2026-01-25',
            'enabled': true,
            'accountId': 'a1',
            'catId': 'salary',
          },
        ],
      );
      final now = DateTime(2026, 12, 21);

      final f7 = CashflowForecastService.build(store, days: 7, now: now);
      expect(f7.dayList.length, 7);
      expect(f7.startBalance, 500.0);
      // 12-25 工资 +8000（确定性周期收入）
      expect(
          f7.events.any((e) =>
              e.kind == 'periodicBill' &&
              e.certainty == CashflowCertainty.confirmed &&
              e.amount == 8000),
          isTrue);
      expect(f7.firstGapDate, isNull);

      final f30 = CashflowForecastService.build(store, days: 30, now: now);
      expect(f30.dayList.length, 30);
      // 12-25 工资 +8000 → 余额 8500；1-1 房租 -2000 → 6500，不出现缺口
      expect(f30.events.any((e) => e.kind == 'periodicBill' && e.amount == -2000),
          isTrue);
      expect(f30.endBalance, closeTo(6500.0, 0.01));
      expect(f30.minBalance, closeTo(500.0, 0.01));
      // 逐日余额连续：后一天期初 = 前一天期末
      for (var i = 1; i < f30.dayList.length; i++) {
        expect(f30.dayList[i].balanceBefore,
            closeTo(f30.dayList[i - 1].balanceAfter, 1e-6));
      }

      final f90 = CashflowForecastService.build(store, days: 90, now: now);
      expect(f90.dayList.length, 90);
      expect(f90.events.length, greaterThan(f30.events.length));
      expect(f90.endBalance, isNotNull);

      // 缺口：余额不足时 1-1 房租导致预计余额为负
      final poor = _store(
        accounts: <dynamic>[
          <String, dynamic>{
            'id': 'a1',
            'name': '储蓄卡',
            'type': 'fund',
            'currency': 'CNY',
            'balance': 500,
            'subs': <dynamic>[
              <String, dynamic>{'code': 'CNY', 'balance': 500}
            ],
          },
        ],
        periodicBills: <dynamic>[
          <String, dynamic>{
            'id': 'pb_rent',
            'name': '房租',
            'type': 'expense',
            'amount': 2000,
            'currency': 'CNY',
            'freq': 'month',
            'interval': 1,
            'day': 1,
            'startDate': '2026-01-01',
            'enabled': true,
            'accountId': 'a1',
          },
        ],
      );
      final gap = CashflowForecastService.build(poor, days: 30, now: now);
      expect(gap.firstGapDate, DateTime(2027, 1, 1));
      expect(gap.minBalance, closeTo(-1500.0, 0.01));
      expect(gap.gapAmount, closeTo(1500.0, 0.01));

      final snap = CashflowForecastService.snapshotOf(f30);
      expect(snap['days'], 30);
      store.recordCashflowForecast(snap);
      expect(store.cashflowForecasts.length, 1);
    });

    test('纳入贷款还款（债务中心）与订阅扣款，并区分确定性', () {
      final store = _store(
        accounts: <dynamic>[
          <String, dynamic>{
            'id': 'a1',
            'name': '储蓄卡',
            'type': 'fund',
            'currency': 'CNY',
            'balance': 50000,
            'subs': <dynamic>[
              <String, dynamic>{'code': 'CNY', 'balance': 50000}
            ],
          },
        ],
      );
      store.addDebtAccount({
        'name': '车贷',
        'type': 'loan',
        'principalCents': 1200000,
        'annualRatePct': 0,
        'termMonths': 12,
        'method': 'equal_principal',
        'firstDueDate': '2026-12-25',
        'paymentDay': 25,
      });
      store.addSubscription({
        'name': '视频会员',
        'amountCents': 2500,
        'cycle': 'month',
        'nextDate': '2026-12-28',
        'accountId': 'a1',
        'catId': 'shopping',
        'autoPost': false,
      });
      final f =
          CashflowForecastService.build(store, days: 30, now: DateTime(2026, 12, 21));
      expect(f.events.any((e) => e.kind == 'loan' && e.amount < 0), isTrue);
      final subEvent = f.events.where((e) => e.kind == 'subscription').toList();
      expect(subEvent, isNotEmpty);
      expect(subEvent.first.amount, -25.0);
      // 贷款计划属于确定性还款
      expect(f.events.firstWhere((e) => e.kind == 'loan').certainty,
          CashflowCertainty.confirmed);
    });
  });

  group('债务服务中心（等额本金 / 等额本息）', () {
    test('等额本金：每期本金相同、利息逐月递减，总额 = 本金 + 利息', () {
      final debt = <String, dynamic>{
        'id': 'd1',
        'name': '等额本金贷',
        'type': 'loan',
        'principalCents': 1200000,
        'remainingCents': 1200000,
        'annualRatePct': 6.0,
        'termMonths': 12,
        'method': 'equal_principal',
        'startDate': '2026-01-01',
        'firstDueDate': '2026-02-01',
        'paymentDay': 1,
        'status': 'active',
      };
      final rows = DebtService.fullSchedule(debt);
      expect(rows.length, 12);
      expect(rows.every((r) => r.principalCents == 100000), isTrue);
      expect(rows.first.interestCents, 6000); // 1200000 * 6% / 12
      expect(rows.last.interestCents, lessThan(rows.first.interestCents));
      expect(rows.fold<int>(0, (s, r) => s + r.principalCents), 1200000);
      expect(rows.last.remainingCents, 0);
      expect(rows.first.dueDate, DateTime(2026, 2, 1));
    });

    test('自定义还款计划：按用户填写的期次逐行生效', () {
      final store = _store();
      final debt = store.addDebtAccount({
        'name': '自定义借款',
        'type': 'borrow',
        'principalCents': 300000,
        'termMonths': 3,
        'method': 'custom',
        'firstDueDate': '2026-12-01',
        'customSchedule': <dynamic>[
          <String, dynamic>{'dueDate': '2026-12-01', 'paymentCents': 100000, 'principalCents': 100000},
          <String, dynamic>{'dueDate': '2027-01-01', 'paymentCents': 100000, 'principalCents': 100000},
          <String, dynamic>{'dueDate': '2027-02-01', 'paymentCents': 100000, 'principalCents': 100000},
        ],
      });
      final rows = DebtService.fullSchedule(debt);
      expect(rows.length, 3);
      expect(rows.map((e) => e.dueDate).toList(),
          [DateTime(2026, 12, 1), DateTime(2027, 1, 1), DateTime(2027, 2, 1)]);
      expect(rows.last.remainingCents, 0);
    });
  });

  group('AI 智能记账（本地规则解析）', () {
    test('自然语言：金额 / 类型 / 日期 / 商户 / 分类 与重复账单识别', () {
      final store = _store();
      final now = DateTime(2026, 12, 21);
      final d = SmartBookkeeping.parseText(store, '昨天 午饭 32.5元 支付宝', now: now);
      expect(d.type, 'expense');
      expect(d.amountCents, 3250);
      expect(d.amountFound, isTrue);
      expect(d.date, '2026-12-20');
      expect(d.confidence, greaterThan(0.5));

      final income =
          SmartBookkeeping.parseText(store, '收到工资 12000', now: now, forcedType: 'income');
      expect(income.type, 'income');
      expect(income.amountCents, 1200000);
      expect(store.category(income.catId), isNotNull);

      // 无金额文本：不产生金额，交由用户补全
      final empty = SmartBookkeeping.parseText(store, '随便写点什么', now: now);
      expect(empty.amountFound, isFalse);

      // 重复识别：同类型、同金额、相差 ≤ 1 天
      final kept = store.addRecord(_rec(
          'tmp', 'expense', 32.5, '2026-12-20T12:00',
          note: '午饭'));
      final dups = SmartBookkeeping.findDuplicates(store, d);
      expect(dups.length, 1);
      expect(dups.first.recordId, kept.id);
      expect(dups.first.reason, contains('同'));

      // 小票文字解析
      final receipt = SmartBookkeeping.parseReceiptText(
          store, '永辉超市\n2026-12-19 18:32\n苹果 12.50\n牛奶 8.00\n合计 20.50',
          now: now);
      expect(receipt.amountCents, 2050);
      expect(receipt.amountFound, isTrue);
      expect(receipt.date, '2026-12-19');
    });

    test('外部依赖（OCR / 语音）如实标注未集成，不伪造能力', () {
      expect(SmartBookkeepingDependencies.ocrStatus, isNot(isEmpty));
      expect(SmartBookkeepingDependencies.voiceStatus, isNot(isEmpty));
      expect(SmartBookkeepingDependencies.ocrReason, isNotEmpty);
      expect(SmartBookkeepingDependencies.voiceReason, isNotEmpty);
    });
  });

  group('消费异常检测', () {
    test('大额 / 重复扣款 / 周期上涨 / 分类激增 四类检测 + 用户标记', () {
      final now = DateTime(2026, 12, 21);
      final recs = <dynamic>[
        // 大额
        _rec('big', 'expense', 1500, '2026-12-10T10:00', note: '买手机'),
        // 重复扣款：同账户同金额，间隔 4 小时
        _rec('dup1', 'expense', 25, '2026-12-15T10:00', accountId: 'a1', note: '咖啡'),
        _rec('dup2', 'expense', 25, '2026-12-15T14:00', accountId: 'a1', note: '咖啡'),
        // 周期性支出上涨：房租 2000, 2000, 2600
        _rec('rent1', 'expense', 2000, '2026-10-05T09:00', catId: 'shopping', note: '房租'),
        _rec('rent2', 'expense', 2000, '2026-11-05T09:00', catId: 'shopping', note: '房租'),
        _rec('rent3', 'expense', 2600, '2026-12-05T09:00', catId: 'shopping', note: '房租'),
        // 分类激增：food 本月 600，前 3 月各 100
        _rec('pf1', 'expense', 100, '2026-09-08T12:00', catId: 'food', note: '九月餐'),
        _rec('pf2', 'expense', 100, '2026-10-08T12:00', catId: 'food', note: '十月餐'),
        _rec('pf3', 'expense', 100, '2026-11-08T12:00', catId: 'food', note: '十一月餐'),
        _rec('cf1', 'expense', 200, '2026-12-02T12:00', catId: 'food', note: '聚餐一'),
        _rec('cf2', 'expense', 200, '2026-12-03T12:00', catId: 'food', note: '聚餐二'),
        _rec('cf3', 'expense', 200, '2026-12-04T12:00', catId: 'food', note: '聚餐三'),
      ];
      final store = _store(records: recs);
      final list = AnomalyDetector.detect(store, now: now);
      expect(list.any((f) => f.type == AnomalyType.large), isTrue);
      final big = list.firstWhere((f) => f.type == AnomalyType.large);
      expect(big.recordIds, ['big']);
      expect(big.reason, contains('1500'));

      final dup = list.where((f) => f.type == AnomalyType.duplicate).toList();
      expect(dup, isNotEmpty);
      expect(dup.first.recordIds.length, 2);

      final inc = list.where((f) => f.type == AnomalyType.periodicIncrease).toList();
      expect(inc, isNotEmpty);
      expect(inc.first.reason, contains('30.0%'));

      final spike = list.where((f) => f.type == AnomalyType.categorySpike).toList();
      expect(spike, isNotEmpty);
      expect(spike.first.reason, contains('餐饮'));

      // 自定义阈值：调高到 5000 后大额消费不再命中
      store.setAnomalyConfig('largeAmountYuan', 5000);
      final after = AnomalyDetector.detect(store, now: now);
      expect(after.any((f) => f.type == AnomalyType.large), isFalse);

      // 用户标记：标记为正常后不再提示为异常
      store.markAnomaly(inc.first.key, 'normal');
      final marked = AnomalyDetector.detect(store, now: now)
          .firstWhere((f) => f.key == inc.first.key);
      expect(marked.markedNormal, isTrue);
      expect(marked.markedAbnormal, isFalse);
    });
  });

  group('AI 财务顾问（本地规则 + 真实数据）', () {
    test('分析报告含概览与建议；自然语言问答返回数据依据', () {
      final now = DateTime(2026, 12, 21);
      final recs = <dynamic>[
        _rec('inc1', 'income', 8000, '2026-11-05T09:00', catId: 'salary', note: '11月工资'),
        _rec('inc2', 'income', 8000, '2026-12-05T09:00', catId: 'salary', note: '12月工资'),
        _rec('inc3', 'income', 8000, '2026-10-05T09:00', catId: 'salary', note: '10月工资'),
        _rec('e1', 'expense', 3000, '2026-10-08T12:00', catId: 'food', note: '餐饮'),
        _rec('e2', 'expense', 3500, '2026-11-08T12:00', catId: 'food', note: '餐饮'),
        _rec('e3', 'expense', 4000, '2026-12-08T12:00', catId: 'food', note: '餐饮'),
      ];
      final store = _store(records: recs);
      final report = FinancialAdvisor.analyze(store, now: now);
      expect(report.overview, isNotEmpty);
      expect(report.quickStats, isNotEmpty);
      for (final i in report.insights) {
        expect(i.title, isNotEmpty);
        expect(i.suggestion, isNotEmpty);
      }
      final a = FinancialAdvisor.ask(store, '我上个月花了多少？', now: now);
      expect(a.matched, isTrue);
      expect(a.answer, isNotEmpty);
      expect(a.answer, contains('支出'));
      expect(a.dataPoints, isNotEmpty);

      final b = FinancialAdvisor.ask(store, '我的净资产是多少', now: now);
      expect(b.matched, isTrue);
      expect(b.answer, isNotEmpty);
      expect(b.dataPoints, isNotEmpty);
    });
  });

  group('财务健康评分', () {
    test('五维度加权 100 分、公开规则与免责声明、有数据优于无数据', () {
      final empty = _store();
      final r0 = FinancialHealthEngine.evaluate(empty, now: DateTime(2026, 12, 21));
      expect(r0.total, inInclusiveRange(0, 100));
      expect(r0.dimensions.length, 5);
      expect(r0.dimensions.map((d) => d.key).toSet(),
          {'balance', 'saving', 'debt', 'stability', 'structure'});
      final weightSum = r0.dimensions.fold<double>(0, (s, d) => s + d.weight);
      expect(weightSum, closeTo(1.0, 1e-6));
      expect(HealthScoreResult.disclaimer, contains('不是征信评分'));
      for (final d in r0.dimensions) {
        expect(d.rule, isNotEmpty, reason: '必须公开评分规则');
        expect(d.score, inInclusiveRange(0, 100));
      }
      expect(r0.grade, FinancialHealthEngine.gradeOf(r0.total));

      final recs = <dynamic>[
        for (var m = 7; m <= 12; m++)
          _rec('i$m', 'income', 10000, '2026-$m-05T09:00', catId: 'salary', note: '工资'),
        for (var m = 7; m <= 12; m++)
          _rec('e$m', 'expense', 5000, '2026-$m-10T09:00', catId: 'food', note: '生活'),
      ];
      final good = _store(
        records: recs,
        accounts: <dynamic>[
          <String, dynamic>{
            'id': 'a1',
            'name': '储蓄卡',
            'type': 'fund',
            'currency': 'CNY',
            'balance': 200000,
            'subs': <dynamic>[
              <String, dynamic>{'code': 'CNY', 'balance': 200000}
            ],
          },
        ],
      );
      final r1 = FinancialHealthEngine.evaluate(good, now: DateTime(2026, 12, 21));
      expect(r1.total, greaterThan(r0.total));
      expect(r1.month, '2026-12');
      expect(r1.dimOf('saving'), isNotNull);
      expect(r1.dimMap.length, 5);
    });
  });

  group('智能财务报告', () {
    test('月报：收支 / 结余 / 储蓄率 / 分类排行 / Markdown 导出 / 保存', () {
      final store = _store(records: <dynamic>[
        _rec('i1', 'income', 10000, '2026-11-05T09:00', catId: 'salary', note: '工资'),
        _rec('e1', 'expense', 2500, '2026-11-06T12:00', catId: 'food', note: '餐饮'),
        _rec('e2', 'expense', 1500, '2026-11-08T12:00', catId: 'shopping', note: '购物'),
        _rec('t1', 'transfer', 500, '2026-11-09T12:00', catId: 'other', note: '转出'),
      ]);
      final r = FinancialReportService.monthly(store, '2026-11');
      expect(r.kind, 'monthly');
      expect(r.period, '2026-11');
      expect(r.income, 10000.0);
      expect(r.expense, 4000.0);
      expect(r.balance, 6000.0);
      expect(r.savingRate, closeTo(0.6, 1e-6));
      expect(r.topCategories.length, 2);
      expect(r.topCategories.first.name, '餐饮');
      expect(r.topCategories.first.amount, 2500.0);
      expect(r.topCategories.first.pct, closeTo(0.625, 1e-6));
      expect(r.recordCount, 4); // 含 1 笔转账流水，但不计入收支金额

      final md = FinancialReportService.toMarkdown(r);
      expect(md, contains(r.title));
      expect(md, contains('收入'));
      expect(md, contains('储蓄率'));
      expect(md, contains('餐饮'));
      expect(FinancialReportService.fileNameOf(r), 'youshu_report_monthly_2026-11.md');

      final saved = FinancialReportService.save(store, r);
      expect(saved['kind'], 'monthly');
      expect(store.financialReports.length, 1);
      expect(store.financialReports.first['markdown'], contains(r.title));

      // 日报 / 年报 / 统一 build 入口
      final d = FinancialReportService.build(store,
          kind: 'daily', period: '2026-11-06');
      expect(d.kind, 'daily');
      expect(d.expense, 2500.0);
      final y = FinancialReportService.build(store, kind: 'yearly', period: '2026');
      expect(y.kind, 'yearly');
      expect(y.income, 10000.0);
      expect(FinancialReport.kindLabel('daily'), isNotEmpty);
    });
  });

  group('多币种解读（FxService）', () {
    test('新账单使用记账时汇率快照；历史外币账单按当前汇率估算并标注', () {
      final store = _store(records: <dynamic>[
        _rec('old', 'expense', 100, '2026-01-01T10:00', note: '老美元账单'),
      ]);
      store.records.first.raw['currency'] = 'USD';
      // 老数据无 fxRate / fxBaseAmount
      final old = store.records.firstWhere((r) => r.id == 'old');
      final bOld = FxService.breakdown(store, old);
      expect(bOld.code, 'USD');
      expect(bOld.estimated, isTrue);
      expect(bOld.baseAmount, closeTo(700.0, 0.01));

      final rec = store.addRecord(<String, dynamic>{
        'type': 'expense',
        'amount': 100.0,
        'currency': 'USD',
        'catId': 'food',
        'accountId': 'a1',
        'note': '新美元账单',
        'date': '2026-12-10T10:00',
      });
      store.setRateWithHistory('USD', 7.3);
      final bNew = FxService.breakdown(store, rec);
      expect(bNew.estimated, isFalse);
      expect(bNew.rate, 7.0);
      expect(bNew.baseAmount, 700.0);
      expect(bNew.original, 100.0);

      expect(FxService.all(store).any((c) => c.code == 'USD'), isTrue);
      expect(FxService.symbolOf(store, 'USD'), contains('\$'));
      expect(FxService.nameOf(store, 'USD'), isNotEmpty);
      expect(FxService.historyOf(store, 'USD'), isNotEmpty);
    });
  });

  group('银行账单智能导入（BankImportService）', () {
    test('批量智能分类、原子导入、去重、撤销批次', () {
      final store = _store();
      final bills = <CsvBill>[
        CsvBill(
            date: '2026-12-01T08:00',
            type: 'expense',
            amount: 20,
            currency: 'CNY',
            note: '早餐',
            rawType: '支出',
            categoryHint: '餐饮',
            accountHint: '储蓄卡'),
        CsvBill(
            date: '2026-12-02T12:00',
            type: 'expense',
            amount: 45.5,
            currency: 'CNY',
            note: '午餐',
            rawType: '支出',
            categoryHint: '餐饮'),
        CsvBill(
            date: '2026-12-05T09:00',
            type: 'income',
            amount: 8000,
            currency: 'CNY',
            note: '工资',
            rawType: '收入'),
      ];
      final cats = BankImportService.suggestCategories(store, bills);
      expect(cats.length, 3);
      expect(cats[CsvBills.fingerprint(bills[0])], 'food');

      final out = BankImportService.importBills(store, bills: bills);
      expect(out.ok, isTrue);
      expect(out.importedCount, 3);
      expect(store.records.length, 3);
      expect(store.importBatches.length, 1);
      expect(out.batch, isNotNull);
      // 账户匹配：第一笔匹配「储蓄卡」，其余回退首个账户
      expect(out.recordIds.every((id) {
        final r = store.records.firstWhere((e) => e.id == id);
        return r.accountId == 'a1';
      }), isTrue);

      // 重复导入（调用方传入库内已有账单指纹）→ 全部被判重，不新增
      final existing = store.records
          .map((r) =>
              '${r.date.substring(0, 10)}|${r.amount.toStringAsFixed(2)}|${r.note}')
          .toSet();
      final dup = BankImportService.importBills(store,
          bills: bills, existingFingerprints: existing.toList());
      expect(dup.ok, isFalse);
      expect(dup.importedCount, 0);
      expect(store.records.length, 3);
      expect(store.importBatches.length, 1);

      // 撤销批次：记录全部移除，批次标记已撤销
      final removed = BankImportService.undoBatch(store, out.batch!['id'] as String);
      expect(removed, 3);
      expect(store.records, isEmpty);
      expect(store.importBatches.first['undone'], isTrue);
      expect(BankImportService.undoBatch(store, out.batch!['id'] as String), 0);
    });

    test('预校验失败：整批拒绝，不写入任何记录（原子性）', () {
      final store = _store();
      final bills = <CsvBill>[
        CsvBill(
            date: '2026-12-01T08:00',
            type: 'expense',
            amount: 20,
            currency: 'CNY',
            note: '正常一笔',
            rawType: '支出'),
        CsvBill(
            date: '2026-12-01T09:00',
            type: 'expense',
            amount: 0,
            currency: 'CNY',
            note: '非法金额',
            rawType: '支出'),
      ];
      final out = BankImportService.importBills(store, bills: bills);
      expect(out.ok, isFalse);
      expect(store.records, isEmpty);
      expect(store.importBatches, isEmpty);

      final badDate = <CsvBill>[
        CsvBill(
            date: '2026-12',
            type: 'expense',
            amount: 10,
            currency: 'CNY',
            note: '缺日期',
            rawType: '支出'),
      ];
      expect(BankImportService.importBills(store, bills: badDate).ok, isFalse);
      expect(store.records, isEmpty);
    });
  });

  group('家庭收支统计（HouseholdService）', () {
    test('按成员归属统计收入 / 支出，私有账户账单对他人不可见', () {
      final store = _store(records: <dynamic>[
        _rec('r1', 'expense', 100, '2026-12-02T10:00', accountId: 'a1', note: '买菜'),
        _rec('r2', 'income', 5000, '2026-12-05T09:00',
            catId: 'salary', accountId: 'a1', note: '工资'),
      ]);
      final owner = store.addHouseholdMember({'name': '我', 'role': 'owner'});
      final spouse = store.addHouseholdMember({'name': '配偶', 'role': 'member'});
      // 把 r1 归给配偶
      store.records.firstWhere((r) => r.id == 'r1').raw['memberId'] = spouse['id'];
      final stats = HouseholdService.stats(store, '2026-12');
      expect(stats.recordCount, 2);
      expect(stats.totalIncome, 5000.0);
      expect(stats.totalExpense, 100.0);
      final s1 = stats.byMember.firstWhere((m) => m.memberId == spouse['id']);
      expect(s1.expense, 100.0);
      final o1 = stats.byMember.firstWhere((m) => m.memberId == owner['id']);
      expect(o1.income, 5000.0);

      // 私有账户：切换到非所有者后不可见也不可访问
      store.setAccountSharing('a1', scope: 'private', ownerMemberId: owner['id'] as String);
      store.setActiveMember(spouse['id'] as String);
      expect(store.canAccessAccount(store.account('a1')!), isFalse);
      expect(HouseholdService.visibleRecords(store), isEmpty);
      expect(
          HouseholdService.visibleRecords(store, memberId: owner['id'] as String)
              .length,
          2);
    });
  });
}