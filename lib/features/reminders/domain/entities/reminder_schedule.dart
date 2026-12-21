/// 提醒调度配置的纯数据解析（不依赖 Flutter 插件，便于单测）。
///
/// F14：应用启动 / 回到前台时比较系统时区偏移与上次排通知时的偏移，
/// 偏移变化（跨夏令时 / 手动改时区）后按同样参数重新排每日与每月提醒。
library;

int _intOf(dynamic v, int fallback, int min, int max) {
  final n = v is num ? v.toInt() : int.tryParse('$v') ?? fallback;
  return n < min ? min : (n > max ? max : n);
}

class ReminderScheduleConfig {
  final bool dailyEnabled;
  final int dailyHour;
  final int dailyMinute;
  final bool monthlyEnabled;
  final int monthlyDay;
  final int monthlyHour;
  final int monthlyMinute;

  const ReminderScheduleConfig({
    this.dailyEnabled = false,
    this.dailyHour = 21,
    this.dailyMinute = 0,
    this.monthlyEnabled = false,
    this.monthlyDay = 1,
    this.monthlyHour = 9,
    this.monthlyMinute = 0,
  });

  factory ReminderScheduleConfig.fromSettings(Map<String, dynamic> raw) {
    final rm = raw['reminder'];
    final rmMap = rm is Map ? rm : const <dynamic, dynamic>{};
    final mr = raw['monthlyReport'];
    final mrMap = mr is Map ? mr : const <dynamic, dynamic>{};
    return ReminderScheduleConfig(
      dailyEnabled: rmMap['enabled'] == true,
      dailyHour: _intOf(rmMap['hour'], 21, 0, 23),
      dailyMinute: _intOf(rmMap['minute'], 0, 0, 59),
      monthlyEnabled: mrMap['enabled'] == true,
      monthlyDay: _intOf(mrMap['day'], 1, 1, 28),
      monthlyHour: _intOf(mrMap['hour'], 9, 0, 23),
      monthlyMinute: _intOf(mrMap['minute'], 0, 0, 59),
    );
  }

  bool get hasAny => dailyEnabled || monthlyEnabled;
}

/// 上次记录的通知时区偏移（分钟）与当前偏移是否不同。
/// 从未记录过偏移时返回 true（首次启动需要排一次并记录）。
bool reminderZoneDrifted(int? savedOffsetMinutes, int currentOffsetMinutes) =>
    savedOffsetMinutes == null || savedOffsetMinutes != currentOffsetMinutes;

/// 解析设置中保存的偏移分钟；缺失 / 非法返回 null。
int? reminderSavedZoneOffset(Map<String, dynamic> raw) {
  final v = raw['notifyZoneOffset'];
  if (v is num) return v.toInt();
  return int.tryParse('${v ?? ''}');
}
