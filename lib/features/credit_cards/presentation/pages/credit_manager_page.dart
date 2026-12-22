import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/features/credit_cards/presentation/widgets/quick_repay.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 信用卡管家：把多张卡的额度、账单日 / 还款日和积分奖励汇总到一屏。
class CreditManagerPage extends StatefulWidget {
  final AppController controller;
  const CreditManagerPage({super.key, required this.controller});

  @override
  State<CreditManagerPage> createState() => _CreditManagerPageState();
}

class _CreditManagerPageState extends State<CreditManagerPage> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_refresh);
    // P2 D2：进入信用卡管家时补抓一次账单快照（历史账单逐期可查）
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final s = widget.controller.store;
      if (s == null) return;
      try {
        if (s.captureCreditBillSnapshots() > 0) widget.controller.commit();
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  /// 距离下一次还款日的天数；dueDay 无效时返回 null。
  /// 逻辑与 format.dart 的 creditDueHint 保持一致，只是额外需要天数值用于排序。
  int? _daysToDue(int dueDay) {
    if (dueDay <= 0 || dueDay > 31) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dimNow = DateTime(now.year, now.month + 1, 0).day;
    var target =
        DateTime(now.year, now.month, dueDay > dimNow ? dimNow : dueDay);
    if (target.isBefore(today)) {
      final next = DateTime(now.year, now.month + 1, 1);
      final dimNext = DateTime(next.year, next.month + 1, 0).day;
      target =
          DateTime(next.year, next.month, dueDay > dimNext ? dimNext : dueDay);
    }
    return target.difference(today).inDays;
  }

  CreditUsage? _usageOf(List<CreditUsage> usages, String id) {
    for (final u in usages) {
      if (u.account.id == id) return u;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) {
      return Scaffold(backgroundColor: pal.bg, body: const SizedBox.shrink());
    }
    final symbol = symbolOf(store.baseCurrency());
    final hide = store.state.hideAmounts;
    final usages = store.creditUtilizations();

    final totalLimit = usages.fold<double>(0, (s, u) => s + u.limit);
    final totalUsed = usages.fold<double>(0, (s, u) => s + u.used);
    final totalAvail = usages.fold<double>(0, (s, u) => s + u.available);
    final ratio =
        totalLimit > 0 ? (totalUsed / totalLimit).clamp(0.0, 1.0) : 0.0;

    // 按账户列出信用卡；共用额度的分组只展示主卡，避免同一份额度重复出现
    final cards = <Account>[];
    final seenGroups = <String>{};
    final groupMembers = <String, List<Account>>{};
    for (final a in store.state.accounts) {
      if (a.hidden || a.type != 'credit') continue;
      final g = a.limitGroup.trim();
      if (g.isEmpty) {
        cards.add(a);
        continue;
      }
      groupMembers.putIfAbsent(g, () => []).add(a);
      if (seenGroups.add(g)) cards.add(a);
    }

    // 最近还款日：在所有有效还款日中取倒计时最短的一张
    Account? nearestCard;
    int? nearestDays;
    for (final a in cards) {
      final d = _daysToDue(a.dueDay.toInt());
      if (d == null) continue;
      if (nearestDays == null || d < nearestDays) {
        nearestDays = d;
        nearestCard = a;
      }
    }

    final rcAccounts =
        store.state.accounts.where((a) => !a.hidden && a.type == 'rc').toList();
    final rcTotal =
        rcAccounts.fold<double>(0, (s, a) => s + a.balance.toDouble());

    return IcosPage(
      title: '信用卡管家',
      children: [
        if (cards.isEmpty)
          emptyState(
            icon: Icons.credit_card,
            title: '还没有信用卡',
            text: '在资产页添加信用卡后，这里会汇总额度使用率、账单日和还款日',
            pad: 60,
          )
        else ...[
          _overview(symbol, hide, cards.length, totalUsed, totalAvail,
              totalLimit, ratio),
          if (nearestCard != null && nearestDays != null)
            _dueBanner(nearestCard, nearestDays),
          for (final a in cards)
            _cardBlock(store, a, groupMembers[a.limitGroup.trim()] ?? [a],
                usages, symbol, hide),
          if (rcAccounts.isNotEmpty) _rcBlock(rcAccounts, rcTotal),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 14, 6, 0),
            child: Text(tr('额度使用率 ≥ 80% 会标红；账单日 / 还款日可在账户编辑里修改。'),
                style: TextStyle(
                    fontSize: 10.5, height: 1.6, color: pal.tertiary)),
          ),
        ],
      ],
    );
  }

  Widget _overview(String symbol, bool hide, int count, double used,
          double avail, double limit, double ratio) =>
      chartCard(
        title: '额度总览',
        right: '$count 张卡',
        children: [
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                  child: _stat('总欠款',
                      hide ? '****' : '$symbol${fmtMoney(used)}', pal.red)),
              Expanded(
                  child: _stat('可用额度',
                      hide ? '****' : '$symbol${fmtMoney(avail)}', pal.green)),
              Expanded(
                  child: _stat('总额度',
                      hide ? '****' : '$symbol${fmtMoney(limit)}', pal.label)),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 6,
              backgroundColor: pal.bg,
              valueColor: AlwaysStoppedAnimation<Color>(
                  ratio >= 0.8 ? pal.red : pal.posGreen),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(tr('整体使用率'),
                  style: TextStyle(fontSize: 10.5, color: pal.secondary)),
              const Spacer(),
              Text('${(ratio * 100).round()}%',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: ratio >= 0.8 ? pal.red : pal.label)),
            ],
          ),
        ],
      );

  Widget _dueBanner(Account card, int days) {
    final urgent = days <= 3;
    final color = urgent ? pal.red : pal.orange;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(urgent ? Icons.error_outline : Icons.schedule,
              size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              days == 0
                  ? '${card.name} 今天到期，记得还款'
                  : '${card.name} 还有 $days 天到还款日',
              style: TextStyle(
                  fontSize: 12.5, fontWeight: FontWeight.w600, color: color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cardBlock(Store store, Account a, List<Account> members,
      List<CreditUsage> usages, String symbol, bool hide) {
    final usage = _usageOf(usages, a.id);
    final used = usage?.used.toDouble() ?? -store.accTotalBase(a);
    final limit = usage?.limit.toDouble() ?? 0;
    final avail = usage?.available.toDouble() ?? 0;
    final ratio = limit > 0 ? (used / limit).clamp(0.0, 1.0) : 0.0;
    final dueDay = a.dueDay.toInt();
    final days = _daysToDue(dueDay);
    final dueHint = creditDueHint(dueDay);
    final st = store.creditStatement(a);
    final group = a.limitGroup.trim();
    final groupLabel = group.isNotEmpty
        ? '共用额度 · ${members.map((m) => m.name).join(' / ')}'
        : null;

    return chartCard(
      title: a.displayName,
      // used = -余额：欠款为正、溢缴款为负。溢缴款按正向资产展示为「溢缴 ¥X」，
      // 不再硬编码「-」前缀导致双负号 / 红字。
      right: hide
          ? '****'
          : (used < -0.005
              ? '溢缴 $symbol${fmtMoney(used.abs())}'
              : (st != null
                  ? '本期应还 ${symbolOf(st.currency)}${fmtMoney(st.amount)}'
                  : '-$symbol${fmtMoney(used)}')),
      children: [
        if (groupLabel != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(groupLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.5, color: pal.secondary)),
          ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 6,
            backgroundColor: pal.bg,
            valueColor: AlwaysStoppedAnimation<Color>(
                ratio >= 0.8 ? pal.red : pal.posGreen),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          limit > 0
              ? '已用 ${(ratio * 100).round()}% · 可用 ${hide ? '****' : '$symbol${fmtMoney(avail)}'}'
              : '未设置额度',
          style: TextStyle(fontSize: 11, color: pal.secondary),
        ),
        if (st != null && st.unbilled > 0)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              '未出账 ${symbolOf(st.currency)}${fmtMoney(st.unbilled)}（下一期）',
              style: TextStyle(fontSize: 11, color: pal.tertiary),
            ),
          ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _chip(Icons.event_outlined,
                a.billDay > 0 ? '账单日 ${a.billDay.toInt()} 日' : '未设账单日'),
            _chip(Icons.schedule, dueDay > 0 ? '还款日 $dueDay 日' : '未设还款日'),
            if (dueHint.isNotEmpty)
              _chip(Icons.alarm, dueHint,
                  color: days != null && days <= 3 ? pal.red : null),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () => showQuickRepay(context, widget.controller, a),
            icon: const Icon(Icons.payments_outlined, size: 17),
            label: Text(tr('快速还款')),
            style: OutlinedButton.styleFrom(
              foregroundColor: pal.tint,
              padding: const EdgeInsets.symmetric(vertical: 10),
              side: BorderSide(color: pal.tint.withValues(alpha: 0.5)),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11)),
            ),
          ),
        ),
        // P2 D1：还款记录入口 / D2：历史账单入口
        Row(
          children: [
            Expanded(
              child: TextButton.icon(
                onPressed: () => _showRepayments(a),
                icon: const Icon(Icons.history, size: 16),
                label: Text(tr('还款记录')),
              ),
            ),
            Expanded(
              child: TextButton.icon(
                onPressed: () => _showBillHistory(a),
                icon: const Icon(Icons.receipt_long_outlined, size: 16),
                label: Text(tr('历史账单')),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// P2 D1：展示该卡的历史还款记录（转账 + repayment 标记）。
  void _showRepayments(Account card) {
    final store = widget.controller.store;
    if (store == null) return;
    final list = store.creditRepayments(card.id);
    final symbol = symbolOf(store.baseCurrency());
    showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.72),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              pickerHeader(
                  title: '${card.name} · 还款记录', trailing: '${list.length} 笔'),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(tr('暂无还款记录'),
                      style: TextStyle(fontSize: 13, color: pal.secondary)),
                )
              else
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final r in list)
                        ListTile(
                          leading: Icon(Icons.payments_outlined,
                              size: 20, color: pal.tint),
                          title: Text(
                              r.date.length >= 10
                                  ? r.date.substring(0, 10)
                                  : r.date,
                              style: TextStyle(fontSize: 14, color: pal.label)),
                          subtitle: r.note.isNotEmpty
                              ? Text(r.note,
                                  style: TextStyle(
                                      fontSize: 11, color: pal.secondary))
                              : null,
                          trailing: Text(
                              '$symbol${fmtMoney(store.toBase(r.amount, r.currency))}',
                              style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: pal.label)),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _rcBlock(List<Account> accounts, double total) => chartCard(
        title: '积分奖励',
        right: '共 ${fmtMoney(total, decimals: 0)} 分',
        note: '消费入账后按卡规则自动累计，可在积分奖励页兑换。',
        noteIcon: Icons.info_outline,
        noteAtBottom: true,
        children: [
          const SizedBox(height: 12),
          for (var i = 0; i < accounts.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Container(height: 0.5, color: pal.separator),
              ),
            Row(
              children: [
                Icon(Icons.stars_outlined,
                    size: 18, color: const Color(0xFFAF52DE)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(accounts[i].name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: pal.label)),
                ),
                Text('${fmtMoney(accounts[i].balance, decimals: 0)} 分',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: pal.label)),
              ],
            ),
          ],
        ],
      );

  Widget _stat(String label, String value, Color color) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 10.5, color: pal.secondary)),
          const SizedBox(height: 3),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: color,
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      );

  Widget _chip(IconData icon, String text, {Color? color}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: (color ?? pal.secondary).withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: color ?? pal.secondary),
            const SizedBox(width: 4),
            Text(text,
                style: TextStyle(
                    fontSize: 10.5,
                    color: color ?? pal.secondary,
                    fontWeight: FontWeight.w500)),
          ],
        ),
      );

  /// P2 D2：历史账单逐期快照。可按期切换查看每期账单金额、已还 / 待还与
  /// 账期内流水；多币种卡可切换币种。
  void _showBillHistory(Account card) {
    final store = widget.controller.store;
    if (store == null) return;
    final codes = <String>[];
    for (final sub in store.accSubs(card)) {
      if (sub.code.isNotEmpty && !codes.contains(sub.code)) codes.add(sub.code);
    }
    if (codes.isEmpty) codes.add(store.accMain(card));
    var code = codes.first;
    var selected = 0;

    showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final list = store.creditBillHistory(card, currency: code, count: 12);
          if (selected >= list.length) selected = 0;
          final snap = list.isEmpty ? null : list[selected];
          final periodRecs = <Record>[];
          if (snap != null) {
            final from = '${snap.periodStart.year.toString().padLeft(4, '0')}-'
                '${snap.periodStart.month.toString().padLeft(2, '0')}-'
                '${snap.periodStart.day.toString().padLeft(2, '0')}';
            final to = '${snap.periodEnd.year.toString().padLeft(4, '0')}-'
                '${snap.periodEnd.month.toString().padLeft(2, '0')}-'
                '${snap.periodEnd.day.toString().padLeft(2, '0')}';
            for (final r in store.currentLedgerRecords()) {
              if (r.accountId != card.id && r.toAccountId != card.id) continue;
              if (r.date.length < 10) continue;
              final d = r.date.substring(0, 10);
              if (d.compareTo(from) < 0 || d.compareTo(to) > 0) continue;
              periodRecs.add(r);
            }
            periodRecs.sort((a, b) => b.date.compareTo(a.date));
          }
          final sym = symbolOf(code);
          String money(num v) => '$sym${fmtMoney(v)}';

          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.84),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  pickerHeader(
                      title: '${card.name} · 历史账单',
                      trailing: '${list.length} 期'),
                  if (codes.length > 1)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                      child: Wrap(
                        spacing: 8,
                        children: [
                          for (final c in codes)
                            ChoiceChip(
                              label: Text(c,
                                  style: const TextStyle(fontSize: 12)),
                              selected: c == code,
                              onSelected: (_) => setSheet(() {
                                code = c;
                                selected = 0;
                              }),
                            ),
                        ],
                      ),
                    ),
                  if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(tr('设置账单日后可查看历史各期账单'),
                          style: TextStyle(fontSize: 13, color: pal.secondary)),
                    )
                  else ...[
                    SizedBox(
                      height: 40,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: list.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, i) {
                          final s = list[i];
                          final label =
                              '${s.statementDate.year}-${s.statementDate.month.toString().padLeft(2, '0')}';
                          return ChoiceChip(
                            key: Key('bill-period-$label'),
                            label: Text(
                                '$label${s.settled ? ' 已结清' : ''}',
                                style: const TextStyle(fontSize: 12)),
                            selected: i == selected,
                            onSelected: (_) => setSheet(() => selected = i),
                          );
                        },
                      ),
                    ),
                    if (snap != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: pal.surface,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  '账单日 ${_dayText(snap.statementDate)}'
                                  '${snap.dueDate == null ? '' : ' · 还款日 ${_dayText(snap.dueDate!)}'}',
                                  style: TextStyle(
                                      fontSize: 11.5, color: pal.secondary)),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: _billStat('账单金额',
                                        money(snap.statementAmount), pal.label),
                                  ),
                                  Expanded(
                                    child: _billStat('已还',
                                        money(snap.paidAmount), pal.green),
                                  ),
                                  Expanded(
                                    child: _billStat(
                                        '待还',
                                        money(snap.remaining),
                                        snap.settled
                                            ? pal.posGreen
                                            : pal.red),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (snap != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
                        child: Text(
                            '账期流水 ${periodRecs.length} 笔（${_dayText(snap.periodStart)} ~ ${_dayText(snap.periodEnd)}）',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: pal.secondary)),
                      ),
                    Flexible(
                      child: periodRecs.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(20),
                              child: Text(tr('该账期暂无流水'),
                                  style: TextStyle(
                                      fontSize: 12, color: pal.tertiary)),
                            )
                          : ListView(
                              shrinkWrap: true,
                              padding: const EdgeInsets.only(bottom: 12),
                              children: [
                                for (final r in periodRecs)
                                  ListTile(
                                    dense: true,
                                    title: Text(
                                        r.note.isEmpty
                                            ? (r.type == 'expense'
                                                ? '支出'
                                                : (r.type == 'income'
                                                    ? '收入'
                                                    : '转账'))
                                            : r.note,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 13, color: pal.label)),
                                    subtitle: Text(
                                        '${r.date.length >= 10 ? r.date.substring(0, 10) : r.date} · ${r.type == 'expense' ? '支出' : r.type == 'income' ? '收入' : '转账'}',
                                        style: TextStyle(
                                            fontSize: 10.5,
                                            color: pal.tertiary)),
                                    trailing: Text(
                                        '${r.type == 'expense' ? '-' : r.type == 'income' ? '+' : ''}${symbolOf(r.currency)}${fmtMoney(r.amount)}',
                                        style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: r.type == 'income'
                                                ? pal.posGreen
                                                : pal.label)),
                                  ),
                              ],
                            ),
                    ),
                  ],
                  const SizedBox(height: 6),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String _dayText(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Widget _billStat(String label, String value, Color color) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 10.5, color: pal.secondary)),
          const SizedBox(height: 3),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w700, color: color)),
        ],
      );
}
