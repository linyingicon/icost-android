import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/reminders/domain/entities/todo.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 待办清单：作为存钱页「待办」分段嵌入，不单独占一个页面。
/// 数据走 state.raw['todos']，随备份 / 云同步 / 导出走。
class TodoPage extends StatefulWidget {
  final AppController controller;
  const TodoPage({super.key, required this.controller});

  @override
  State<TodoPage> createState() => _TodoPageState();
}

class _TodoPageState extends State<TodoPage> {
  String _filter = 'open'; // open / done / all

  Store? get _store => widget.controller.store;

  void _refresh() => setState(() {});

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _edit(TodoItem? existing) async {
    final store = _store;
    if (store == null) return;
    final result = await showAppDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => _TodoEditor(
        existing: existing,
        symbol: symbolOf(store.baseCurrency()),
      ),
    );
    if (result == null || !mounted) return;
    if (existing == null) {
      store.addTodo({
        'id': 'todo_${DateTime.now().microsecondsSinceEpoch}',
        'title': result['title'],
        'note': result['note'] ?? '',
        'due': result['due'] ?? '',
        'amount': result['amount'] ?? 0,
        'remind': result['remind'] ?? true,
        'done': false,
        'doneAt': '',
        'createdAt': todoDayKey(DateTime.now()),
      });
    } else {
      store.updateTodo(existing.id, result);
    }
    widget.controller.commit();
    setState(() {});
  }

  void _toggle(TodoItem t) {
    final store = _store;
    if (store == null) return;
    store.toggleTodo(t.id);
    widget.controller.commit();
    setState(() {});
  }

  Future<void> _confirmDelete(TodoItem t) async {
    final ok = await appConfirm(
      context,
      '删除待办',
      '确定删除「${t.title}」吗？此操作不可撤销。',
      okText: '删除',
    );
    if (ok != true || !mounted) return;
    _store?.removeTodo(t.id);
    widget.controller.commit();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final store = _store;
    if (store == null) return const SizedBox.shrink();
    final all = store.sortedTodos();
    final today = todoDayKey(DateTime.now());
    final sum = summarizeTodos(all, today: today);
    final shown = all
        .where((t) => switch (_filter) {
              'open' => !t.done,
              'done' => t.done,
              _ => true,
            })
        .toList();
    final symbol = symbolOf(store.baseCurrency());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 完成进度 Hero：渐变底 + 环形完成率 + 今日/逾期分布
        _progressHero(sum),
        const SizedBox(height: 18),
        // 状态筛选 + 新建
        Row(
          children: [
            icosSegmented(
              [
                ('open', '待办'),
                ('done', '已完成'),
                ('all', '全部'),
              ],
              _filter,
              (v) => setState(() => _filter = v),
            ),
            const Spacer(),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _edit(null),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                decoration: BoxDecoration(
                  color: pal.tint.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add, size: 16, color: pal.tint),
                    const SizedBox(width: 4),
                    Text(tr('新建'),
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: pal.tint)),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (shown.isEmpty)
          _emptyState(filter: _filter)
        else
          card([
            for (final t in shown) _todoRow(store, t, symbol, today),
          ]),
        fieldHint('到期/逾期且开提醒的待办，每天首次打开时汇总提醒一次。'),
        const SizedBox(height: 72),
      ],
    );
  }

  /// 完成进度 Hero：与愿望清单同款渐变底，左侧环形完成率（带动画），
  /// 右侧待完成 / 今日到期 / 已逾期分布，底部一句随进度变化的状态语。
  Widget _progressHero(TodoSummary sum) {
    final pct = (sum.progress * 100).round();
    final done = sum.done;
    final total = sum.total;
    String mood;
    if (total == 0) {
      mood = '每一项计划，都从写下一件小事开始';
    } else if (sum.open == 0) {
      mood = '全部完成，今天很棒 🎉';
    } else if (sum.overdue > 0) {
      mood = '有 ${sum.overdue} 项逾期，优先处理它们吧';
    } else if (sum.dueToday > 0) {
      mood = '今天有 ${sum.dueToday} 项到期，别忘记啦';
    } else {
      mood = '节奏不错，保持推进';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      decoration: BoxDecoration(
        gradient: accentGradient,
        borderRadius: BorderRadius.circular(kRadiusCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.flag_rounded, color: Colors.white, size: 17),
              const SizedBox(width: 6),
              Text(tr('待办进度'),
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withValues(alpha: 0.92))),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              // 环形完成率
              SizedBox(
                width: 92,
                height: 92,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: sum.progress),
                  duration: const Duration(milliseconds: 650),
                  curve: Curves.easeOutCubic,
                  builder: (context, value, _) => CustomPaint(
                    painter: _RingPainter(value),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('$pct%',
                              style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                  height: 1)),
                          const SizedBox(height: 3),
                          Text(tr('完成率'),
                              style: TextStyle(
                                  fontSize: 10,
                                  color: Colors.white.withValues(alpha: 0.85))),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 22),
              // 右侧分布
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$done / $total',
                        style: const TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            height: 1)),
                    const SizedBox(height: 4),
                    Text(tr('已完成 / 全部待办'),
                        style: TextStyle(
                            fontSize: 11,
                            color: Colors.white.withValues(alpha: 0.88))),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        _heroStat('待完成', sum.open, Colors.white),
                        const SizedBox(width: 14),
                        _heroStat(
                            '今日到期', sum.dueToday, const Color(0xFFFFD98A)),
                        const SizedBox(width: 14),
                        _heroStat('已逾期', sum.overdue, const Color(0xFFFFB4AB)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(Icons.lightbulb_outline,
                    size: 15, color: Colors.white.withValues(alpha: 0.95)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(mood,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 11.5,
                          color: Colors.white.withValues(alpha: 0.95))),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _heroStat(String label, int value, Color color) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$value',
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: color,
                  height: 1)),
          const SizedBox(height: 3),
          Text(label,
              style: TextStyle(
                  fontSize: 10, color: Colors.white.withValues(alpha: 0.82))),
        ],
      );

  /// 空状态：待办为空 / 已完成为空两种语境，给明确按钮引导下一步。
  Widget _emptyState({required String filter}) {
    final isDone = filter == 'done';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 16),
      child: Column(
        children: [
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  pal.tint.withValues(alpha: 0.16),
                  pal.tint.withValues(alpha: 0.05),
                ],
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(
                  isDone
                      ? Icons.emoji_events_outlined
                      : Icons.playlist_add_check_rounded,
                  size: 40,
                  color: pal.tint.withValues(alpha: 0.85),
                ),
                if (!isDone)
                  Positioned(
                    right: 16,
                    bottom: 18,
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: pal.surface,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.add, size: 15, color: pal.tint),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(isDone ? '还没有已完成的待办' : '清单空空，开始规划吧',
              style: TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w700, color: pal.label)),
          const SizedBox(height: 6),
          Text(isDone ? '完成一项待办后，它会出现在这里' : '记下第一件要做的事，到期自动提醒你',
              textAlign: TextAlign.center,
              style:
                  TextStyle(fontSize: 12.5, height: 1.5, color: pal.secondary)),
          const SizedBox(height: 18),
          if (isDone)
            OutlinedButton.icon(
              onPressed: () => setState(() => _filter = 'open'),
              icon: const Icon(Icons.checklist_outlined, size: 16),
              label: Text(tr('看待办清单')),
            )
          else
            FilledButton.icon(
              onPressed: () => _edit(null),
              icon: const Icon(Icons.add, size: 17),
              label: Text(tr('新建第一个待办')),
            ),
        ],
      ),
    );
  }

  Widget _todoRow(Store store, TodoItem t, String symbol, String today) {
    final status = TodoStatus.of(t, today: today);
    final dateColor = status == TodoStatus.overdue
        ? pal.red
        : status == TodoStatus.due
            ? pal.orange
            : pal.tertiary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Semantics(
            button: true,
            label: t.done ? '标记为未完成：${t.title}' : '标记为已完成：${t.title}',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _toggle(t),
              child: SizedBox(
                width: 40,
                height: 40,
                child: Center(
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: t.done ? pal.posGreen : Colors.transparent,
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: t.done ? pal.posGreen : dateColor, width: 1.8),
                    ),
                    child: t.done
                        ? const Icon(Icons.check, size: 15, color: Colors.white)
                        : null,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _edit(t),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13.5,
                          color: t.done ? pal.tertiary : pal.label,
                          decoration:
                              t.done ? TextDecoration.lineThrough : null)),
                  if (t.note.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(t.note,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: pal.tertiary)),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (t.amount > 0)
            Text('$symbol${fmtMoney(t.amount)}',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: t.done ? pal.tertiary : pal.label)),
          if (t.due.isNotEmpty) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(
                color: dateColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(_dueLabel(t.due, today),
                  style: TextStyle(fontSize: 10.5, color: dateColor)),
            ),
          ],
          const SizedBox(width: 2),
          IconButton(
            tooltip: '删除待办：${t.title}',
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            padding: EdgeInsets.zero,
            onPressed: () => _confirmDelete(t),
            icon: Icon(Icons.close, size: 17, color: pal.tertiary),
          ),
        ],
      ),
    );
  }

  String _dueLabel(String due, String today) {
    if (due == today) return '今天';
    if (due.compareTo(today) < 0) {
      final diff = _daysBetween(due, today);
      return '逾期$diff天';
    }
    final mm = due.length >= 7 ? due.substring(5) : due;
    return mm.replaceFirst('-', '/');
  }

  int _daysBetween(String from, String today) {
    final a = DateTime.tryParse(from);
    final b = DateTime.tryParse(today);
    if (a == null || b == null) return 1;
    return b.difference(a).inDays.abs();
  }
}

