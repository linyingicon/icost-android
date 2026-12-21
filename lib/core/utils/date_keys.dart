/// 日期键工具（全 App 唯一口径）。
///
/// 历史上各页面各写一份 `'${y}-${m.padLeft(2,'0')}-${d.padLeft(2,'0')}'`，
/// 容易在月份补零、时区、空格/横线格式上写歪。所有 "yyyy-MM-dd"、
/// "yyyy-MM"、"yyyy-MM-dd HH:mm" 的拼装都走这里。
library;

String pad2(int v) => v.toString().padLeft(2, '0');

/// 'yyyy-MM-dd'
String dateKey(DateTime d) => '${d.year}-${pad2(d.month)}-${pad2(d.day)}';

/// 今天的 'yyyy-MM-dd'
String todayDateKey([DateTime? now]) => dateKey(now ?? DateTime.now());

/// 'yyyy-MM'
String monthKeyOf(DateTime d) => '${d.year}-${pad2(d.month)}';

/// 'yyyy-MM-dd HH:mm'（同步时间戳等）
String minuteStamp(DateTime d) =>
    '${dateKey(d)} ${pad2(d.hour)}:${pad2(d.minute)}';

/// 解析 'yyyy-MM-dd'，非法返回 null
DateTime? parseDateKey(String key) {
  final s = key.trim();
  if (s.isEmpty) return null;
  final parts = s.split('-');
  if (parts.length != 3) return null;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final d = int.tryParse(parts[2]);
  if (y == null || m == null || d == null) return null;
  if (m < 1 || m > 12 || d < 1 || d > 31) return null;
  return DateTime(y, m, d);
}
