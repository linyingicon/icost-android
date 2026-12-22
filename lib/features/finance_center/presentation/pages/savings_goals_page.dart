import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/domain/savings_goal_service.dart';
import 'package:youshu_app/features/finance_center/presentation/widgets/fin_common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';

/// 储蓄目标管理：新建 / 编辑目标、进度与到期倒计时、建议月存金额、
/// 存入（真实转账到存钱账户，或仅登记进度）、暂停 / 恢复 / 完成 / 删除。
///
/// 数据复用既有 `savingPlans`，仅扩展 deadline / status / goal / records 字段，
/// 旧版「存钱计划」页面仍可正常使用同一批数据。
class SavingsGoalsPage extends StatefulWidget {
  final AppController controller;
  const SavingsGoalsPage({super.key, required this.controller});

  @override
  State<SavingsGoalsPage> createState() => _SavingsGoalsPageState();
}

class _SavingsGoalsPageState extends State<SavingsGoalsPage> {
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const SizedBox.shrink();
    final all = SavingsGoalService.list(store)
      ..sort((a, b) {
        int rank(SavingsGoalView g) => g.active ? 0 : (g.paused ? 1 : 2);
        final r = rank(a).compareTo(rank(b));
        if (r != 0) return r;
        final da = a.deadline;
        final db = b.deadline;
        if (da == null && db == null) return 0;
        if (da == null) return 1;
        if (db == null) return -1;
        return da.compareTo(db);
      });
    final goals = all.where((g) {
      if (_filter == 'active') return g.active || g.paused;
      if (_filter == 'completed') return g.completed;
      return true;
    }).toList();
    final ov = SavingsGoalService.overall(all);

