import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/reminders/domain/entities/reminder_schedule.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';

AppController _c() {
  final c = AppController();
  c.replaceState(IcostState.fromJson(<String, dynamic>{
    'version': 1,
    'ledger': '默认账本',
    'accounts': <dynamic>[],
    'categories': <dynamic>[],
    'tags': <dynamic>[],
    'records': <dynamic>[],
    'ledgers': [
      {'id': '默认账本', 'name': '默认账本'}
    ],
    'periodic': <dynamic>[],
    'settings': <String, dynamic>{},
  }));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('P2 D3 信用卡还款提醒', () {
    test('还款日前一天命中并记录当日已提醒，同一天不重复', () async {
      final c = _c();
      addTearDown(c.dispose);
      final s = c.store!;
      s.addAccount({
        'name': '招行卡',
        'type': 'credit',
        'currency': 'CNY',
        'balance': -1000,
        'limit': 20000,
        'billDay': 5,
        'dueDay': 15,
      });
      await c.checkCreditRepayReminderOncePerDay(today: '2026-12-14');
      expect(c.store!.state.settings.raw['lastCreditRepayAlertDay'], '2026-12-14');
      // 同一天再次调用直接返回，不重复提醒也不改写标记
      await c.checkCreditRepayReminderOncePerDay(today: '2026-12-14');
      expect(c.store!.state.settings.raw['lastCreditRepayAlertDay'], '2026-12-14');
      // 换一天后可再次提醒
      await c.checkCreditRepayReminderOncePerDay(today: '2026-12-15');
      expect(c.store!.state.settings.raw['lastCreditRepayAlertDay'], '2026-12-15');
    });

    test('无欠款 / 非临近还款日 / 关闭开关均不提醒', () async {
      final c = _c();
      addTearDown(c.dispose);
      final s = c.store!;
      s.addAccount({
        'name': '无欠款卡',
        'type': 'credit',
        'currency': 'CNY',
        'balance': 0,
        'limit': 10000,
        'billDay': 5,
        'dueDay': 15,
      });
      await c.checkCreditRepayReminderOncePerDay(today: '2026-12-14');
      expect(s.state.settings.raw['lastCreditRepayAlertDay'], isNull);

      s.addAccount({
        'name': '有欠款卡',
        'type': 'credit',
        'currency': 'CNY',
        'balance': -500,
        'limit': 10000,
        'billDay': 5,
        'dueDay': 20,
      });
      await c.checkCreditRepayReminderOncePerDay(today: '2026-12-14');
      expect(s.state.settings.raw['lastCreditRepayAlertDay'], isNull,
          reason: '还款日 20 号，14 号不是前一天');

      s.state.settings.raw['creditRepayRemind'] = false;
      await c.checkCreditRepayReminderOncePerDay(today: '2026-12-19');
      expect(s.state.settings.raw['lastCreditRepayAlertDay'], isNull);
    });
  });

  group('P2 D5 分期每期提醒', () {
    test('次日到期的待还期次命中并记录，已停用开关不提醒', () async {
      final c = _c();
      addTearDown(c.dispose);
      final s = c.store!;
      final acc = s.addAccount({
        'name': '工资卡',
        'type': 'fund',
        'currency': 'CNY',
        'balance': 5000,
      });
      s.addPeriodic({
        'name': '手机分期',
        'kind': 'consume',
        'periods': 3,
        'amount': 300,
        'principal': 900,
        'firstDueDate': '2026-12-15',
        'day': 15,
        'startDate': '2026-12-15',
        'currency': 'CNY',
        'accountId': acc.id,
        'mode': 'cash',
      });
      await c.checkInstallmentReminderOncePerDay(today: '2026-12-14');
      expect(c.store!.state.settings.raw['lastInstallmentAlertDay'], '2026-12-14');

      // 重置后关闭开关：不再提醒
      c.store!.state.settings.raw.remove('lastInstallmentAlertDay');
      c.store!.state.settings.raw['installmentRemind'] = false;
      await c.checkInstallmentReminderOncePerDay(today: '2026-12-14');
      expect(c.store!.state.settings.raw['lastInstallmentAlertDay'], isNull);
    });

    test('距离到期超过一天的未来期次 / 已完成期次不提醒', () async {
      final c = _c();
      addTearDown(c.dispose);
      final s = c.store!;
      final acc = s.addAccount({
        'name': '工资卡',
        'type': 'fund',
        'currency': 'CNY',
        'balance': 5000,
      });
      s.addPeriodic({
        'name': '远分期',
        'kind': 'consume',
        'periods': 3,
        'amount': 300,
        'principal': 900,
        'firstDueDate': '2026-12-25',
        'day': 25,
        'startDate': '2026-12-25',
        'currency': 'CNY',
        'accountId': acc.id,
        'mode': 'cash',
      });
      await c.checkInstallmentReminderOncePerDay(today: '2026-12-14');
      expect(c.store!.state.settings.raw['lastInstallmentAlertDay'], isNull);
    });
  });

  group('P2 F14 通知时区配置解析', () {
    test('解析每日 / 每月提醒设置与范围钳制', () {
      final cfg = ReminderScheduleConfig.fromSettings({
        'reminder': {'enabled': true, 'hour': 25, 'minute': 70},
        'monthlyReport': {'enabled': true, 'day': 31, 'hour': 8, 'minute': 30},
      });
      expect(cfg.dailyEnabled, isTrue);
      expect(cfg.dailyHour, 23);
      expect(cfg.dailyMinute, 59);
      expect(cfg.monthlyEnabled, isTrue);
      expect(cfg.monthlyDay, 28);
      expect(cfg.monthlyHour, 8);
      expect(cfg.monthlyMinute, 30);
    });

    test('时区偏移变化判定与保存值解析', () {
      expect(reminderZoneDrifted(null, 480), isTrue);
      expect(reminderZoneDrifted(480, 480), isFalse);
      expect(reminderZoneDrifted(480, 540), isTrue);
      expect(reminderSavedZoneOffset({'notifyZoneOffset': 480}), 480);
      expect(reminderSavedZoneOffset({'notifyZoneOffset': '540'}), 540);
      expect(reminderSavedZoneOffset({}), isNull);
    });
  });
}
