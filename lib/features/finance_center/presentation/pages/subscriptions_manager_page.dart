import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/domain/subscription_service.dart';
import 'package:youshu_app/features/finance_center/presentation/widgets/fin_common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';

/// 订阅管理：记录周期性订阅（视频会员 / 云服务 / 软件等），
/// 折算月均与年度成本、续费倒计时提醒、手动立即扣款（生成真实支出流水）、
/// 可选「到期自动记账」与暂停 / 恢复 / 取消 / 删除。
class SubscriptionsManagerPage extends StatefulWidget {
  final AppController controller;
  const SubscriptionsManagerPage({super.key, required this.controller});

  @override
  State<SubscriptionsManagerPage> createState() => _SubscriptionsManagerPageState();
}

class _SubscriptionsManagerPageState extends State<SubscriptionsManagerPage> {
  String _filter = 'active';

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const SizedBox.shrink();
    final all = SubscriptionService.list(store);
    final sum = SubscriptionService.summary(all);
    final upcoming = SubscriptionService.upcoming(store, days: 7);
    final shown = all.where((s) {
      switch (_filter) {
        case 'active':
          return s.active;
        case 'paused':
          return s.paused;
        case 'cancelled':
          return s.cancelled;
        default:
          return true;
      }
    }).toList()
      ..sort((a, b) {
        final da = a.daysUntil() ?? 99999;
        final db = b.daysUntil() ?? 99999;
        return da.compareTo(db);
      });

