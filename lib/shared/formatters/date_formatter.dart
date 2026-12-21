/// 日期 / 月份展示与月份换算格式化。
library;

List<String> kWeekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

String dayLabel(String date) {
  if (date.length < 10) return date;
  final d = DateTime.tryParse(date.substring(0, 10));
  if (d == null) return date.substring(0, 10);
  final md = '${d.month}月${d.day}日';
  return '$md ${kWeekdays[d.weekday - 1]}';
}

String monthLabel(String ym) {
  final p = ym.split('-');
  if (p.length < 2) return ym;
  return '${p[0]} 年 ${int.parse(p[1])} 月';
}

String shiftMonth(String ym, int delta) {
  final p = ym.split('-');
  final y = int.parse(p[0]);
  final m = int.parse(p[1]);
  final d = DateTime(y, m + delta, 1);
  return '${d.year}-${d.month.toString().padLeft(2, '0')}';
}

/// 信用卡距离下一还款日的中文提示；dueDay 无效时返回空串。
String creditDueHint(int dueDay) {
  if (dueDay <= 0 || dueDay > 31) return '';
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final dimNow = DateTime(now.year, now.month + 1, 0).day;
  var target = DateTime(now.year, now.month, dueDay > dimNow ? dimNow : dueDay);
  if (target.isBefore(today)) {
    final next = DateTime(now.year, now.month + 1, 1);
    final dimNext = DateTime(next.year, next.month + 1, 0).day;
    target =
        DateTime(next.year, next.month, dueDay > dimNext ? dimNext : dueDay);
  }
  final days = target.difference(today).inDays;
  return days == 0 ? '今天还款' : '$days 天后还款';
}

/// 测试 / 截图预览用：固定「当前月」，为 null 时跟随系统时间
String? fixedMonth;

String nowMonth() {
  if (fixedMonth != null) return fixedMonth!;
  final n = DateTime.now();
  return '${n.year}-${n.month.toString().padLeft(2, '0')}';
}
