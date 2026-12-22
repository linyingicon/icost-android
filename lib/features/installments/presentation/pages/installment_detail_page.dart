import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/features/installments/presentation/pages/installment_form_page.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 分期详情：计划概览 + 逐期还款 / 提前结清 / 退款 / 编辑 / 归档 / 删除。
class InstallmentDetailPage extends StatefulWidget {
  final AppController controller;
  final String planId;

  const InstallmentDetailPage({
    super.key,
    required this.controller,
    required this.planId,
  });

  @override
  State<InstallmentDetailPage> createState() => _InstallmentDetailPageState();
}

class _InstallmentDetailPageState extends State<InstallmentDetailPage> {
  AppController get c => widget.controller;
  Store get store => c.store!;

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

  void _refresh() {
    if (mounted) setState(() {});
  }

  Map<String, dynamic>? get _plan {
    for (final p in store.state.periodic) {
      if ('${p['id']}' == widget.planId) return p;
    }
    return null;
  }

  void _toast(String msg) {
    if (!mounted) return;
    showAppToast(context, msg);
  }

  String _num(dynamic v) {
    final n = v is num ? v : num.tryParse('$v') ?? 0;
    return fmtMoney(n);
  }

  @override
  Widget build(BuildContext context) {
    final p = _plan;
    if (p == null) {
      return IcosPage(
        title: '分期详情',
        children: [
          emptyState(
              icon: Icons.receipt_long_outlined,
              title: '分期不存在',
              text: '可能已被删除',
              pad: 40),
        ],
      );
    }
    final planCur = '${p['currency'] ?? store.baseCurrency()}';
    final symbol = symbolOf(planCur);
    final list = store.ensureInstallments(p);
    final periods = (p['periods'] is num) ? (p['periods'] as num).toInt() : 0;
    final paid = store.periodicPaidCount(p);
    final remain = store.periodicRemainingPrincipal(p);
    final next = store.nextPendingInstallment(p);
    final method = p['repayMethod'] == 'equalPrincipal' ? '等额本金' : '等额本息';
    final rate = (p['annualRate'] is num) ? (p['annualRate'] as num) : 0;
    final mode = '${p['mode'] ?? 'legacy'}';
    final modeLabel =
        mode == 'accrual' ? '权责发生' : (mode == 'cash' ? '现金流' : '旧版自动记账');
    final archived = p['archived'] == true;
    final kindLabel = '${p['kind'] ?? 'bill'}' == 'consume' ? '消费分期' : '账单分期';

    return IcosPage(
      title: '${p['name'] ?? '分期'}',
      subtitle: '$kindLabel · $modeLabel${archived ? ' · 已归档' : ''}',
      actions: [
        pageAction(
          icon: Icons.edit_outlined,
          onTap: () => _edit(p),
        ),
      ],
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      footer: next == null
          ? null
          : SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: pal.tint,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () => _repaySeq(_seqOf(next)),
                child: Text(
                    '还本期（第 ${_seqOf(next)} 期 · $symbol${_num(next['amount'])}）',
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w600)),
              ),
            ),
      children: [
        _hero(p, symbol, paid, periods, remain),
        const SizedBox(height: 16),
        _section('还款概览', [
          _infoRow('本金', '$symbol${_num(p['principal'])}'),
          _infoRow('已还 / 总期数', '$paid / $periods 期'),
          _infoRow('剩余本金', '$symbol${_num(remain)}'),
          _infoRow('还款方式', method),
          _infoRow('余数规则',
              '${p['remainderRule'] ?? 'last'}' == 'first' ? '首期补差' : '末期补差'),
          _infoRow('年化利率', rate > 0 ? '${rate.toStringAsFixed(1)}%' : '免息'),
          _infoRow('入账周期',
              '每月 · 首期入账 ${p['firstDueDate'] ?? p['startDate'] ?? '—'}'),
          _infoRow(
              '${p['kind'] ?? 'bill'}' == 'consume' ? '从第几期开始入账' : '开始生成期数',
              '第 ${p['billStartSeq'] ?? 1} 期起'),
          _infoRow('记账模式', modeLabel),
          if ('${p['liabilityAccountId'] ?? ''}'.isNotEmpty)
            _infoRow('负债账户',
                store.account('${p['liabilityAccountId']}')?.displayName ?? '已删除账户'),
          if ('${p['kind'] ?? 'bill'}' == 'bill' &&
              '${p['repayAccountId'] ?? ''}'.isNotEmpty)
            _infoRow('还款账户',
                store.account('${p['repayAccountId']}')?.displayName ?? '已删除账户'),
          if ('${p['note'] ?? ''}'.isNotEmpty) _infoRow('备注', '${p['note']}'),
        ]),
        _sectionHead('还款期次', '$paid/$periods'),
        if (list.isEmpty)
          emptyState(
              icon: Icons.event_note_outlined,
              title: '暂无期次',
              text: '请检查期数与首期还款日',
              pad: 26)
        else
          for (final inst in list) _periodRow(p, inst, symbol),
        const SizedBox(height: 16),
        _section('操作', [
          _actionRow(Icons.flag_outlined, '提前结清（仅还剩余本金）', pal.orange,
              () => _settle(p)),
          _actionRow(Icons.undo, '退款 / 冲销', pal.tint, () => _refund(p)),
          _actionRow(
              Icons.edit_outlined, '编辑分期信息', pal.secondary, () => _edit(p)),
          _actionRow(
              archived ? Icons.unarchive_outlined : Icons.archive_outlined,
              archived ? '恢复分期' : '归档分期',
              pal.secondary,
              () => _toggleArchive(p)),
          _actionRow(Icons.delete_outline, '删除分期', pal.red, () => _delete(p)),
        ]),
        if (store.periodicHasPaid(p))
          Padding(
            padding: const EdgeInsets.only(top: 8, left: 4),
            child: Text(tr('已有还款记录的分期只能归档，不能删除。'),
                style: TextStyle(fontSize: 11.5, color: pal.tertiary)),
          ),
      ],
    );
  }

  int _seqOf(Map<String, dynamic> inst) {
    final v = inst['seq'];
    return v is num ? v.toInt() : (int.tryParse('$v') ?? 1);
  }

  Widget _hero(Map<String, dynamic> p, String symbol, int paid, int periods,
      num remain) {
    final pct = periods > 0 ? (paid / periods).clamp(0.0, 1.0) : 0.0;
    final isDone = periods > 0 && paid >= periods;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: '${p['kind'] ?? 'bill'}' == 'consume'
              ? const [Color(0xFF6A5CFF), Color(0xFF9B6BFF)]
              : [pal.tint, pal.tint],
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
              Expanded(
                child: Text(
                    '${p['kind'] ?? 'bill'}' == 'consume' ? '消费分期' : '账单分期',
                    style: TextStyle(
                        fontSize: 12,
                        color: Colors.white.withValues(alpha: 0.85))),
              ),
              Text(isDone ? '已还清' : '剩余本金',
                  style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.85))),
            ],
          ),
          const SizedBox(height: 2),
          Text(isDone ? '完成' : '$symbol${_num(remain)}',
              style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  color: Colors.white)),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: pct,
              minHeight: 5,
              backgroundColor: Colors.white.withValues(alpha: 0.25),
              valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
            ),
          ),
          const SizedBox(height: 8),
          Text('已还 $paid / $periods 期',
              style: TextStyle(
                  fontSize: 11.5, color: Colors.white.withValues(alpha: 0.92))),
        ],
      ),
    );
  }

  Widget _section(String title, List<Widget> rows) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [groupTitle(title), card(rows)],
      );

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

  Widget _infoRow(String label, String value) =>
      settingRow(label: label, value: value);

  Widget _actionRow(
          IconData icon, String title, Color color, VoidCallback onTap) =>
      optionRow(
          icon: icon,
          iconColor: color,
          title: title,
          titleColor: color,
          onTap: onTap);

  Widget _periodRow(
      Map<String, dynamic> p, Map<String, dynamic> inst, String symbol) {
    final st = store.installmentState(inst);
    final seq = _seqOf(inst);
    final due = '${inst['dueDate'] ?? ''}';
    final amount = inst['amount'];
    final color = switch (st) {
      'paid' => pal.green,
      'posted' => pal.tint,
      'overdue' => pal.red,
      'void' => pal.tertiary,
      _ => pal.secondary,
    };
    final skipped = st == 'void' && inst['skipped'] == true;
    final label = switch (st) {
      'paid' => '已还',
      'posted' => '已入账',
      'overdue' => '逾期',
      'void' => skipped ? '跳过' : '作废',
      _ => '待还',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        onTap: () => _periodSheet(p, inst),
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(14)),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(9)),
                child: Text('$seq',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: color)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('第 $seq 期 · $symbol${_num(amount)}',
                        style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: pal.label)),
                    const SizedBox(height: 2),
                    Text(
                        '到期 $due · 本金 $symbol${_num(inst['principal'])}'
                        '${_num(inst['interest']) == '0.00' ? '' : ' · 利息 $symbol${_num(inst['interest'])}'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: pal.tertiary)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6)),
                child: Text(label,
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: color)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _periodSheet(Map<String, dynamic> p, Map<String, dynamic> inst) {
    final st = store.installmentState(inst);
    final symbol = symbolOf('${p['currency'] ?? store.baseCurrency()}');
    final seq = _seqOf(inst);
    showAppSheet<void>(
        context: context,
        builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  optionRow(
                    title: '第 $seq 期',
                    sub:
                        '到期 ${inst['dueDate'] ?? '—'} · 应还 $symbol${_num(inst['amount'])}',
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                  ),
                  const Divider(height: 1),
                  if (st == 'pending' || st == 'overdue')
                    pickRow(
                      icon: Icons.add_circle_outline,
                      title: '还这一期',
                      selected: false,
                      onTap: () {
                        Navigator.pop(ctx);
                        _repaySeq(seq);
                      },
                    ),
                  if (st == 'paid')
                    optionRow(
                      icon: Icons.check_circle_outline,
                      iconColor: pal.green,
                      title:
                          '已还 $symbol${_num(inst['paidAmount'] ?? inst['amount'])}',
                      sub: '${inst['paidAt'] ?? ''}',
                    ),
                  if (st == 'posted')
                    optionRow(
                      icon: Icons.event_available,
                      title: '该期已入账',
                      sub: '开始生成期数之前的期次默认已入账，不再生成新账单',
                    ),
                  if (st == 'void')
                    optionRow(
                      icon: Icons.block,
                      iconColor: Colors.grey,
                      title: inst['skipped'] == true ? '该期不生成账单（已跳过）' : '该期已作废',
                    ),
                ],
              ),
            ));
  }

  void _repaySeq(int seq) {
    final p = _plan;
    if (p == null) return;
    if ('${p['kind'] ?? 'bill'}' == 'bill' &&
        '${p['repayAccountId'] ?? ''}'.isEmpty) {
      _toast('请先编辑分期，选择还款账户');
      return;
    }
    final rec = store.repayInstallment('${p['id']}', seq);
    c.commit();
    _toast(rec == null ? '该期已还清或已作废' : '已记录第 $seq 期还款');
  }

  Future<void> _settle(Map<String, dynamic> p) async {
    if ('${p['kind'] ?? 'bill'}' == 'bill' &&
        '${p['repayAccountId'] ?? ''}'.isEmpty) {
      _toast('请先编辑分期，选择还款账户');
      return;
    }
    final ok = await askConfirm(context, '提前结清', '将生成一笔剩余本金的账单并结束该分期，确定吗？',
        okText: '结清');
    if (ok != true) return;
    store.settleInstallment('${p['id']}');
    c.commit();
    _toast('已提前结清');
  }

  Future<void> _refund(Map<String, dynamic> p) async {
    final symbol = symbolOf('${p['currency'] ?? store.baseCurrency()}');
    final remain = store.periodicRemainingPrincipal(p);
    final v = await appAskNumber(context,
        title: '退款金额', initial: remain.toDouble(), prefix: symbol);
    if (v == null) return;
    store.refundInstallment('${p['id']}', amount: v);
    c.commit();
    _toast('已生成退款记录');
  }

  void _toggleArchive(Map<String, dynamic> p) {
    final next = p['archived'] != true;
    store.setInstallmentArchived('${p['id']}', next);
    c.commit();
    _toast(next ? '已归档' : '已恢复');
  }

  Future<void> _delete(Map<String, dynamic> p) async {
    if (store.periodicHasPaid(p)) {
      _toast('已有还款记录的分期只能归档，不能删除');
      return;
    }
    final ok =
        await askConfirm(context, '删除分期', '将同时删除该分期尚未还款的期次，确定吗？', okText: '删除');
    if (ok != true) return;
    final done = store.deleteInstallment('${p['id']}');
    c.commit();
    if (done) {
      if (mounted) Navigator.pop(context);
    } else {
      _toast('已有还款记录，无法删除');
    }
  }

  Future<void> _edit(Map<String, dynamic> p) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => InstallmentFormPage(
        controller: c,
        kind: '${p['kind'] ?? 'bill'}',
        plan: p,
      ),
    ));
    if (mounted) setState(() {});
  }
}
