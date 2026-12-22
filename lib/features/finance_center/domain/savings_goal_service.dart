/// 储蓄目标（复用 savingPlans）视图与建议模型。
library;

import 'package:youshu_app/core/utils/date_keys.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/datasources/store.dart';

class SavingsGoalView {
  final Map<String, dynamic> raw;
  SavingsGoalView(this.raw);

  String get id => '${raw['id']}';
  String get name => '${raw['name'] ?? ''}';
  String get icon => '${raw['icon'] ?? 'assets/icons/ui_save_drop.webp'}';
  String get note => '${raw['note'] ?? ''}';
  String get status => '${raw['status'] ?? (raw['archived'] == true ? 'completed' : 'active')}';
  bool get completed => status == 'completed';
  bool get paused => status == 'paused';
  bool get active => !completed && !paused;

  double get target => _d(raw['target']);
  double get saved => _d(raw['saved']);
  double get remaining => (target - saved) < 0 ? 0 : round2(target - saved);
  double get progress => target <= 0 ? 0 : (saved / target).clamp(0.0, 1.0);

  DateTime get startDate =>
      DateTime.tryParse('${raw['start'] ?? ''}') ?? DateTime.now();

  /// 目标日期：优先 deadline 字段；没有则用既有 start + days。
  DateTime? get deadline {
    final d = DateTime.tryParse('${raw['deadline'] ?? ''}');
    if (d != null) return DateTime(d.year, d.month, d.day);
    final days = raw['days'] is num ? (raw['days'] as num).toInt() : 0;
    if (days <= 0) return null;
    final s = startDate;
    return DateTime(s.year, s.month, s.day + days);
  }

  int? daysLeft([DateTime? now]) {
    final dl = deadline;
    if (dl == null) return null;
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    return dl.difference(today).inDays;
  }

  List<Map<String, dynamic>> get records {
    final v = raw['records'];
    if (v is! List) return const [];
    return [
      for (final e in v)
        if (e is Map) e.cast<String, dynamic>()
    ];
  }

  static double _d(dynamic v) {
    if (v is num) return v.isFinite ? v.toDouble() : 0;
    return num.tryParse('$v')?.toDouble() ?? 0;
  }

  static String statusLabelOf(String status) {
    switch (status) {
      case 'completed':
        return '已完成';
      case 'paused':
        return '已暂停';
      case 'active':
      default:
        return '进行中';
    }
  }

  String get statusLabel => statusLabelOf(status);
}

class SavingsGoalService {
  SavingsGoalService._();

  static List<SavingsGoalView> list(Store store) {
    final v = store.state.raw['savingPlans'];
    if (v is! List) return const [];
    return [
      for (final e in v)
        if (e is Map) SavingsGoalView(e.cast<String, dynamic>())
    ];
  }

  static SavingsGoalView? byId(Store store, String id) {
    for (final g in list(store)) {
      if (g.id == id) return g;
    }
    return null;
  }

  /// 建议每月存入（分）：剩余金额 ÷ 剩余月数（至少 1 个月）；已到期返回剩余额。
  static int suggestedMonthlyCents(SavingsGoalView g, {DateTime? now}) {
    final remainingCents = Money.fromYuan(g.remaining).cents;
    if (remainingCents <= 0) return 0;
    final days = g.daysLeft(now);
    if (days == null) return 0;
    if (days <= 0) return remainingCents;
    final months = days / 30.4375;
    final m = months < 1 ? 1.0 : months;
    return (remainingCents / m).ceil();
  }

  /// 目标总额 / 已存总额（分）。
  static ({int targetCents, int savedCents}) overall(List<SavingsGoalView> goals) {
    var t = 0;
    var s = 0;
    for (final g in goals) {
      if (g.status == 'completed') continue;
      t += Money.fromYuan(g.target).cents;
      s += Money.fromYuan(g.saved).cents;
    }
    return (targetCents: t, savedCents: s);
  }

  /// 格式化剩余时间文案。
  static String remainingText(SavingsGoalView g, {DateTime? now}) {
    final d = g.daysLeft(now);
    if (d == null) return '未设目标日期';
    if (d < 0) return '已超期 ${-d} 天';
    if (d == 0) return '今天到期';
    if (d >= 60) {
      final months = (d / 30.4375).floor();
      return '还剩 $d 天（约 $months 个月）';
    }
    return '还剩 $d 天';
  }

  /// 生成 deadline 的 'yyyy-MM-dd'（供 UI 保存）。
  static String dateText(DateTime d) => dateKey(d);
}