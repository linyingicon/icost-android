import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/features/installments/presentation/pages/installment_detail_page.dart';
import 'package:youshu_app/features/installments/presentation/pages/installment_form_page.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 分期管理 / 周期管理（对齐 Web openPeriodicPage / openPeriodicBillSheet）
/// - 分期：顶部「账单分期 / 消费分期」分段 + 渐变汇总卡 + 三格洞察 + 规则卡
/// - 周期：标题页 + 每月固定支出/收入双格 + 规则行
/// 到期自动落账由 AppController 在启动 / 回到前台时统一调度（runPeriodic）。
class RecurringPage extends StatefulWidget {
  final AppController controller;

  /// 'installment' 分期计划 / 'bill' 周期规则
  final String initialKind;
  const RecurringPage(
      {super.key, required this.controller, this.initialKind = 'installment'});

  @override
  State<RecurringPage> createState() => _RecurringPageState();
}

class _RecurringPageState extends State<RecurringPage> {
  AppController get c => widget.controller;

  /// 分期页顶部 tab：bill 账单分期 / consume 消费分期
  String _kind = 'consume';

  /// 已归档计划此前完全不可见（列表直接过滤 archived），
  /// 打开后可查看 / 恢复历史分期。
  bool _showArchived = false;

  @override
  void initState() {
    super.initState();
    c.addListener(_refresh);
  }