/// 环形完成率绘制：底层轨道 + 前景进度，圆头收尾。
class _RingPainter extends CustomPainter {
  final double progress;
  _RingPainter(this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = 8.0;
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: (size.width - stroke) / 2,
    );
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = Colors.white.withValues(alpha: 0.25);
    canvas.drawCircle(rect.center, rect.width / 2, track);

    final value = progress.clamp(0.0, 1.0);
    if (value <= 0) return;
    final fg = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = Colors.white;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      value * 2 * math.pi,
      false,
      fg,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.progress != progress;
}

/// 新增 / 编辑待办弹窗
class _TodoEditor extends StatefulWidget {
  final TodoItem? existing;
  final String symbol;
  const _TodoEditor({this.existing, required this.symbol});

  @override
  State<_TodoEditor> createState() => _TodoEditorState();
}

class _TodoEditorState extends State<_TodoEditor> {
  late TextEditingController _title;
  late TextEditingController _note;
  late TextEditingController _amount;
  String _due = '';
  bool _remind = true;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _title = TextEditingController(text: e?.title ?? '');
    _note = TextEditingController(text: e?.note ?? '');
    _amount = TextEditingController(
        text: e != null && e.amount > 0 ? '${e.amount}' : '');
    _due = e?.due ?? '';
    _remind = e?.remind ?? true;
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickDue() async {
    final initial = DateTime.tryParse(_due) ?? DateTime.now();
    final picked = await showAppDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() => _due = todoDayKey(picked));
    }
  }

  void _save() {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    Navigator.pop(context, <String, dynamic>{
      'title': title,
      'note': _note.text.trim(),
      'due': _due,
      'amount': inputNumber(_amount.text.trim()),
      'remind': _remind,
    });
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: Text(widget.existing == null ? '新建待办' : '编辑待办'),
      icon: Icons.checklist_rounded,
      input: true,
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _title,
                decoration: const InputDecoration(
                    labelText: '事项', hintText: '例如：12号还信用卡'),
              ),
              TextField(
                controller: _note,
                decoration: const InputDecoration(labelText: '备注（可选）'),
              ),
              TextField(
                controller: _amount,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                    labelText: '关联金额（可选）', prefixText: widget.symbol),
              ),
              const SizedBox(height: 4),
              InkWell(
                onTap: _pickDue,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    children: [
                      Icon(Icons.event_outlined,
                          size: 18, color: pal.secondary),
                      const SizedBox(width: 10),
                      Text(_due.isEmpty ? '设置到期日' : '到期日：$_due',
                          style: TextStyle(
                              fontSize: 14,
                              color: _due.isEmpty ? pal.secondary : pal.label)),
                      const Spacer(),
                      if (_due.isNotEmpty)
                        GestureDetector(
                          onTap: () => setState(() => _due = ''),
                          child:
                              Icon(Icons.close, size: 16, color: pal.tertiary),
                        ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  Icon(Icons.notifications_outlined,
                      size: 18, color: pal.secondary),
                  const SizedBox(width: 10),
                  Text(tr('到期提醒'),
                      style: TextStyle(fontSize: 14, color: pal.label)),
                  const Spacer(),
                  Switch(
                      value: _remind,
                      onChanged: (v) => setState(() => _remind = v)),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: Text(tr('取消'))),
        TextButton(onPressed: _save, child: Text(tr('保存'))),
      ],
    );
  }
}