    return IcosPage(
      title: '订阅管理',
      actions: [
        tabAction(Icons.add, () => _editor(context)),
      ],
      children: [
        const SizedBox(height: 2),
        finCard(
          title: '订阅总览',
          trailing: Text('${sum.activeCount} 个生效中',
              style: TextStyle(fontSize: 11, color: pal.secondary)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              finMetrics([
                ('月均支出', finAmt(store, sum.monthlyCents / 100.0), pal.red),
                ('年度预计', finAmt(store, sum.yearlyCents / 100.0), pal.red),
                ('生效中', '${sum.activeCount} 个', null),
              ]),
              if (upcoming.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(height: 0.5, color: pal.separator),
                const SizedBox(height: 8),
                for (final s in upcoming.take(4))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(Icons.notifications_active_outlined,
                            size: 15, color: pal.orange),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${s.name} · ${SubscriptionService.dueText(s)}',
                            style: TextStyle(
                                fontSize: 12,
                                color: s.overdue() ? pal.red : pal.orange),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          finAmt(store, s.amountCents / 100.0),
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: pal.label),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: icosSegmented(
            const [
              ('active', '生效中'),
              ('paused', '已暂停'),
              ('cancelled', '已取消'),
              ('all', '全部'),
            ],
            _filter,
            (v) => setState(() => _filter = v),
          ),
        ),
        if (shown.isEmpty)
          emptyState(
            icon: Icons.subscriptions_outlined,
            title: all.isEmpty ? '还没有订阅' : '该分组暂无订阅',
            text: all.isEmpty
                ? '点击右上角 + 添加视频会员、云服务等周期性扣费，自动折算月均成本并提醒续费'
                : '切换上方筛选查看其他订阅',
            pad: 28,
          )
        else
          for (final s in shown) _subCard(context, store, s),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 30),
          child: Text(
            tr('「立即扣款」会按当前周期记一笔真实支出流水，并把续费日推进到下一期（同一期不会重复扣款）。'
                '开启「到期自动记账」后，App 启动 / 回到前台时会自动补扣到期订阅。'),
            style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6),
          ),
        ),
      ],
    );
  }

  Widget _subCard(BuildContext context, Store store, SubscriptionView s) {
    final overdue = s.overdue();
    final soon = s.dueSoon();
    final acc = s.accountId.isEmpty ? null : store.account(s.accountId);
    final cycleColor = s.active
        ? (overdue ? pal.red : (soon ? pal.orange : pal.tint))
        : pal.tertiary;
    final cur = s.currency.isEmpty ? store.baseCurrency() : s.currency;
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
                  color: cycleColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(Icons.autorenew, size: 19, color: cycleColor),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.name.isEmpty ? '未命名订阅' : s.name,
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
                        finBadge(s.statusLabel, color: cycleColor),
                        finBadge(s.cycleLabel, color: pal.secondary),
                        if (s.autoPost) finBadge('到期自动记账', color: pal.green),
                        if (acc != null) finBadge(acc.displayName, color: pal.secondary),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${symbolOf(cur)}${(s.amountCents / 100.0).toStringAsFixed(2)}',
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: pal.label),
                  ),
                  const SizedBox(height: 2),
                  Text('月均约 ${finAmt(store, s.monthlyAverageCents / 100.0)}',
                      style: TextStyle(fontSize: 10.5, color: pal.secondary)),
                ],
              ),
            ],
          ),
          if (s.note.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(s.note, style: TextStyle(fontSize: 11.5, color: pal.secondary)),
          ],
          if (s.active) ...[
            const SizedBox(height: 6),
            Text(
              SubscriptionService.dueText(s),
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: (overdue || soon) ? FontWeight.w600 : null,
                  color: overdue ? pal.red : (soon ? pal.orange : pal.secondary)),
            ),
          ],
          if (s.active) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Pressable(
                    onTap: () => _charge(context, s),
                    child: Container(
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: pal.tint.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text('立即扣款并记账',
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
                    onTap: () => _more(context, s),
                    child: Container(
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: pal.surfaceAlt,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text('更多操作',
                          style: TextStyle(
                              fontSize: 13, color: pal.secondary)),
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Pressable(
                    onTap: () => _more(context, s),
                    child: Container(
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: pal.surfaceAlt,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(s.paused ? '恢复 / 管理' : '查看 / 删除',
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
  // 扣款
  // ---------------------------------------------------------------------------
  Future<void> _charge(BuildContext context, SubscriptionView s) async {
    final store = widget.controller.store!;
    final ok = await appConfirm(
        context,
        '立即扣款',
        '将按当前周期记一笔支出：${s.name} ${symbolOf(s.currency.isEmpty ? store.baseCurrency() : s.currency)}'
            '${(s.amountCents / 100.0).toStringAsFixed(2)}，并把下次续费日推进到下一期。');
    if (ok != true) return;
    final rec = store.chargeSubscription(s.id, manual: true);
    if (rec == null) {
      if (context.mounted) {
        showAppToast(context, '扣款失败：订阅未生效、金额为 0 或本期已扣过');
      }
      return;
    }
    widget.controller.commit();
    if (context.mounted) showAppToast(context, '已记账并推进到下一期');
  }

  // ---------------------------------------------------------------------------
  // 更多操作
  // ---------------------------------------------------------------------------
  Future<void> _more(BuildContext context, SubscriptionView s) async {
    final store = widget.controller.store!;
    await showFinSheet<void>(context, title: s.name.isEmpty ? '订阅操作' : s.name, builder: (ctx) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _actionRow(Icons.edit_outlined, '编辑订阅', () {
            Navigator.pop(ctx);
            _editor(context, editing: s);
          }),
          if (s.active)
            _actionRow(Icons.pause_circle_outline, '暂停订阅（暂停期间不提醒不扣款）', () {
              store.updateSubscription(s.id, {'status': 'paused'});
              widget.controller.commit();
              Navigator.pop(ctx);
              showAppToast(context, '已暂停');
            })
          else if (s.paused)
            _actionRow(Icons.play_circle_outline, '恢复订阅', () {
              store.updateSubscription(s.id, {'status': 'active'});
              widget.controller.commit();
              Navigator.pop(ctx);
              showAppToast(context, '已恢复');
            }),
          if (s.active)
            _actionRow(Icons.cancel_outlined, '取消订阅（保留历史记录）', () async {
              final ok = await appConfirm(context, '取消订阅',
                  '取消后「${s.name}」不再提醒与扣款，历史扣款流水保留。确定取消吗？');
              if (ok != true) return;
              store.updateSubscription(s.id, {'status': 'cancelled'});
              widget.controller.commit();
              if (context.mounted) {
                Navigator.pop(ctx);
                showAppToast(context, '已取消订阅');
              }
            }),
          _actionRow(Icons.receipt_long_outlined, '扣款记录', () {
            Navigator.pop(ctx);
            _records(context, s);
          }),
          _actionRow(Icons.delete_outline, '删除订阅（账本流水保留）', () async {
            final ok = await appConfirm(context, '删除订阅',
                '删除「${s.name}」的定义与扣款记录；已生成的真实支出流水会保留。确定删除吗？');
            if (ok != true) return;
            store.removeSubscription(s.id);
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

  Future<void> _records(BuildContext context, SubscriptionView s) async {
    final store = widget.controller.store!;
    final recs = store.subscriptionRecords
        .where((r) => '${r['subscriptionId']}' == s.id)
        .toList();
    await showFinSheet<void>(context, title: '扣款记录 · ${s.name}', builder: (ctx) {
      if (recs.isEmpty) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 22),
          child: emptyState(
              icon: Icons.receipt_long_outlined,
              title: '暂无扣款记录',
              text: '点击「立即扣款并记账」或开启到期自动记账后生成',
              pad: 8),
        );
      }
      return Column(
        children: [
          for (final r in recs.take(40))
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
                    child: Text(
                      r['manual'] == true ? '手动扣款' : '到期自动扣款',
                      style: TextStyle(fontSize: 12.5, color: pal.label),
                    ),
                  ),
                  Text(
                    finAmt(store,
                        (r['amountCents'] is num) ? (r['amountCents'] as num).toDouble() / 100.0 : 0),
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: pal.red),
                  ),
                ],
              ),
            ),
        ],
      );
    });
  }

  // ---------------------------------------------------------------------------
  // 新建 / 编辑订阅
  // ---------------------------------------------------------------------------
  Future<void> _editor(BuildContext context, {SubscriptionView? editing}) async {
    final store = widget.controller.store!;
    final base = store.baseCurrency();
    final nameCtl = TextEditingController(text: editing?.name ?? '');
    final amtCtl = TextEditingController(
        text: editing == null ? '' : (editing.amountCents / 100.0).toStringAsFixed(2));
    final intervalCtl =
        TextEditingController(text: editing == null ? '1' : '${editing.interval}');
    final daysCtl = TextEditingController(
        text: editing == null || editing.cycleDays <= 0 ? '30' : '${editing.cycleDays}');
    final noteCtl = TextEditingController(text: editing?.note ?? '');
    String cycle = editing?.cycle ?? 'month';
    String? accountId = editing == null
        ? store.state.accounts.isEmpty
            ? null
            : store.state.accounts.map((a) => a.id).first
        : (editing.accountId.isEmpty ? null : editing.accountId);
    DateTime nextDate = editing?.nextDate ?? DateTime.now();
    bool autoPost = editing?.autoPost ?? false;

    await showFinSheet<void>(context,
        title: editing == null ? '新增订阅' : '编辑订阅', builder: (ctx) {
      return StatefulBuilder(builder: (ctx, setSheet) {
        final accounts = store.state.accounts;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            finFormLabel('订阅名称'),
            finTextField(nameCtl, hint: '例如：视频会员 / iCloud'),
            finFormLabel('每个周期扣款金额（${symbolOf(editing?.currency ?? base)}）'),
            finTextField(amtCtl,
                hint: '0.00', keyboardType: const TextInputType.numberWithOptions(decimal: true)),
            finFormLabel('扣款周期'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in const [
                  ('month', '每月'),
                  ('year', '每年'),
                  ('week', '每周'),
                  ('custom', '自定义天数'),
                ])
                  pillChip(
                    label: c.$2,
                    selected: cycle == c.$1,
                    onTap: () => setSheet(() => cycle = c.$1),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      finFormLabel(cycle == 'week' ? '每几个周期（如 2 = 每两周）' : '每几个周期（如 3 = 每 3 个月）'),
                      finTextField(intervalCtl, hint: '1', keyboardType: TextInputType.number),
                    ],
                  ),
                ),
                if (cycle == 'custom') ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        finFormLabel('周期天数'),
                        finTextField(daysCtl, hint: '30', keyboardType: TextInputType.number),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            finFormLabel('下次续费日'),
            Pressable(
              onTap: () async {
                final now = DateTime.now();
                final picked = await showAppDatePicker(
                  context: ctx,
                  initialDate: nextDate,
                  firstDate: DateTime(now.year - 2),
                  lastDate: DateTime(now.year + 10),
                );
                if (picked != null) {
                  setSheet(() =>
                      nextDate = DateTime(picked.year, picked.month, picked.day));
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
                      child: Text(dateKey(nextDate),
                          style: TextStyle(fontSize: 14, color: pal.label)),
                    ),
                    Icon(Icons.calendar_today_outlined, size: 15, color: pal.tertiary),
                  ],
                ),
              ),
            ),
            finFormLabel('扣款账户（可选）'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                pillChip(
                  label: '不指定',
                  selected: accountId == null,
                  onTap: () => setSheet(() => accountId = null),
                ),
                for (final a in accounts)
                  pillChip(
                    label: a.displayName,
                    selected: accountId == a.id,
                    onTap: () => setSheet(() => accountId = a.id),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text('到期自动记账（启动 / 回前台时补扣）',
                      style: TextStyle(fontSize: 13, color: pal.label)),
                ),
                icosSwitch(autoPost, (v) => setSheet(() => autoPost = v)),
              ],
            ),
            finFormLabel('备注（可选）'),
            finTextField(noteCtl, hint: '套餐说明等'),
            finSheetActions(ctx, okText: editing == null ? '添加订阅' : '保存', onOk: () {
              final name = nameCtl.text.trim();
              final yuan = inputDouble(amtCtl.text.trim());
              if (name.isEmpty) {
                showAppToast(context, '请输入订阅名称');
                return;
              }
              if (yuan <= 0) {
                showAppToast(context, '金额需大于 0');
                return;
              }
              final interval = int.tryParse(intervalCtl.text.trim()) ?? 1;
              final cycleDays = int.tryParse(daysCtl.text.trim()) ?? 30;
              final cents = (yuan * 100).round();
              if (editing == null) {
                store.addSubscription({
                  'name': name,
                  'amountCents': cents,
                  'currency': base,
                  'cycle': cycle,
                  'interval': interval,
                  'cycleDays': cycleDays,
                  'accountId': accountId ?? '',
                  'nextDate': dateKey(nextDate),
                  'autoPost': autoPost,
                  'note': noteCtl.text.trim(),
                });
                showAppToast(context, '已添加订阅');
              } else {
                store.updateSubscription(editing.id, {
                  'name': name,
                  'amountCents': cents,
                  'cycle': cycle,
                  'interval': interval,
                  'cycleDays': cycleDays,
                  'accountId': accountId ?? '',
                  'nextDate': dateKey(nextDate),
                  'autoPost': autoPost,
                  'note': noteCtl.text.trim(),
                });
                showAppToast(context, '已保存');
              }
              widget.controller.commit();
              Navigator.pop(ctx);
            }),
          ],
        );
      });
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