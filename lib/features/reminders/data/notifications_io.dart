import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'package:youshu_app/features/reminders/domain/entities/reminder_schedule.dart';

/// 每日记账提醒。
/// Android / iOS 走系统本地通知（关掉 App 也能收到）。
class Notifier {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _inited = false;
  static const int _dailyId = 1001;
  static const int _monthlyId = 1002;
  static const int _budgetId = 1003;
  static const int _spikeId = 1004;
  static const int _todoId = 1005;
  static const int _benefitExpiryId = 1006;
  static const int _creditRepayId = 1007;
  static const int _installmentId = 1008;

  // 已排提醒参数（用于时区漂移后自动重排）
  static ReminderScheduleConfig _cfg = const ReminderScheduleConfig();
  static int? _scheduledOffset;

  static Future<void> _ensureInit() async {
    if (_inited) return;
    tzdata.initializeTimeZones();
    _applyLocalZone();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
        macOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    _inited = true;
  }

  /// timezone 包默认 local 是 UTC；这里按当前系统 offset 匹配一个 IANA 时区，
  /// 避免每日提醒整体偏移几个小时。
  static void _applyLocalZone() {
    try {
      final offset = DateTime.now().timeZoneOffset;
      for (final loc in tz.timeZoneDatabase.locations.values) {
        if (tz.TZDateTime.now(loc).timeZoneOffset == offset) {
          tz.setLocalLocation(loc);
          return;
        }
      }
    } catch (_) {}
  }

  /// 跨夏令时切换后系统 offset 变了，但 tz.local 还是旧 location：
  /// 每次调度前检查漂移并重新匹配，否则每日/每月提醒会差一小时。
  /// 已排任务的重排见 [restoreSchedules] / [rescheduleIfZoneChanged]。
  static void _syncLocalZone() {
    try {
      if (!_inited) return;
      final offset = DateTime.now().timeZoneOffset;
      if (tz.TZDateTime.now(tz.local).timeZoneOffset == offset) return;
      _applyLocalZone();
    } catch (_) {}
  }

  /// 按设置恢复已开启的每日 / 每月提醒（启动与回到前台调用）。
  /// 优惠券等一次性通知不需要重排，这里只处理系统周期提醒。
  static Future<void> restoreSchedules(ReminderScheduleConfig cfg) async {
    _cfg = cfg;
    if (cfg.dailyEnabled) {
      await scheduleDaily(hour: cfg.dailyHour, minute: cfg.dailyMinute);
    } else {
      await cancelDaily();
    }
    if (cfg.monthlyEnabled) {
      await scheduleMonthly(
          day: cfg.monthlyDay, hour: cfg.monthlyHour, minute: cfg.monthlyMinute);
    } else {
      await cancelMonthly();
    }
    _scheduledOffset = DateTime.now().timeZoneOffset.inMinutes;
  }

  /// F14：系统时区偏移变化后，按上次参数重排已排上的提醒。
  /// 返回是否发生了重排。
  static Future<bool> rescheduleIfZoneChanged() async {
    final nowOffset = DateTime.now().timeZoneOffset.inMinutes;
    if (_scheduledOffset == null || _scheduledOffset == nowOffset) return false;
    final cfg = _cfg;
    await restoreSchedules(cfg);
    return true;
  }