  @override
  void dispose() {
    c.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() => setState(() {});

  void _toast(String msg) {
    if (!mounted) return;
    showAppToast(context, msg);
  }

  Store? get _store => c.store;

  String get _month => DateTime.now().toString().substring(0, 7);

  bool get _isBill => widget.initialKind == 'bill';

  @override
  Widget build(BuildContext context) {
    final store = _store;
    if (store == null) return const SizedBox.shrink();
    return _isBill ? _buildCycle(store) : _buildInstallment(store);
  }

  // ---------------------------------------------------------------- 分期管理
  Widget _buildInstallment(Store store) {
    final symbol = symbolOf(store.baseCurrency());
    final all = store.state.periodic
        .where((p) =>
            _showArchived ? p['archived'] == true : p['archived'] != true)
        .toList();
    final items = all.where((p) => '${p['kind'] ?? 'bill'}' == _kind).toList();

    var active = 0, paused = 0, doneMonth = 0, pending = 0;
    double monthPlan = 0, totalLeft = 0;
    for (final p in items) {
      final periods = (p['periods'] is num) ? (p['periods'] as num).toInt() : 0;
      final paid = (p['paid'] is num) ? (p['paid'] as num).toInt() : 0;
      final finished = periods > 0 && paid >= periods;
      totalLeft += store.periodicRemainingPrincipal(p);
      if (finished) {
        doneMonth += 1;
      } else if (p['enabled'] == false) {
        paused += 1;
      } else {
        active += 1;
        final doneThisMonth =
            store.periodicDoneThisMonth('${p['id']}', _month) > 0;
        final dueSeq = doneThisMonth ? (paid < 1 ? 1 : paid) : paid + 1;
        monthPlan += store.periodicPayment(p, dueSeq);
        if (doneThisMonth) {
          doneMonth += 1;
        } else {
          pending += 1;
        }
      }
    }

    final consume = _kind == 'consume';
    final sumLabel = consume ? '剩余本金' : '本月计划支出';
    final sumValue = consume ? totalLeft : monthPlan;
    final sumSub = consume
        ? (active > 0 ? '进行中 $active 笔 · 已还清 $doneMonth 笔' : '暂无进行中的分期')
        : (pending > 0 ? '待生成 $pending 笔 · 已生成 $doneMonth 笔' : '本月已全部生成');
    final cells = consume
        ? [
            ('进行中', '$active 笔', Icons.account_balance_wallet_outlined),
            ('已还清', '$doneMonth 笔', Icons.check_circle_outline),
            ('已暂停', '$paused 笔', Icons.pause_circle_outline)
          ]
        : [
            ('进行中', '$active 笔', Icons.calendar_today_outlined),
            ('本月待生成', '$pending 笔', Icons.schedule),
            ('本月已生成', '$doneMonth 笔', Icons.check_circle_outline)
          ];

    return IcosPage(
      title: consume ? '消费分期' : '账单分期',
      center: icosSegmented(
        const [('bill', '账单分期'), ('consume', '消费分期')],
        _kind,
        (v) => setState(() => _kind = v),
      ),
      actions: [
        // 归档查看开关：归档后的分期此前没有任何入口能看到
        pageAction(
          icon:
              _showArchived ? Icons.unarchive_outlined : Icons.archive_outlined,
          onTap: () => setState(() => _showArchived = !_showArchived),
        ),
        pageAction(icon: Icons.add, onTap: _addInstallment),
      ],
      children: [
        const SizedBox(height: 4),
        _summaryCard(
          icon:
              consume ? Icons.pie_chart_outline : Icons.calendar_today_outlined,
          label: sumLabel,
          value: '$symbol${fmtMoney(sumValue)}',
          foot: sumSub,
          gradient:
              consume ? const [Color(0xFF6A5CFF), Color(0xFF9B6BFF)] : null,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (var i = 0; i < cells.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(6, 12, 6, 11),
                  decoration: BoxDecoration(
                      color: pal.surface,
                      borderRadius: BorderRadius.circular(15)),
                  child: Column(
                    children: [
                      Icon(cells[i].$3, size: 15, color: pal.tint),
                      const SizedBox(height: 6),
                      Text(cells[i].$1,
                          style:
                              TextStyle(fontSize: 10.5, color: pal.secondary)),
                      const SizedBox(height: 3),
                      Text(cells[i].$2,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: pal.label)),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
        _sectionHead(consume ? '消费分期' : '账单分期', '${items.length} 条'),
        if (items.isEmpty)
          _emptyBlock(
            icon: consume
                ? Icons.pie_chart_outline
                : Icons.calendar_today_outlined,
            title: '还没有${consume ? '消费' : '账单'}分期',
            desc: consume ? '添加规则后，系统会在每月扣款日自动生成账单记录' : '选择有欠款的信用卡，把账单拆成每月分期',
            buttonLabel: '添加${consume ? '消费' : '账单'}分期',
            onTap: _addInstallment,
          )
        else
          for (final p in items) _installmentCard(store, p, symbol),
        if (all.length != items.length) ...[
          const SizedBox(height: 10),
          fieldHint('另一类分期共 ${all.length - items.length} 条，可用顶部标签切换查看。'),
        ],
      ],
    );
  }

  Widget _summaryCard({
    required IconData icon,
    required String label,
    required String value,
    required String foot,
    List<Color>? gradient,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 0),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: gradient ?? [pal.tint, pal.tint],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(13)),
                child: Icon(icon, size: 23, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: TextStyle(
                            fontSize: 12,
                            color: Colors.white.withValues(alpha: 0.85))),
                    const SizedBox(height: 2),
                    Text(value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.6,
                            color: Colors.white)),
                  ],
                ),
              ),
            ],
          ),
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              border: Border(
                  top: BorderSide(color: Colors.white.withValues(alpha: 0.2))),
            ),
            child: Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.9),
                      shape: BoxShape.circle),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(foot,
                      style: TextStyle(
                          fontSize: 11.5,
                          color: Colors.white.withValues(alpha: 0.92))),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHead(String title, String count) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 18, 2, 9),
        child: Row(
          children: [
            Container(
              width: 3,
              height: 15,
              decoration: BoxDecoration(
                  color: pal.tint, borderRadius: BorderRadius.circular(3)),
            ),
            const SizedBox(width: 8),
            Text(title,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: pal.label)),
            const Spacer(),
            Text(count,
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: pal.tertiary)),
          ],
        ),
      );

  Widget _emptyBlock({
    required IconData icon,
    required String title,
    required String desc,
    required String buttonLabel,
    required VoidCallback onTap,
  }) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(26, 26, 26, 26),
        child: Column(
          children: [
            Container(
              width: 72,
              height: 72,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: pal.blueSoft, borderRadius: BorderRadius.circular(23)),
              child: Icon(icon, size: 32, color: pal.tint),
            ),
            const SizedBox(height: 16),
            Text(title,
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: pal.label)),
            const SizedBox(height: 5),
            Text(desc,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 11.5, color: pal.secondary, height: 1.5)),
            const SizedBox(height: 16),
            GestureDetector(
              onTap: onTap,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                decoration: BoxDecoration(
                    color: pal.tint, borderRadius: BorderRadius.circular(11)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.add, size: 15, color: Colors.white),
                    const SizedBox(width: 5),
                    Text(buttonLabel,
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.white)),
                  ],
                ),
              ),
            ),
          ],
        ),
      );

  Widget _installmentCard(Store store, Map<String, dynamic> p, String symbol) {
    final periods = (p['periods'] is num) ? (p['periods'] as num).toInt() : 0;
    final paid = store.periodicPaidCount(p);
    final isDone = periods > 0 && paid >= periods;
    final paused = p['enabled'] == false;
    final doneThisMonth = store.periodicDoneThisMonth('${p['id']}', _month) > 0;
    final nextInst = store.nextPendingInstallment(p);
    final overdue =
        nextInst != null && store.installmentState(nextInst) == 'overdue';
    final cat = store.category('${p['catId']}');
    final method = p['repayMethod'] == 'equalPrincipal' ? '等额本金' : '等额本息';
    final rate = (p['annualRate'] is num) ? (p['annualRate'] as num) : 0;
    final mode = '${p['mode'] ?? 'legacy'}';
    final modeLabel =
        mode == 'accrual' ? '权责发生' : (mode == 'cash' ? '现金流' : '自动记账');
    final unitLabel = '${p['periodUnit'] ?? 'month'}' == 'week'
        ? '每周'
        : '每月 ${_dayLabel(p['day'])}';
    final nextLabel = nextInst == null ? '已全部还清' : '下期 ${nextInst['dueDate']}';
    final meta = '$unitLabel · $nextLabel · $method'
        '${rate > 0 ? ' · ${rate.toStringAsFixed(rate % 1 == 0 ? 0 : 1)}%' : ' · 免息'}'
        ' · $modeLabel';
    final amount = (p['amount'] is num) ? (p['amount'] as num).toDouble() : 0.0;
    final pct = periods > 0 ? (paid / periods).clamp(0.0, 1.0) : 0.0;
    final remain = store.periodicRemainingPrincipal(p);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Opacity(
        opacity: paused ? 0.62 : 1,
        child: GestureDetector(
          onTap: () => _installmentActions(p),
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: BoxDecoration(
                color: pal.surface, borderRadius: BorderRadius.circular(18)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    iconTile(
                      icon: cat?.icon ?? '',
                      fallback: cat?.name ?? '分',
                      color: cat?.color ?? '#0A84FF',
                      size: 36,
                      radius: 11,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text('${p['name'] ?? '分期'}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                        color: pal.label)),
                              ),
                              const SizedBox(width: 6),
                              if (isDone)
                                _badge('已还清', pal.green)
                              else if (paused)
                                _badge('已暂停', pal.tertiary)
                              else if (overdue)
                                _badge('有逾期', pal.red)
                              else if (doneThisMonth)
                                _badge('本月已生成', pal.green),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(meta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  TextStyle(fontSize: 11, color: pal.tertiary)),
                        ],
                      ),
                    ),
                    GestureDetector(
                      onTap: () => _installmentActions(p),
                      behavior: HitTestBehavior.opaque,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Icon(Icons.more_horiz,
                            size: 18, color: pal.tertiary),
                      ),
                    ),
                  ],
                ),
                Container(
                  margin: const EdgeInsets.only(top: 12),
                  padding: const EdgeInsets.only(top: 10),
                  decoration: BoxDecoration(
                    border: Border(
                        top: BorderSide(color: pal.separator, width: 0.5)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('$symbol${fmtMoney(amount)}',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: (p['type'] == 'income')
                                  ? pal.green
                                  : pal.red)),
                      Text(
                          p['repayMethod'] == 'equalPrincipal' ? ' 起/期' : ' /期',
                          style:
                              TextStyle(fontSize: 10.5, color: pal.tertiary)),
                      const Spacer(),
                      Flexible(
                        child: Text(
                          isDone
                              ? '已还清 · $paid/$periods 期'
                              : '已还 $paid/$periods 期 · 剩本金 $symbol${fmtMoney(remain)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: TextStyle(fontSize: 10.5, color: pal.tertiary),
                        ),
                      ),
                    ],
                  ),
                ),
                if (periods > 0) ...[
                  const SizedBox(height: 9),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: pct,
                      minHeight: 4,
                      backgroundColor: pal.track,
                      valueColor: AlwaysStoppedAnimation<Color>(
                          isDone ? pal.posGreen : pal.tint),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _badge(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(6)),
        child: Text(text,
            style: TextStyle(
                fontSize: 9.5, fontWeight: FontWeight.w700, color: color)),
      );

  // ---------------------------------------------------------------- 周期管理
  Widget _buildCycle(Store store) {
    final symbol = symbolOf(store.baseCurrency());
    final rules = store.state.periodicBills.toList();

    double perMonth(Map<String, dynamic> p) {
      final freq = '${p['freq'] ?? 'month'}';
      final n = (p['interval'] is num && (p['interval'] as num) > 0)
          ? (p['interval'] as num).toInt()
          : 1;
      final a = (p['amount'] is num) ? (p['amount'] as num).toDouble() : 0.0;
      if (freq == 'day') return a * 30 / n;
      if (freq == 'week') return a * (52 / 12) / n;
      return a / n;
    }

    double sumOf(String type) => rules
        .where(
            (p) => p['enabled'] != false && '${p['type'] ?? 'expense'}' == type)
        .fold(0.0, (s, p) => s + perMonth(p));

    return IcosPage(
      title: '周期管理',
      actions: [pageAction(icon: Icons.add, onTap: _addPeriodicBill)],
      children: [
        if (rules.isNotEmpty) ...[
          const SizedBox(height: 2),
          Container(
            decoration: BoxDecoration(
                color: pal.surface, borderRadius: BorderRadius.circular(18)),
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      Text(tr('每月固定支出'),
                          style: TextStyle(fontSize: 11, color: pal.secondary)),
                      const SizedBox(height: 4),
                      Text('$symbol${fmtMoney(sumOf('expense'))}',
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: pal.red)),
                    ],
                  ),
                ),
                Container(width: 0.5, height: 30, color: pal.separator),
                Expanded(
                  child: Column(
                    children: [
                      Text(tr('每月固定收入'),
                          style: TextStyle(fontSize: 11, color: pal.secondary)),
                      const SizedBox(height: 4),
                      Text('$symbol${fmtMoney(sumOf('income'))}',
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: pal.green)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
          child: Text('${rules.length} 条规则',
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: pal.tertiary)),
        ),
        if (rules.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 26),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: pal.separator, width: 1),
            ),
            child: emptyState(
                icon: Icons.repeat_outlined,
                title: '暂无规则',
                text: '点击右上角 ＋ 添加',
                pad: 24),
          )
        else
          card([
            for (final p in rules)
              () {
                final cat = store.category('${p['catId']}');
                return optionRow(
                  iconChild: iconTile(
                    icon: cat?.icon ?? '',
                    fallback: cat?.name ?? '周',
                    color: cat?.color ?? '#0A84FF',
                    size: 34,
                    radius: 10,
                  ),
                  title: '${p['name'] ?? '周期'}',
                  sub: '${_freq(p)} · 下次 ${_nextLabel(store, p)} · '
                      '${p['type'] == 'income' ? '+' : '-'}$symbol${fmtMoney((p['amount'] is num) ? p['amount'] as num : 0)}'
                      ' · ${_ruleStatus(store, p)}',
                  onTap: () => _billActions(p),
                );
              }(),
          ]),
      ],
    );
  }

  String _ruleStatus(Store store, Map<String, dynamic> p) {
    if (p['enabled'] == false) return '已暂停';
    final done = store.periodicBillDoneThisMonth('${p['id']}', _month) > 0;
    if (done) return '${p['freq'] ?? 'month'}' == 'month' ? '本月已生成' : '已生成';
    return '待生成';
  }

  String _nextLabel(Store store, Map<String, dynamic> p) {
    final next = store.periodicBillNext(p);
    return next == null ? '—' : '${next.month}月${next.day}日';
  }

  /// 每月日期文案：31 即「月末最后一天」；29~31 遇短月取当月最后一天
  String _dayLabel(dynamic day) {
    final d = (day is num) ? day.toInt() : (int.tryParse('$day') ?? 1);
    return d == 31 ? '月末' : '$d 日';
  }

  String _freq(Map<String, dynamic> p) {
    final freq = '${p['freq'] ?? 'month'}';
    final interval = p['interval'] is num ? (p['interval'] as num).toInt() : 1;
    final label = freq == 'day' ? '天' : (freq == 'week' ? '周' : '月');
    final day = p['day'];
    final tail = freq == 'week'
        ? ' 周${'日一二三四五六'[(p['weekday'] is num ? (p['weekday'] as num).toInt() : 0)]}'
        : (freq == 'month' && day != null ? ' ${_dayLabel(day)}' : '');
    return interval <= 1 ? '每$label$tail' : '每 $interval $label$tail';
  }

  // ---------- 分期操作 ----------
  void _installmentActions(Map<String, dynamic> p) {
    Navigator.of(context)
        .push(MaterialPageRoute(
      builder: (_) =>
          InstallmentDetailPage(controller: c, planId: '${p['id']}'),
    ))
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  // ---------- 周期规则操作 ----------
  void _billActions(Map<String, dynamic> p) {
    final store = _store!;
    showOptionDialog<void>(
        context: context,
        bare: true,
        builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      children: [
                        SheetOptionCard(
                          title: '立即记一笔',
                          fullWidth: true,
                          solid: true,
                          onTap: () {
                            store.runPeriodicBillNow('${p['id']}');
                            c.commit();
                            Navigator.pop(ctx);
                          },
                        ),
                        const SizedBox(height: 6),
                        SheetOptionCard(
                          title: '删除规则',
                          danger: true,
                          fullWidth: true,
                          solid: true,
                          onTap: () async {
                            final ok = await askConfirm(
                                context, '删除周期规则', '只删除规则，已生成的账单会保留。确定吗？');
                            if (ok == true) {
                              store.removePeriodicBill('${p['id']}');
                              c.commit();
                            }
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
                    child: SheetCancelButton(
                        solid: true, onTap: () => Navigator.pop(ctx)),
                  ),
                ],
              ),
            ));
  }

  // ---------- 新增 ----------
  Future<void> _addInstallment() async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => InstallmentFormPage(controller: c, kind: _kind),
    ));
    if (ok == true) {
      if (!mounted) return;
      setState(() {});
      _toast('已添加${_kind == 'consume' ? '消费' : '账单'}分期');
    }
  }

  Future<void> _addPeriodicBill() async {
    final store = _store!;
    final nameCtl = TextEditingController();
    final amountCtl = TextEditingController();
    final dayCtl = TextEditingController(text: '${DateTime.now().day}');
    String freq = 'month';
    final expenseCats =
        store.state.categories.where((c) => c.type != 'income').toList();
    String? catId = expenseCats.isEmpty ? null : expenseCats.first.id;
    final accounts = store.state.accounts
        .where((a) =>
            !a.hidden &&
            a.type != 'rc' &&
            a.type != 'receivable' &&
            a.type != 'payable')
        .toList();
    String? accountId = accounts.isNotEmpty ? accounts.first.id : null;

    // 统一 iOS 表单行：左侧固定标签，右侧输入，避免字段互相重叠
    Widget fieldRow(String label, TextEditingController ctl,
            {String? hint, TextInputType? keyboard}) =>
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
          child: Row(children: [
            SizedBox(
                width: 64,
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: pal.label))),
            Expanded(
              child: TextField(
                controller: ctl,
                keyboardType: keyboard,
                style: TextStyle(fontSize: 13.5, color: pal.label),
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: TextStyle(fontSize: 13, color: pal.tertiary),
                  border: InputBorder.none,
                  isDense: true,
                ),
              ),
            ),
          ]),
        );

    final ok = await showAppSheet<bool>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(
              builder: (ctx, setSt) => SafeArea(
                child: Padding(
                  padding: EdgeInsets.only(
                      bottom: MediaQuery.of(ctx).viewInsets.bottom),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(children: [
                          Text(tr('新增周期规则'),
                              style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: pal.label)),
                          const Spacer(),
                          closeButton(() => Navigator.pop(ctx)),
                        ]),
                        Text(tr('到设定日期自动生成一笔支出账单'),
                            style: TextStyle(
                                fontSize: 11.5, color: pal.secondary)),
                        const SizedBox(height: 12),
                        card([
                          fieldRow('名称', nameCtl, hint: '如：房租'),
                          appNumberField(ctx,
                              label: '金额',
                              ctl: amountCtl,
                              onChanged: () => setSt(() {})),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
                            child: Row(children: [
                              SizedBox(
                                  width: 64,
                                  child: Text(tr('频率'),
                                      style: TextStyle(
                                          fontSize: 13, color: pal.label))),
                              Expanded(
                                child: Wrap(
                                  alignment: WrapAlignment.end,
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (final f in [
                                      ('month', '每月'),
                                      ('week', '每周'),
                                      ('day', '按天')
                                    ])
                                      pillChip(
                                          label: f.$2,
                                          selected: freq == f.$1,
                                          onTap: () =>
                                              setSt(() => freq = f.$1)),
                                  ],
                                ),
                              ),
                            ]),
                          ),
                          fieldRow(
                            freq == 'week'
                                ? '周几'
                                : freq == 'day'
                                    ? '间隔'
                                    : '日期',
                            dayCtl,
                            hint: freq == 'week'
                                ? '0=周日，1~6'
                                : freq == 'day'
                                    ? '每隔几天生成一次'
                                    : '1~31，31=月末',
                            keyboard: TextInputType.number,
                          ),
                        ]),
                        const SizedBox(height: 10),
                        card([
                          GestureDetector(
                            onTap: () async {
                              final picked = await showCategoryPicker(
                                  context, store,
                                  selected: catId);
                              if (picked != null) setSt(() => catId = picked);
                            },
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
                              child: Row(
                                children: [
                                  SizedBox(
                                      width: 64,
                                      child: Text(tr('分类'),
                                          style: TextStyle(
                                              fontSize: 13, color: pal.label))),
                                  iconTile(
                                    icon:
                                        store.category(catId ?? '')?.icon ?? '',
                                    fallback:
                                        store.category(catId ?? '')?.name ??
                                            '分',
                                    color: store.category(catId ?? '')?.color ??
                                        '#0A84FF',
                                    size: 26,
                                    radius: 8,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                        store.category(catId ?? '')?.name ??
                                            '请选择分类',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 13, color: pal.label)),
                                  ),
                                  Icon(Icons.chevron_right,
                                      size: 16, color: pal.tertiary),
                                ],
                              ),
                            ),
                          ),
                          formPickerRow(
                            label: '账户',
                            value: store.account(accountId)?.displayName ?? '请选择',
                            onTap: () async {
                              final picked = await showAppPickerSheet(
                                ctx,
                                title: '选择账户',
                                options: [
                                  for (final a in accounts) (a.id, a.displayName)
                                ],
                                selected: accountId,
                              );
                              if (picked != null)
                                setSt(() => accountId = picked);
                            },
                          ),
                        ]),
                        const SizedBox(height: 16),
                        primaryButton('保存', () => Navigator.pop(ctx, true)),
                      ],
                    ),
                  ),
                ),
              ),
            ));
    if (ok != true) return;
    final amount = inputNumber(amountCtl.text.trim());
    if (amount <= 0) {
      _toast('请输入大于 0 的金额');
      return;
    }
    if (catId == null) {
      _toast('请先添加一个分类');
      return;
    }
    if (accountId == null) {
      _toast('请先添加一个账户');
      return;
    }
    final n = int.tryParse(dayCtl.text) ?? 1;
    store.addPeriodicBill({
      'name': nameCtl.text.trim().isEmpty ? '周期' : nameCtl.text.trim(),
      'amount': amount,
      'freq': freq,
      'interval': freq == 'day' ? (n <= 0 ? 1 : n) : 1,
      'day': freq == 'month' ? n.clamp(1, 31) : 1,
      'weekday': freq == 'week' ? n.clamp(0, 6) : 0,
      'catId': catId,
      'accountId': accountId,
      'type': 'expense',
    });
    c.commit();
    _toast('已添加周期规则，到设定日期会自动生成账单');
  }
}
