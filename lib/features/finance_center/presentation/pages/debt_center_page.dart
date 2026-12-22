import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/domain/debt_math.dart';
import 'package:youshu_app/features/finance_center/domain/debt_service.dart';
import 'package:youshu_app/features/finance_center/presentation/widgets/fin_common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';

/// 债务管理中心：信用卡 / 应付之外的贷款、借款统一登记，
/// 支持等额本息 / 等额本金 / 自定义计划、剩余还款计划表、提前还款模拟、
/// 登记还款（扣减剩余本金，可选同时生成账本支出流水）与月还款压力。
class DebtCenterPage extends StatefulWidget {
  final AppController controller;
  const DebtCenterPage({super.key, required this.controller});

  @override
  State<DebtCenterPage> createState() => _DebtCenterPageState();
}

class _DebtCenterPageState extends State<DebtCenterPage> {
  bool _showSettled = false;

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const SizedBox.shrink();
    final sum = DebtService.summary(store);
    final all = store.debtAccounts.map(DebtView.new).toList()
      ..sort((a, b) {
        if (a.settled != b.settled) return a.settled ? 1 : -1;
        return b.remainingCents.compareTo(a.remainingCents);
      });
    final active = all.where((d) => !d.settled).toList();
    final settled = all.where((d) => d.settled).toList();