  /// 申请通知权限（Android 13+ / iOS / 浏览器都需要显式授权）
  static Future<bool> requestPermission() async {
    await _ensureInit();
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) {
      final ok = await android.requestNotificationsPermission();
      return ok ?? true;
    }
    final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) {
      final ok =
          await ios.requestPermissions(alert: true, badge: true, sound: true);
      return ok ?? true;
    }
    return true;
  }

  /// 每天 [hour]:[minute] 提醒；重复设置会替换旧任务
  static Future<void> scheduleDaily(
      {required int hour, required int minute}) async {
    await _ensureInit();
    _syncLocalZone();
    _cfg = ReminderScheduleConfig(
      dailyEnabled: true,
      dailyHour: hour,
      dailyMinute: minute,
      monthlyEnabled: _cfg.monthlyEnabled,
      monthlyDay: _cfg.monthlyDay,
      monthlyHour: _cfg.monthlyHour,
      monthlyMinute: _cfg.monthlyMinute,
    );
    _scheduledOffset = DateTime.now().timeZoneOffset.inMinutes;
    await _plugin.cancel(id: _dailyId);
    final now = tz.TZDateTime.now(tz.local);
    var at =
        tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
    await _plugin.zonedSchedule(
      id: _dailyId,
      title: '今天还没记账',
      body: '花 30 秒把今天的开销记一笔，账本才不会断。',
      scheduledDate: at,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'icost_daily_reminder',
          '记账提醒',
          channelDescription: '每天固定时间提醒记账',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
        macOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  static Future<void> cancelDaily() async {
    await _ensureInit();
    _cfg = ReminderScheduleConfig(
      dailyEnabled: false,
      dailyHour: _cfg.dailyHour,
      dailyMinute: _cfg.dailyMinute,
      monthlyEnabled: _cfg.monthlyEnabled,
      monthlyDay: _cfg.monthlyDay,
      monthlyHour: _cfg.monthlyHour,
      monthlyMinute: _cfg.monthlyMinute,
    );
    await _plugin.cancel(id: _dailyId);
  }

  /// 每月固定日期提醒查看月度报告；日期限制在 1~28，避免小月跳过。
  static Future<void> scheduleMonthly(
      {required int day, required int hour, required int minute}) async {
    await _ensureInit();
    _syncLocalZone();
    _cfg = ReminderScheduleConfig(
      dailyEnabled: _cfg.dailyEnabled,
      dailyHour: _cfg.dailyHour,
      dailyMinute: _cfg.dailyMinute,
      monthlyEnabled: true,
      monthlyDay: day.clamp(1, 28),
      monthlyHour: hour,
      monthlyMinute: minute,
    );
    _scheduledOffset = DateTime.now().timeZoneOffset.inMinutes;
    await _plugin.cancel(id: _monthlyId);
    final safeDay = day.clamp(1, 28);
    final now = tz.TZDateTime.now(tz.local);
    var at =
        tz.TZDateTime(tz.local, now.year, now.month, safeDay, hour, minute);
    if (!at.isAfter(now)) {
      at = tz.TZDateTime(
          tz.local, now.year, now.month + 1, safeDay, hour, minute);
    }
    await _plugin.zonedSchedule(
      id: _monthlyId,
      title: '上月账单报告已生成',
      body: '点开看看上个月花了多少、哪一类超支了。',
      scheduledDate: at,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'icost_monthly_report',
          '月度报告',
          channelDescription: '每月提醒查看上月账单报告',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
        iOS: DarwinNotificationDetails(),
        macOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.dayOfMonthAndTime,
    );
  }

  static Future<void> cancelMonthly() async {
    await _ensureInit();
    _cfg = ReminderScheduleConfig(
      dailyEnabled: _cfg.dailyEnabled,
      dailyHour: _cfg.dailyHour,
      dailyMinute: _cfg.dailyMinute,
      monthlyEnabled: false,
      monthlyDay: _cfg.monthlyDay,
      monthlyHour: _cfg.monthlyHour,
      monthlyMinute: _cfg.monthlyMinute,
    );
    await _plugin.cancel(id: _monthlyId);
  }

  /// 预算超支 / 临界提醒：立即弹一条本地通知。
  /// [level] 为 'over'（已超支）或 'warn'（接近上限）。
  static Future<void> showBudgetAlert({
    required String level,
    required String title,
    required String body,
  }) async {
    await _ensureInit();
    await _plugin.cancel(id: _budgetId);
    await _plugin.show(
      id: _budgetId,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'icost_budget_alert',
          '预算提醒',
          channelDescription: '月度预算超支或接近上限时提醒',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
        macOS: DarwinNotificationDetails(),
      ),
    );
  }

  static Future<void> cancelBudgetAlert() async {
    await _ensureInit();
    await _plugin.cancel(id: _budgetId);
  }

  /// 待办到期提醒：当天有到期 / 逾期未完成的待办时弹一条本地通知。
  static Future<void> showTodoReminder({
    required String title,
    required String body,
  }) async {
    await _ensureInit();
    await _plugin.cancel(id: _todoId);
    await _plugin.show(
      id: _todoId,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'icost_todo_reminder',
          '待办提醒',
          channelDescription: '待办到期或逾期时提醒',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
        macOS: DarwinNotificationDetails(),
      ),
    );
  }

  static Future<void> cancelTodoReminder() async {
    await _ensureInit();
    await _plugin.cancel(id: _todoId);
  }

  /// 券包到期提醒：有已过期或即将到期且未用完的券包时弹一条本地通知。
  static Future<void> showBenefitExpiryAlert({
    required String title,
    required String body,
  }) async {
    await _ensureInit();
    await _plugin.cancel(id: _benefitExpiryId);
    await _plugin.show(
      id: _benefitExpiryId,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'icost_benefit_expiry',
          '券包到期提醒',
          channelDescription: '券包已过期或即将到期时提醒',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
        iOS: DarwinNotificationDetails(),
        macOS: DarwinNotificationDetails(),
      ),
    );
  }

  static Future<void> cancelBenefitExpiryAlert() async {
    await _ensureInit();
    await _plugin.cancel(id: _benefitExpiryId);
  }

  /// 消费异常预警：某分类本月支出显著高于历史月均时立即弹一条本地通知。
  static Future<void> showSpikeAlert({
    required String title,
    required String body,
  }) async {
    await _ensureInit();
    await _plugin.cancel(id: _spikeId);
    await _plugin.show(
      id: _spikeId,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'icost_spike_alert',
          '消费异常提醒',
          channelDescription: '某类消费明显高于平时时提醒',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
        macOS: DarwinNotificationDetails(),
      ),
    );
  }

  /// P2 D3：信用卡还款提醒（还款日当天 / 前一天汇总推送一条）。
  static Future<void> showCreditRepayReminder({
    required String title,
    required String body,
  }) async {
    await _ensureInit();
    await _plugin.cancel(id: _creditRepayId);
    await _plugin.show(
      id: _creditRepayId,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'icost_credit_repay',
          '信用卡还款提醒',
          channelDescription: '信用卡还款日临近时提醒',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
        macOS: DarwinNotificationDetails(),
      ),
    );
  }

  static Future<void> cancelCreditRepayReminder() async {
    await _ensureInit();
    await _plugin.cancel(id: _creditRepayId);
  }

  /// P2 D5：分期每期到期提醒（汇总当天 / 次日到期期次）。
  static Future<void> showInstallmentReminder({
    required String title,
    required String body,
  }) async {
    await _ensureInit();
    await _plugin.cancel(id: _installmentId);
    await _plugin.show(
      id: _installmentId,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'icost_installment_reminder',
          '分期还款提醒',
          channelDescription: '分期每期到期前提醒',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
        macOS: DarwinNotificationDetails(),
      ),
    );
  }

  static Future<void> cancelInstallmentReminder() async {
    await _ensureInit();
    await _plugin.cancel(id: _installmentId);
  }
}