    return IcosPage(
      title: '储蓄目标',
      actions: [
        tabAction(Icons.add, () => _openEditor(context)),
      ],
      children: [
        const SizedBox(height: 2),
        _hero(store, all, ov),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: icosSegmented(
            const [('all', '全部'), ('active', '进行中'), ('completed', '已完成')],
            _filter,
            (v) => setState(() => _filter = v),
          ),
        ),
        if (goals.isEmpty)
          emptyState(
            icon: Icons.flag_outlined,
            title: all.isEmpty ? '还没有储蓄目标' : '该分组暂无目标',
            text: all.isEmpty
                ? '例如「旅行基金 ¥8000」「应急金 6 个月生活费」，设定目标日期后会给出每月建议存款额'
                : '切换上方筛选查看其他目标',
            pad: 28,
          )
        else
          for (final g in goals) _goalCard(context, store, g),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 30),
          child: Text(
            tr('存入时可选择从哪个账户转账（会在存钱账户生成一笔真实转账流水）；'
                '也可以选择「仅登记进度」只更新目标金额、不动任何账户。'),
            style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6),
          ),
        ),
      ],
    );
  }

  Widget _hero(Store store, List<SavingsGoalView> all, ({int savedCents, int targetCents}) ov) {
    final active = all.where((g) => g.active || g.paused).length;
    final done = all.where((g) => g.completed).length;
    final pct = ov.targetCents <= 0 ? 0.0 : ov.savedCents / ov.targetCents;
    final remainingYuan = (ov.targetCents - ov.savedCents) / 100.0;
    return finCard(
      title: '目标总览',
      trailing: Text('$active 个进行中 · $done 个已完成',
          style: TextStyle(fontSize: 11, color: pal.secondary)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: finMetrics([
                  ('目标总额', finAmt(store, ov.targetCents / 100.0), null),
                  ('已存金额', finAmt(store, ov.savedCents / 100.0), pal.green),
                  (
                    '还差',
                    finAmt(store, remainingYuan < 0 ? 0 : remainingYuan),
                    pal.orange
                  ),
                ]),
              ),
            ],
          ),
          const SizedBox(height: 12),
          finBar(pct, color: pal.tint, height: 8),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('总进度 ${(pct * 100).clamp(0, 999).toStringAsFixed(1)}%',
                  style: TextStyle(fontSize: 11.5, color: pal.secondary)),
              Text('不含已完成目标',
                  style: TextStyle(fontSize: 11, color: pal.tertiary)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _goalCard(BuildContext context, Store store, SavingsGoalView g) {
    final days = g.daysLeft();
    final overdue = g.active && days != null && days < 0;
    final statusColor = g.completed
        ? pal.green
        : (g.paused ? pal.orange : (overdue ? pal.red : pal.tint));
    final suggested = SavingsGoalService.suggestedMonthlyCents(g);
    return finCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: icoGlyph(g.icon, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(g.name.isEmpty ? '未命名目标' : g.name,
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
                        finBadge(g.statusLabel, color: statusColor),
                        if (overdue) finBadge('已超期', color: pal.red),
                        if (g.deadline != null)
                          finBadge(
                              '截止 ${SavingsGoalService.dateText(g.deadline!)}',
                              color: pal.secondary),
                      ],
                    ),
                  ],
                ),
              ),
              navArrow(Icons.more_horiz, () => _moreSheet(context, g)),
            ],
          ),
          const SizedBox(height: 10),
          finBar(g.progress, color: g.completed ? pal.green : pal.tint, height: 7),
          const SizedBox(height: 6),
          Row(
            children: [
              Text('${finAmt(store, g.saved)} / ${finAmt(store, g.target)}',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: pal.label)),
              const Spacer(),
              Text('${(g.progress * 100).toStringAsFixed(0)}%',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: g.completed ? pal.green : pal.tint)),
            ],
          ),
          if (g.note.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(g.note,
                style: TextStyle(fontSize: 11.5, color: pal.secondary)),
          ],
          if (!g.completed) ...[
            const SizedBox(height: 6),
            Text(
              '还差 ${finAmt(store, g.remaining)}'
              '${g.active ? ' · ${SavingsGoalService.remainingText(g)}' : ''}'
              '${g.active && suggested > 0 ? ' · 建议每月存 ¥${finCentsText(suggested)}' : ''}',
              style: TextStyle(
                  fontSize: 11.5,
                  color: overdue ? pal.red : pal.secondary),
            ),
          ],
          if (!g.completed) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Pressable(
                    onTap: g.paused ? null : () => _depositSheet(context, g),
                    child: Container(
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: g.paused
                            ? pal.surfaceAlt
                            : pal.tint.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(g.paused ? '已暂停' : '存入一笔',
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: g.paused ? pal.tertiary : pal.tint)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Pressable(
                    onTap: () => _recordsSheet(context, g),
                    child: Container(
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: pal.surfaceAlt,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text('存入记录（${g.records.length}）',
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
  Future<void> _openEditor(BuildContext context, {SavingsGoalView? editing}) async {
    final store = widget.controller.store!;
    final nameCtl = TextEditingController(text: editing?.name ?? '');
    final targetCtl =
        TextEditingController(text: editing == null ? '' : '${editing.target}');
    final noteCtl = TextEditingController(text: editing?.note ?? '');
    DateTime? deadline = editing?.deadline;

    await showFinSheet<void>(context, title: editing == null ? '新建储蓄目标' : '编辑目标', builder: (ctx) {
      return StatefulBuilder(builder: (ctx, setSheet) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            finFormLabel('目标名称'),
            finTextField(nameCtl, hint: '例如：旅行基金 / 应急金'),
            finFormLabel('目标金额（${symbolOf(store.baseCurrency())}）'),
            appNumberField(ctx, label: '目标金额', ctl: targetCtl, decimals: 0),
            finFormLabel('目标日期（可选）'),
            Pressable(
              onTap: () async {
                final now = DateTime.now();
                final picked = await showAppDatePicker(
                  context: ctx,
                  initialDate: deadline ?? now.add(const Duration(days: 180)),
                  firstDate: DateTime(now.year - 1),
                  lastDate: DateTime(now.year + 20),
                );
                if (picked != null) {
                  setSheet(() => deadline = DateTime(picked.year, picked.month, picked.day));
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
                      child: Text(
                        deadline == null ? '不设截止日期' : dateKey(deadline!),
                        style: TextStyle(
                            fontSize: 14,
                            color: deadline == null ? pal.tertiary : pal.label),
                      ),
                    ),
                    if (deadline != null)
                      navArrow(Icons.close, () => setSheet(() => deadline = null), size: 16)
                    else
                      Icon(Icons.calendar_today_outlined, size: 15, color: pal.tertiary),
                  ],
                ),
              ),
            ),
            finFormLabel('备注（可选）'),
            finTextField(noteCtl, hint: '为什么存这笔钱'),
            finSheetActions(ctx, okText: editing == null ? '创建目标' : '保存', onOk: () {
              final name = nameCtl.text.trim();
              final target = inputDouble(targetCtl.text.trim());
              if (name.isEmpty) {
                showAppToast(context, '请输入目标名称');
                return;
              }
              if (target <= 0) {
                showAppToast(context, '目标金额需大于 0');
                return;
              }
              if (editing == null) {
                store.addSavingsGoal({
                  'name': name,
                  'target': target,
                  'deadline': deadline == null ? '' : dateKey(deadline!),
                  'note': noteCtl.text.trim(),
                });
                showAppToast(context, '已创建储蓄目标');
              } else {
                store.updateSavingsGoal(editing.id, {
                  'name': name,
                  'target': target,
                  'deadline': deadline == null ? '' : dateKey(deadline!),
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

  // ---------------------------------------------------------------------------
  // 存入
  // ---------------------------------------------------------------------------
  Future<void> _depositSheet(BuildContext context, SavingsGoalView g) async {
    final store = widget.controller.store!;
    final amtCtl = TextEditingController();
    final noteCtl = TextEditingController();
    String? accountId;
    // 默认选中第一个可用账户（非 saving）
    for (final a in store.state.accounts) {
      if (a.id != 'saving') {
        accountId = a.id;
        break;
      }
    }
    final accounts = store.state.accounts.where((a) => a.id != 'saving').toList();
    final symbol = symbolOf(store.baseCurrency());

    await showFinSheet<void>(context, title: '存入 · ${g.name}', builder: (ctx) {
      return StatefulBuilder(builder: (ctx, setSheet) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            finNote('还差 ${finAmt(store, g.remaining)}。选择账户会从该账户转账到「存钱账户」并生成流水；'
                '选择「仅登记进度」只更新目标已存金额，不动任何账户。'),
            finFormLabel('存入金额（$symbol）'),
            appNumberField(ctx, label: '存入金额', ctl: amtCtl, decimals: 2),
            finFormLabel('资金来源'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                pillChip(
                  label: '仅登记进度',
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
            if (accounts.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('暂无可用账户，将仅登记进度',
                    style: TextStyle(fontSize: 11.5, color: pal.secondary)),
              ),
            finFormLabel('备注（可选）'),
            finTextField(noteCtl, hint: '例如：本月工资结余'),
            finSheetActions(ctx, okText: '确认存入', onOk: () {
              final yuan = inputDouble(amtCtl.text.trim());
              final cents = (yuan * 100).round();
              if (cents <= 0) {
                showAppToast(context, '请输入大于 0 的金额');
                return;
              }
              final entry = store.addSavingsGoalRecord(
                g.id,
                amountCents: cents,
                note: noteCtl.text.trim(),
                accountId: accountId,
              );
              if (entry == null) {
                showAppToast(context, '存入失败：账户不存在或金额无效');
                return;
              }
              // 若已存满，自动标记完成
              if (g.remaining <= 0.004 && g.active) {
                store.setSavingsGoalStatus(g.id, 'completed');
              }
              widget.controller.commit();
              showAppToast(context, '已存入 ${finAmt(store, yuan)}');
              Navigator.pop(ctx);
            }),
          ],
        );
      });
    });
  }

  // ---------------------------------------------------------------------------
  // 存入记录
  // ---------------------------------------------------------------------------
  Future<void> _recordsSheet(BuildContext context, SavingsGoalView g) async {
    final store = widget.controller.store!;
    final recs = g.records;
    await showFinSheet<void>(context, title: '存入记录 · ${g.name}', builder: (ctx) {
      if (recs.isEmpty) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: emptyState(
              icon: Icons.receipt_long_outlined,
              title: '暂无存入记录',
              text: '点击「存入一笔」开始为目标存钱',
              pad: 10),
        );
      }
      return Column(
        children: [
          for (final r in recs.take(50))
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
                          finAmt(store, (r['amountCents'] is num)
                              ? (r['amountCents'] as num).toDouble() / 100.0
                              : 0),
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: pal.green),
                        ),
                        if ('${r['note'] ?? ''}'.isNotEmpty)
                          Text('${r['note']}',
                              style: TextStyle(
                                  fontSize: 11.5, color: pal.secondary)),
                      ],
                    ),
                  ),
                  if (r['recordId'] != null)
                    finBadge('已关联流水', color: pal.tint)
                  else
                    finBadge('仅登记', color: pal.secondary),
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
  Future<void> _moreSheet(BuildContext context, SavingsGoalView g) async {
    final store = widget.controller.store!;
    await showFinSheet<void>(context, title: g.name.isEmpty ? '目标操作' : g.name, builder: (ctx) {
      final rows = <Widget>[
        _actionRow(Icons.edit_outlined, '编辑名称 / 金额 / 日期', () {
          Navigator.pop(ctx);
          _openEditor(context, editing: g);
        }),
        if (!g.completed)
          if (g.active)
            _actionRow(Icons.pause_circle_outline, '暂停目标', () {
              store.setSavingsGoalStatus(g.id, 'paused');
              widget.controller.commit();
              Navigator.pop(ctx);
              showAppToast(context, '已暂停');
            })
          else
            _actionRow(Icons.play_circle_outline, '恢复目标', () {
              store.setSavingsGoalStatus(g.id, 'active');
              widget.controller.commit();
              Navigator.pop(ctx);
              showAppToast(context, '已恢复');
            }),
        if (!g.completed)
          _actionRow(Icons.check_circle_outline, '标记为已完成', () {
            store.setSavingsGoalStatus(g.id, 'completed');
            widget.controller.commit();
            Navigator.pop(ctx);
            showAppToast(context, '已标记完成');
          })
        else
          _actionRow(Icons.replay, '重新设为进行中', () {
            store.setSavingsGoalStatus(g.id, 'active');
            widget.controller.commit();
            Navigator.pop(ctx);
            showAppToast(context, '已恢复为进行中');
          }),
        _actionRow(Icons.delete_outline, '删除目标（流水保留）', () async {
          final ok = await appConfirm(context, '删除目标',
              '将删除「${g.name}」及其存入记录，已生成的转账流水会保留。确定删除吗？');
          if (ok != true) return;
          store.deleteSavingsGoal(g.id);
          widget.controller.commit();
          if (context.mounted) {
            Navigator.pop(ctx);
            showAppToast(context, '已删除');
          }
        }, danger: true),
      ];
      return Column(mainAxisSize: MainAxisSize.min, children: rows);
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
            Expanded(
                child: Text(label,
                    style: TextStyle(fontSize: 14, color: c))),
          ],
        ),
      ),
    );
  }
}