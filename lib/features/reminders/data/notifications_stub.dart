import 'package:youshu_app/features/reminders/domain/entities/reminder_schedule.dart';

/// Web 端提醒：浏览器不支持应用内定时本地通知，全部按「已处理」返回，
/// 界面上的开关与文案仍可正常工作。
class Notifier {
  static Future<bool> requestPermission() async => false;

  static Future<void> restoreSchedules(ReminderScheduleConfig cfg) async {}

  static Future<bool> rescheduleIfZoneChanged() async => false;

  static Future<void> scheduleDaily(
      {required int hour, required int minute}) async {}

  static Future<void> cancelDaily() async {}

  static Future<void> scheduleMonthly(
      {required int day, required int hour, required int minute}) async {}

  static Future<void> cancelMonthly() async {}

  static Future<void> showBudgetAlert({
    required String level,
    required String title,
    required String body,
  }) async {}

  static Future<void> cancelBudgetAlert() async {}

  static Future<void> showSpikeAlert({
    required String title,
    required String body,
  }) async {}

  static Future<void> showTodoReminder({
    required String title,
    required String body,
  }) async {}

  static Future<void> cancelTodoReminder() async {}

  static Future<void> showBenefitExpiryAlert({
    required String title,
    required String body,
  }) async {}

  static Future<void> cancelBenefitExpiryAlert() async {}

  static Future<void> showCreditRepayReminder({
    required String title,
    required String body,
  }) async {}

  static Future<void> cancelCreditRepayReminder() async {}

  static Future<void> showInstallmentReminder({
    required String title,
    required String body,
  }) async {}

  static Future<void> cancelInstallmentReminder() async {}
}
