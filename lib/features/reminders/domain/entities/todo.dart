import 'package:youshu_app/data/datasources/store.dart';

/// 待办清单（存钱页「待办」分段）。
///
/// 数据以 Map 为事实来源，存在 state.raw['todos']，与存钱计划 / 周期一样随
/// 备份、导出、云同步走，零协议改动。字段对齐 Web 习惯：
///   id, title, note, due(YYYY-MM-DD 或空), amount(关联金额，可为 0),
///   done(bool), doneAt(ISO 或空), createdAt(ISO), remind(bool)
class TodoItem {
  final Map<String, dynamic> raw;
  TodoItem(this.raw);

  factory TodoItem.fromJson(Map<String, dynamic> j) =>
      TodoItem(Map<String, dynamic>.from(j));

  String get id => raw['id'] is String ? raw['id'] : '${raw['id'] ?? ''}';
  String get title => '${raw['title'] ?? ''}';
  String get note => '${raw['note'] ?? ''}';
  String get due => '${raw['due'] ?? ''}';
  num get amount => raw['amount'] is num ? raw['amount'] : 0;
  bool get done => raw['done'] == true;
  String get doneAt => '${raw['doneAt'] ?? ''}';
  String get createdAt => '${raw['createdAt'] ?? ''}';
  bool get remind => raw['remind'] != false; // 默认提醒开启

  Map<String, dynamic> toJson() => Map<String, dynamic>.from(raw);
}

/// date 取 YYYY-MM-DD（本地时区，不用 toIso8601String 避免 UTC 偏移）
String todoDayKey(DateTime d) => '${d.year.toString().padLeft(2, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// 待办读写扩展：所有写操作直接改 state 里的 Map，调用方 commit() 落盘。
extension TodoStore on Store {
  List<Map<String, dynamic>> get todoMaps => state.raw['todos'] is List
      ? [
          for (final e in (state.raw['todos'] as List))
            e is Map<String, dynamic> ? e : Map<String, dynamic>.from(e as Map)
        ]
      : <Map<String, dynamic>>[];

  List<TodoItem> get todos => todoMaps.map(TodoItem.new).toList();

  /// 排序：未完成在前；同组内按到期日（有日期优先、越早越前）；再次按创建时间。
  List<TodoItem> sortedTodos() {
    final list = todos;
    list.sort((a, b) {
      if (a.done != b.done) return a.done ? 1 : -1;
      final da = a.due, db = b.due;
      if (da.isEmpty != db.isEmpty) return da.isEmpty ? 1 : -1;
      if (da.isNotEmpty && db.isNotEmpty && da != db) return da.compareTo(db);
      return a.createdAt.compareTo(b.createdAt);
    });
    return list;
  }

  void addTodo(Map<String, dynamic> data) {
    (state.raw['todos'] ??= <Map<String, dynamic>>[]) as List;
    (state.raw['todos'] as List).add(Map<String, dynamic>.from(data));
  }

  void updateTodo(String id, Map<String, dynamic> patch) {
    for (final m in todoMaps) {
      if ('${m['id']}' == id) {
        m.addAll(patch);
        return;
      }
    }
  }

  void toggleTodo(String id, {String? today}) {
    final day = today ?? todoDayKey(DateTime.now());
    for (final m in todoMaps) {
      if ('${m['id']}' == id) {
        final nowDone = m['done'] != true;
        m['done'] = nowDone;
        m['doneAt'] = nowDone ? day : '';
        return;
      }
    }
  }

  void removeTodo(String id) {
    final list = state.raw['todos'];
    if (list is! List) return;
    list.removeWhere((e) => '${e is Map ? e['id'] : ''}' == id);
  }
}

/// 待办完成度统计：驱动「完成进度可视化」，纯数据便于复用与测试。
class TodoSummary {
  final int total;
  final int done;
  final int open;
  final int dueToday;
  final int overdue;

  const TodoSummary({
    required this.total,
    required this.done,
    required this.open,
    required this.dueToday,
    required this.overdue,
  });

  /// 完成率 0..1；空清单记为 0，避免除零。
  double get progress => total == 0 ? 0 : done / total;
}

/// 按状态汇总待办。已完成项不再计入今日到期 / 逾期。
TodoSummary summarizeTodos(List<TodoItem> items, {String? today}) {
  final day = today ?? todoDayKey(DateTime.now());
  var done = 0;
  var dueToday = 0;
  var overdue = 0;
  for (final t in items) {
    if (t.done) {
      done++;
      continue;
    }
    final s = TodoStatus.of(t, today: day);
    if (s == TodoStatus.due) {
      dueToday++;
    } else if (s == TodoStatus.overdue) {
      overdue++;
    }
  }
  return TodoSummary(
    total: items.length,
    done: done,
    open: items.length - done,
    dueToday: dueToday,
    overdue: overdue,
  );
}

/// 待办状态判定（供列表与提醒共用）
class TodoStatus {
  static const String overdue = 'overdue'; // 逾期未完成
  static const String due = 'due'; // 今天到期
  static const String future = 'future'; // 未来到期
  static const String none = 'none'; // 无日期

  static String of(TodoItem t, {String? today}) {
    if (t.done) return none;
    final day = today ?? todoDayKey(DateTime.now());
    if (t.due.isEmpty) return none;
    if (t.due.compareTo(day) < 0) return overdue;
    if (t.due == day) return due;
    return future;
  }
}