    return IcosPage(
      title: '债务管理',
      actions: [
        tabAction(Icons.add, () => _editor(context)),
      ],
      children: [
        const SizedBox(height: 2),
        finCard(
          title: '负债总览',
          subtitle: '总负债 = 信用卡 + 应付待付 + 债务中心独立贷款 / 借款（与账户负债去重）',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('总负债'),
                  style: TextStyle(fontSize: 11.5, color: pal.secondary)),
              const SizedBox(height: 3),
              Text(finAmt(store, sum.totalDebt),
                  style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                      color: sum.totalDebt > 0 ? pal.red : pal.label)),
              const SizedBox(height: 10),
              finMetrics([
                ('信用卡', finAmt(store, sum.creditCardDebt), pal.red),
                ('应付待付', finAmt(store, sum.payableDebt), pal.orange),
                ('独立贷款/借款', finAmt(store, sum.standaloneDebt), pal.tint),
              ]),
              const SizedBox(height: 10),
              Container(height: 0.5, color: pal.separator),
              const SizedBox(height: 10),
              finMetrics([
                ('本月应还（债务）', finAmt(store, sum.thisMonthDue), pal.label),
                ('近 30 天应还', finAmt(store, sum.next30DaysDue), pal.label),
                (
                  '月还款压力',
                  sum.pressureRatio == null
                      ? '—'
                      : '${(sum.pressureRatio! * 100).toStringAsFixed(1)}%',
                  sum.pressureRatio == null
                      ? null
                      : (sum.pressureRatio! > 0.5
                          ? pal.red
                          : (sum.pressureRatio! > 0.3
                              ? pal.orange
                              : pal.green))
                ),
              ]),
              const SizedBox(height: 6),
              Text(
                sum.pressureRatio == null
                    ? '近 3 个月没有收入记录，暂无法计算月还款压力'
                    : '月还款压力 = 本月应还 ÷ 近 3 个完整月平均收入（${finAmt(store, sum.avgMonthlyIncome)}）',
                style: TextStyle(fontSize: 11, color: pal.secondary),
              ),
            ],
          ),
        ),
        if (sum.pressureRatio != null && sum.pressureRatio! > 0.5)
          finNote(
            '本月债务还款已超过月均收入的 50%，建议优先偿还高利率债务，或在「提前还款模拟」中评估缩短期限的效果。',
            color: pal.red,
            icon: Icons.warning_amber_rounded,
          ),
        const SizedBox(height: 4),
        if (all.isEmpty)
          emptyState(
            icon: Icons.account_balance_outlined,
            title: '还没有登记债务',
            text: '信用卡欠款会在上面自动汇总；点击右上角 + 登记房贷、车贷、消费贷或亲友借款，'
                '即可生成还款计划并计算月供与利息',
            pad: 26,
          )
        else ...[
          for (final d in active) _debtCard(context, store, d),
          if (settled.isNotEmpty) ...[
            Pressable(
              onTap: () => setState(() => _showSettled = !_showSettled),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('已结清（${settled.length}）',
                        style: TextStyle(fontSize: 12.5, color: pal.secondary)),
                    const SizedBox(width: 4),
                    Icon(
                        _showSettled
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        size: 18,
                        color: pal.secondary),
                  ],
                ),
              ),
            ),
            if (_showSettled)
              for (final d in settled) _debtCard(context, store, d),
          ],
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 30),
          child: Text(
            tr('债务中心登记的贷款 / 借款独立计入总负债与净资产；如果它对应的就是某个信用卡 / 应付账户，'
                '请在编辑里关联该账户，系统会自动去重、不重复计算。'),
            style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6),
          ),
        ),
      ],
    );
  }

  Widget _debtCard(BuildContext context, Store store, DebtView d) {
    final cur = d.currency.isEmpty ? store.baseCurrency() : d.currency;
    final sym = symbolOf(cur);
    String money(int cents) => store.state.hideAmounts
        ? '****'
        : '$sym${(cents / 100.0).toStringAsFixed(2)}';
    final linked = d.linkedAccountId.isEmpty ? null : store.account(d.linkedAccountId);
    final rows = d.settled ? const <DebtScheduleRow>[] : DebtService.upcomingSchedule(d.raw);
    final next = rows.isEmpty ? null : rows.first;
    final typeColor = d.type == 'borrow'
        ? pal.orange
        : (d.type == 'other' ? pal.secondary : pal.tint);
    return finCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: (d.settled ? pal.tertiary : typeColor).withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(
                    d.type == 'borrow'
                        ? Icons.handshake_outlined
                        : Icons.account_balance_outlined,
                    size: 19,
                    color: d.settled ? pal.tertiary : typeColor),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(d.name.isEmpty ? '未命名债务' : d.name,
                        style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: pal.label),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        finBadge(DebtService.typeLabel(d.type), color: typeColor),
                        if (!d.settled)
                          finBadge(DebtService.methodLabel(d.method),
                              color: pal.secondary),
                        if (d.annualRatePct > 0)
                          finBadge('年利率 ${d.annualRatePct.toStringAsFixed(2)}%',
                              color: pal.secondary),
                        if (d.settled) finBadge('已结清', color: pal.green),
                        if (linked != null)
                          finBadge('关联 ${linked.name}', color: pal.secondary),
                      ],
                    ),
                  ],
                ),
              ),
              navArrow(Icons.more_horiz, () => _more(context, d)),
            ],
          ),
          if (!d.settled) ...[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('剩余本金',
                          style: TextStyle(fontSize: 11, color: pal.secondary)),
                      const SizedBox(height: 2),
                      Text(money(d.remainingCents),
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: pal.red)),
                    ],
                  ),
                ),
                Text('已还 ${(d.progress * 100).toStringAsFixed(1)}%',
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: pal.green)),
              ],
            ),
            const SizedBox(height: 6),
            finBar(d.progress, color: pal.green, height: 6),
            const SizedBox(height: 6),
            Text(
              '总本金 ${money(d.principalCents)} · 共 ${d.termMonths} 期'
              '${next == null ? '' : ' · 下次还款 ${dateKey(next.dueDate)}（第 ${next.seq} 期）'}',
              style: TextStyle(fontSize: 11.5, color: pal.secondary),
            ),
            if (next != null) ...[
              const SizedBox(height: 2),
              Text(
                '下期应还 ${money(next.paymentCents)}（本金 ${money(next.principalCents)} + 利息 ${money(next.interestCents)}）',
                style: TextStyle(fontSize: 11.5, color: pal.secondary),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Pressable(
                    onTap: () => _repaySheet(context, d),
                    child: Container(
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: pal.tint.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text('登记还款',
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: pal.tint)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Pressable(
                    onTap: () => _scheduleSheet(context, d),
                    child: Container(
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: pal.surfaceAlt,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text('还款计划（${rows.length} 期）',
                          style: TextStyle(
                              fontSize: 13, color: pal.secondary)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 新建 / 编辑
  // ---------------------------------------------------------------------------
  Future<void> _editor(BuildContext context, {DebtView? editing}) async {
    final store = widget.controller.store!;
    final base = store.baseCurrency();
    final nameCtl = TextEditingController(text: editing?.name ?? '');
    final principalCtl = TextEditingController(
        text: editing == null ? '' : (editing.principalCents / 100.0).toStringAsFixed(2));
    final remainingCtl = TextEditingController(
        text: editing == null ? '' : (editing.remainingCents / 100.0).toStringAsFixed(2));
    final rateCtl = TextEditingController(
        text: editing == null || editing.annualRatePct == 0
            ? ''
            : '${editing.annualRatePct}');
    final termCtl =
        TextEditingController(text: editing == null ? '12' : '${editing.termMonths}');
    final noteCtl = TextEditingController(text: editing?.note ?? '');
    String type = editing?.type ?? 'loan';
    String method = editing?.method ?? 'equal_installment';
    DateTime firstDue = editing?.firstDueDate ??
        DateTime(DateTime.now().year, DateTime.now().month + 1, DateTime.now().day);
    String? linkedAccountId =
        editing == null || editing.linkedAccountId.isEmpty ? null : editing.linkedAccountId;
    bool separateRemaining = editing != null && editing.remainingCents != editing.principalCents;
    final debtAccounts = store.state.accounts
        .where((a) => a.isDebt && a.id != 'saving')
        .toList();

    await showFinSheet<void>(context,
        title: editing == null ? '登记债务' : '编辑债务', builder: (ctx) {
      return StatefulBuilder(builder: (ctx, setSheet) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            finNote('等额本息 / 等额本金会按「本金、年利率、期数、首期还款日」自动生成完整还款计划；'
                '已有贷款请填写当前剩余本金（不填默认等于总本金）。'),
            finFormLabel('债务名称'),
            finTextField(nameCtl, hint: '例如：房贷 / 车贷 / 消费贷'),
            finFormLabel('债务类型'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in const [('loan', '贷款'), ('borrow', '借款'), ('other', '其他负债')])
                  pillChip(
                    label: t.$2,
                    selected: type == t.$1,
                    onTap: () => setSheet(() => type = t.$1),
                  ),
              ],
            ),
            finFormLabel('总本金（${symbolOf(editing?.currency ?? base)}）'),
            finTextField(principalCtl,
                hint: '0.00',
                keyboardType: const TextInputType.numberWithOptions(decimal: true)),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text('剩余本金与总本金不同（例如已还了一部分）',
                      style: TextStyle(fontSize: 13, color: pal.label)),
                ),
                icosSwitch(separateRemaining, (v) => setSheet(() => separateRemaining = v)),
              ],
            ),
            if (separateRemaining) ...[
              finFormLabel('当前剩余本金'),
              finTextField(remainingCtl,
                  hint: '0.00',
                  keyboardType: const TextInputType.numberWithOptions(decimal: true)),
            ],
            finFormLabel('年利率（%，无息填 0）'),
            finTextField(rateCtl,
                hint: '例如 4.2',
                keyboardType: const TextInputType.numberWithOptions(decimal: true)),
            if (!separateRemaining || editing == null) ...[
              finFormLabel('剩余期数（月）'),
              finTextField(termCtl, hint: '12', keyboardType: TextInputType.number),
            ],
            finFormLabel('还款方式'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in const [
                  ('equal_installment', '等额本息'),
                  ('equal_principal', '等额本金'),
                ])
                  pillChip(
                    label: m.$2,
                    selected: method == m.$1,
                    onTap: () => setSheet(() => method = m.$1),
                  ),
              ],
            ),
            finFormLabel('首期 / 下次还款日'),
            Pressable(
              onTap: () async {
                final now = DateTime.now();
                final picked = await showAppDatePicker(
                  context: ctx,
                  initialDate: firstDue,
                  firstDate: DateTime(now.year - 20),
                  lastDate: DateTime(now.year + 40),
                );
                if (picked != null) {
                  setSheet(() => firstDue = DateTime(picked.year, picked.month, picked.day));
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                decoration: BoxDecoration(
                  color: pal.surfaceAlt,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(dateKey(firstDue),
                          style: TextStyle(fontSize: 14, color: pal.label)),
                    ),
                    Icon(Icons.calendar_today_outlined, size: 15, color: pal.tertiary),
                  ],
                ),
              ),
            ),
            finFormLabel('关联负债账户（可选，避免重复计入总负债）'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                pillChip(
                  label: '不关联（独立计入）',
                  selected: linkedAccountId == null,
                  onTap: () => setSheet(() => linkedAccountId = null),
                ),
                for (final a in debtAccounts)
                  pillChip(
                    label: a.displayName,
                    selected: linkedAccountId == a.id,
                    onTap: () => setSheet(() => linkedAccountId = a.id),
                  ),
              ],
            ),
            finFormLabel('备注（可选）'),
            finTextField(noteCtl, hint: '贷款机构、合同编号等'),
            finSheetActions(ctx, okText: editing == null ? '保存并生成计划' : '保存', onOk: () {
              final name = nameCtl.text.trim();
              final principal = ((inputDouble(principalCtl.text.trim()) * 100).round());
              if (name.isEmpty) {
                showAppToast(context, '请输入债务名称');
                return;
              }
              if (principal <= 0) {
                showAppToast(context, '总本金需大于 0');
                return;
              }
              final remaining = separateRemaining
                  ? (inputDouble(remainingCtl.text.trim()) * 100).round()
                  : principal;
              final rate = inputDouble(rateCtl.text.trim());
              final term = int.tryParse(termCtl.text.trim()) ?? (editing?.termMonths ?? 12);
              if (editing == null) {
                final item = store.addDebtAccount({
                  'name': name,
                  'type': type,
                  'principalCents': principal,
                  'remainingCents': remaining.clamp(0, principal),
                  'principalSameAsRemaining': false,
                  'annualRatePct': rate,
                  'termMonths': term,
                  'method': method,
                  'startDate': dateKey(DateTime.now()),
                  'firstDueDate': dateKey(firstDue),
                  'paymentDay': firstDue.day,
                  'currency': base,
                  'linkedAccountId': linkedAccountId ?? '',
                  'note': noteCtl.text.trim(),
                });
                DebtService.saveSchedule(store, '${item['id']}');
                showAppToast(context, '已登记并生成还款计划');
              } else {
                store.updateDebtAccount(editing.id, {
                  'name': name,
                  'type': type,
                  'principalCents': principal,
                  'remainingCents': remaining.clamp(0, principal),
                  'annualRatePct': rate,
                  'termMonths': term,
                  'method': method,
                  'firstDueDate': dateKey(firstDue),
                  'paymentDay': firstDue.day,
                  'linkedAccountId': linkedAccountId ?? '',
                  'note': noteCtl.text.trim(),
                });
                DebtService.saveSchedule(store, editing.id);
                showAppToast(context, '已保存并重新生成计划');
              }
              widget.controller.commit();
              Navigator.pop(ctx);
            }),
          ],
        );
      });
    });
  }

  // ---------------------------------------------------------------------------
  // 还款计划表
  // ---------------------------------------------------------------------------
  Future<void> _scheduleSheet(BuildContext context, DebtView d) async {
    final store = widget.controller.store!;
    final cur = d.currency.isEmpty ? store.baseCurrency() : d.currency;
    final sym = symbolOf(cur);
    String money(int cents) => store.state.hideAmounts
        ? '****'
        : '$sym${(cents / 100.0).toStringAsFixed(2)}';
    final rows = DebtService.upcomingSchedule(d.raw);
    await showFinSheet<void>(context, title: '还款计划 · ${d.name}', builder: (ctx) {
      if (rows.isEmpty) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 22),
          child: emptyState(
              icon: Icons.event_note_outlined,
              title: '暂无可展示的计划',
              text: '请检查本金、期数与首期还款日',
              pad: 8),
        );
      }
      final totalInterest = rows.fold<int>(0, (s, r) => s + r.interestCents);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          finNote('按剩余本金 ${money(d.remainingCents)}、剩余 ${rows.length} 期重算；'
              '未来共需支付利息约 ${money(totalInterest)}。模拟基于当前利率不变，实际以合同为准。'),
          const SizedBox(height: 8),
          for (final r in rows.take(80))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 34,
                    child: Text('${r.seq}',
                        style: TextStyle(fontSize: 11.5, color: pal.tertiary)),
                  ),
                  SizedBox(
                    width: 84,
                    child: Text(dateKey(r.dueDate),
                        style: TextStyle(fontSize: 12, color: pal.label)),
                  ),
                  Expanded(
                    child: Text(
                      '本金 ${money(r.principalCents)} / 息 ${money(r.interestCents)}',
                      style: TextStyle(fontSize: 11.5, color: pal.secondary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(money(r.paymentCents),
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: pal.label)),
                ],
              ),
            ),
          const SizedBox(height: 6),
          Text('剩余期末余额 ${money(rows.last.remainingCents)}',
              style: TextStyle(fontSize: 11.5, color: pal.secondary)),
        ],
      );
    });
  }

  // ---------------------------------------------------------------------------
  // 登记还款
  // ---------------------------------------------------------------------------
  Future<void> _repaySheet(BuildContext context, DebtView d) async {
    final store = widget.controller.store!;
    final cur = d.currency.isEmpty ? store.baseCurrency() : d.currency;
    final sym = symbolOf(cur);
    final rows = DebtService.upcomingSchedule(d.raw);
    final next = rows.isEmpty ? null : rows.first;
    final principalCtl = TextEditingController(
        text: ((next?.principalCents ?? d.remainingCents) / 100.0).toStringAsFixed(2));
    final interestCtl = TextEditingController(
        text: ((next?.interestCents ?? 0) / 100.0).toStringAsFixed(2));
    final noteCtl = TextEditingController();
    bool addToLedger = false;
    String? accountId;
    for (final a in store.state.accounts) {
      if (a.id != 'saving' && !a.isDebt) {
        accountId = a.id;
        break;
      }
    }
    final payAccounts =
        store.state.accounts.where((a) => a.id != 'saving' && !a.isDebt).toList();

    await showFinSheet<void>(context, title: '登记还款 · ${d.name}', builder: (ctx) {
      return StatefulBuilder(builder: (ctx, setSheet) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            finNote('剩余本金 ${store.state.hideAmounts ? '****' : '$sym${(d.remainingCents / 100.0).toStringAsFixed(2)}'}（${d.currency}）。'
                '登记后会扣减剩余本金并写入还款记录；开启「同时记账」会额外生成一笔账本支出流水。'),
            finFormLabel('归还本金（$sym）'),
            finTextField(principalCtl,
                hint: '0.00',
                keyboardType: const TextInputType.numberWithOptions(decimal: true)),
            finFormLabel('支付利息（$sym，无息可填 0）'),
            finTextField(interestCtl,
                hint: '0.00',
                keyboardType: const TextInputType.numberWithOptions(decimal: true)),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text('同时记一笔账本支出',
                      style: TextStyle(fontSize: 13, color: pal.label)),
                ),
                icosSwitch(addToLedger, (v) => setSheet(() => addToLedger = v)),
              ],
            ),
            if (addToLedger && payAccounts.isNotEmpty) ...[
              finFormLabel('付款账户'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final a in payAccounts)
                    pillChip(
                      label: a.displayName,
                      selected: accountId == a.id,
                      onTap: () => setSheet(() => accountId = a.id),
                    ),
                ],
              ),
            ],
            finFormLabel('备注（可选）'),
            finTextField(noteCtl, hint: '例如：第 3 期'),
            finSheetActions(ctx, okText: '确认还款', onOk: () {
              final pCents = (inputDouble(principalCtl.text.trim()) * 100).round();
              final iCents = (inputDouble(interestCtl.text.trim()) * 100).round();
              if (pCents <= 0 && iCents <= 0) {
                showAppToast(context, '本金和利息不能同时为 0');
                return;
              }
              final entry = store.recordDebtRepayment(
                d.id,
                principalCents: pCents,
                interestCents: iCents,
                note: noteCtl.text.trim(),
                accountId: addToLedger ? accountId : null,
                addToLedger: addToLedger,
              );
              if (entry == null) {
                showAppToast(context, '登记失败，请检查金额');
                return;
              }
              final after = store.debtAccountRaw(d.id);
              if (after != null && '${after['status']}' != 'settled') {
                DebtService.saveSchedule(store, d.id);
              }
              widget.controller.commit();
              showAppToast(context, '已登记本次还款');
              Navigator.pop(ctx);
            }),
          ],
        );
      });
    });
  }

  // ---------------------------------------------------------------------------
  // 提前还款模拟
  // ---------------------------------------------------------------------------
  Future<void> _prepaySheet(BuildContext context, DebtView d) async {
    final store = widget.controller.store!;
    final cur = d.currency.isEmpty ? store.baseCurrency() : d.currency;
    final sym = symbolOf(cur);
    final extraCtl = TextEditingController();
    String mode = 'shorten';
    await showFinSheet<void>(context, title: '提前还款模拟 · ${d.name}', builder: (ctx) {
      return StatefulBuilder(builder: (ctx, setSheet) {
        final extra = (inputDouble(extraCtl.text.trim()) * 100).round();
        PrepayResult? r;
        if (extra > 0) {
          r = DebtService.simulatePrepay(d.raw, extra, mode);
        }
        String money(int cents) => store.state.hideAmounts
            ? '****'
            : '$sym${(cents / 100.0).toStringAsFixed(2)}';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            finNote('输入额外归还的本金（不超过剩余本金），模拟两种处理方式：'
                '「缩短期限」月供基本不变、更快还完；「降低月供」期限不变、每月压力更小。'),
            finFormLabel('提前还款金额（$sym）'),
            finTextField(extraCtl,
                hint: '0.00',
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setSheet(() {})),
            finFormLabel('处理方式'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                pillChip(
                  label: '缩短期限（省息更多）',
                  selected: mode == 'shorten',
                  onTap: () => setSheet(() => mode = 'shorten'),
                ),
                pillChip(
                  label: '降低月供',
                  selected: mode == 'reduce',
                  onTap: () => setSheet(() => mode = 'reduce'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (r == null)
              Text('输入金额后显示模拟结果',
                  style: TextStyle(fontSize: 12, color: pal.secondary))
            else
              finCard(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    finMetrics([
                      ('节省利息', money(r.savedInterestCents),
                          r.savedInterestCents > 0 ? pal.green : null),
                      (
                        '剩余期数',
                        '${r.baselineMonths} → ${r.newMonths}',
                        r.newMonths < r.baselineMonths ? pal.green : null
                      ),
                      (
                        '首期月供',
                        '${money(r.baselineMonthlyPaymentCents)} → ${money(r.newFirstPaymentCents)}',
                        null
                      ),
                    ]),
                    const SizedBox(height: 8),
                    Text(
                      '利息总额 ${money(r.baselineInterestCents)} → ${money(r.newInterestCents)}'
                      '${r.newEndDate == null ? '' : '，预计 ${dateKey(r.newEndDate!)} 还清'}',
                      style: TextStyle(fontSize: 11.5, color: pal.secondary),
                    ),
                  ],
                ),
              ),
            finSheetActions(ctx, okText: '关闭', onOk: () => Navigator.pop(ctx)),
          ],
        );
      });
    });
  }

  // ---------------------------------------------------------------------------
  // 还款记录
  // ---------------------------------------------------------------------------
  Future<void> _repayRecords(BuildContext context, DebtView d) async {
    final store = widget.controller.store!;
    final cur = d.currency.isEmpty ? store.baseCurrency() : d.currency;
    final sym = symbolOf(cur);
    final recs =
        store.debtRepaymentRecords.where((r) => '${r['debtId']}' == d.id).toList();
    await showFinSheet<void>(context, title: '还款记录 · ${d.name}', builder: (ctx) {
      if (recs.isEmpty) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 22),
          child: emptyState(
              icon: Icons.receipt_long_outlined,
              title: '暂无还款记录',
              text: '点击卡片上的「登记还款」记录每一期还款',
              pad: 8),
        );
      }
      String money(dynamic cents) => store.state.hideAmounts
          ? '****'
          : '$sym${((cents is num ? cents.toDouble() : 0) / 100.0).toStringAsFixed(2)}';
      return Column(
        children: [
          for (final r in recs.take(60))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  SizedBox(
                    width: 88,
                    child: Text('${r['date'] ?? ''}',
                        style: TextStyle(fontSize: 12, color: pal.secondary)),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '本金 ${money(r['principalCents'])} + 利息 ${money(r['interestCents'])}',
                          style: TextStyle(fontSize: 12.5, color: pal.label),
                        ),
                        if ('${r['note'] ?? ''}'.isNotEmpty)
                          Text('${r['note']}',
                              style: TextStyle(fontSize: 11, color: pal.secondary)),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(money(r['amountCents']),
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: pal.label)),
                      if (r['recordId'] != null)
                        Text('已记账', style: TextStyle(fontSize: 10, color: pal.tint)),
                    ],
                  ),
                ],
              ),
            ),
        ],
      );
    });
  }

  // ---------------------------------------------------------------------------
  // 更多操作
  // ---------------------------------------------------------------------------
  Future<void> _more(BuildContext context, DebtView d) async {
    final store = widget.controller.store!;
    await showFinSheet<void>(context, title: d.name.isEmpty ? '债务操作' : d.name, builder: (ctx) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _actionRow(Icons.edit_outlined, '编辑债务信息', () {
            Navigator.pop(ctx);
            _editor(context, editing: d);
          }),
          _actionRow(Icons.event_note_outlined, '重新生成还款计划', () {
            DebtService.saveSchedule(store, d.id);
            widget.controller.commit();
            Navigator.pop(ctx);
            showAppToast(context, '计划已按最新剩余本金 / 期数重算');
          }),
          _actionRow(Icons.receipt_long_outlined, '还款记录', () {
            Navigator.pop(ctx);
            _repayRecords(context, d);
          }),
          if (!d.settled)
            _actionRow(Icons.trending_down, '提前还款模拟', () {
              Navigator.pop(ctx);
              _prepaySheet(context, d);
            }),
          if (!d.settled)
            _actionRow(Icons.done_all, '标记为已结清', () async {
              final ok = await appConfirm(context, '标记已结清',
                  '将「${d.name}」剩余本金置为 0 并标记为已结清。确定吗？');
              if (ok != true) return;
              store.updateDebtAccount(d.id, {'remainingCents': 0, 'status': 'settled'});
              widget.controller.commit();
              if (context.mounted) {
                Navigator.pop(ctx);
                showAppToast(context, '已结清');
              }
            }),
          _actionRow(Icons.delete_outline, '删除债务记录', () async {
            final ok = await appConfirm(context, '删除债务',
                '将删除「${d.name}」的登记、计划与还款记录；已生成的账本流水保留。确定删除吗？');
            if (ok != true) return;
            store.removeDebtAccount(d.id);
            widget.controller.commit();
            if (context.mounted) {
              Navigator.pop(ctx);
              showAppToast(context, '已删除');
            }
          }, danger: true),
        ],
      );
    });
  }

  Widget _actionRow(IconData icon, String label, VoidCallback onTap, {bool danger = false}) {
    final c = danger ? pal.red : pal.label;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 4),
        child: Row(
          children: [
            Icon(icon, size: 19, color: c),
            const SizedBox(width: 12),
            Expanded(child: Text(label, style: TextStyle(fontSize: 14, color: c))),
          ],
        ),
      ),
    );
  }
}