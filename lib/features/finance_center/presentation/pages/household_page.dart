import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/domain/household_service.dart';
import 'package:youshu_app/features/finance_center/presentation/widgets/fin_common.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';

/// 家庭共享账本：成员与角色权限（所有者 / 管理员 / 成员 / 只读）、
/// 当前身份切换、账本与账户的共享 / 私人归属、家庭收支统计与成员消费分析、
/// 多人同时编辑冲突裁决。未授权成员看不到他人的私人账本与私有账户。
class HouseholdPage extends StatefulWidget {
  final AppController controller;
  const HouseholdPage({super.key, required this.controller});

  @override
  State<HouseholdPage> createState() => _HouseholdPageState();
}

class _HouseholdPageState extends State<HouseholdPage> {
  late String _ym;

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    _ym = '${n.year}-${n.month.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const SizedBox.shrink();
    if (!store.householdEnabled) return _onboarding(store);

    final members = store.householdMembers;
    final activeId = store.activeMemberId;
    final active = store.householdMemberById(activeId);
    final canManage = HouseholdService.canManageMembers(store);
    final canShare = HouseholdService.canChangeSharing(store);
    final stats = HouseholdService.stats(store, _ym);
    final conflicts =
        store.householdConflicts.where((c) => c['resolved'] != true).toList();
    final ledgers = store.state.ledgers;
    final accounts = store.state.accounts;

    return IcosPage(
      title: '家庭共享账本',
      actions: [
        if (canManage)
          tabAction(Icons.person_add_alt, () => _addMemberSheet(store)),
      ],
      children: [
        // 当前身份
        finCard(
          title: '当前身份',
          subtitle: '切换身份用于查看不同成员可见的账本与统计数据（数据仍保存在本机同一账本中）',
          trailing: canManage
              ? TextButton(
                  onPressed: () => _addMemberSheet(store),
                  child: Text(tr('添加成员'), style: const TextStyle(fontSize: 12)),
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _avatar('${active?['name'] ?? '我'}', 42),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${active?['name'] ?? '未选择'}',
                            style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: pal.label)),
                        const SizedBox(height: 2),
                        Text(
                          '${HouseholdService.roleLabel('${active?['role'] ?? 'owner'}')} · '
                          '${HouseholdService.roleHint('${active?['role'] ?? 'owner'}')}',
                          style: TextStyle(fontSize: 11.5, color: pal.secondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (!HouseholdService.canWrite(store)) ...[
                const SizedBox(height: 8),
                finNote('当前身份为只读成员：可以查看共享账本与统计，但不能新增或修改账单。需要记账请切换到其他成员身份。',
                    color: pal.orange, icon: Icons.lock_outline),
              ],
            ],
          ),
        ),
        // 成员列表
        finCard(
          title: '家庭成员（${members.length}）',
          subtitle: canManage ? '点成员可切换当前身份；右侧按钮可修改角色 / 重命名 / 移除' : '仅所有者 / 管理员可管理成员',
          child: Column(
            children: [
              for (final m in members) _memberRow(store, m, activeId, canManage),
            ],
          ),
        ),
        // 家庭统计
        finCard(
          title: '家庭收支统计 · $_ym',
          subtitle: '按当前身份可见的账单统计；成员归属 = 账单 memberId → 账户所有者 → 账本所有者',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              navArrow(Icons.chevron_left,
                  () => setState(() => _ym = finShiftMonth(_ym, -1)), size: 18),
              navArrow(Icons.chevron_right,
                  () => setState(() => _ym = finShiftMonth(_ym, 1)), size: 18),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              finMetrics([
                ('家庭收入', finAmt(store, stats.totalIncome), pal.green),
                ('家庭支出', finAmt(store, stats.totalExpense), pal.red),
                (
                  '结余',
                  finAmt(store, stats.totalIncome - stats.totalExpense, signed: true),
                  stats.totalIncome - stats.totalExpense >= 0 ? pal.label : pal.red
                ),
              ]),
              const SizedBox(height: 6),
              Text('共 ${stats.recordCount} 笔有效统计记录（不含转账 / 投资中性流水）',
                  style: TextStyle(fontSize: 11, color: pal.secondary)),
              if (stats.byMember.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text('本月暂无成员消费数据',
                      style: TextStyle(fontSize: 12, color: pal.secondary)),
                )
              else ...[
                const SizedBox(height: 10),
                Container(height: 0.5, color: pal.separator),
                const SizedBox(height: 8),
                Text('成员消费分析（按支出从高到低）',
                    style: TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600, color: pal.secondary)),
                const SizedBox(height: 6),
                for (final s in stats.byMember)
                  _memberStatRow(store, s, stats.totalExpense),
              ],
            ],
          ),
        ),
        // 账本共享
        finCard(
          title: '账本共享设置（${ledgers.length}）',
          subtitle: '私人账本仅其所有者可见（其他成员包括管理员也无法查看）；共享账本可限定可见成员',
          child: Column(
            children: [
              for (final l in ledgers) _ledgerRow(store, l.name, l.raw, canShare),
              if (ledgers.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text('暂无账本', style: TextStyle(fontSize: 12, color: pal.secondary)),
                ),
            ],
          ),
        ),
        // 账户共享
        finCard(
          title: '账户共享设置（${accounts.length}）',
          subtitle: '私有账户仅其所有者可见；共享账户全家可见',
          child: Column(
            children: [
              for (final a in accounts) _accountRow(store, a, canShare),
            ],
          ),
        ),
        // 冲突
        finCard(
          title: '同步冲突（${conflicts.length}）',
          subtitle: '同一记录被两人先后修改且版本不一致时进入此处，由你决定保留哪一份，不会静默覆盖',
          child: conflicts.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text('当前没有未解决的编辑冲突。',
                      style: TextStyle(fontSize: 12, color: pal.secondary)),
                )
              : Column(
                  children: [
                    for (final c in conflicts.take(10)) _conflictTile(store, c),
                  ],
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 30),
          child: Text(
            '${HouseholdNotes.permissionNote}\n${HouseholdNotes.syncNote}',
            style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 未启用引导
  // ---------------------------------------------------------------------------
  Widget _onboarding(Store store) {
    return IcosPage(
      title: '家庭共享账本',
      children: [
        finCard(
          title: '启用家庭共享账本',
          subtitle: '把个人账本升级为家庭账本：支持多名成员、角色权限与私人账本隔离',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _featureRow(Icons.group_outlined, '家庭成员与角色',
                  '所有者 / 管理员 / 成员 / 只读，只读成员不能记账'),
              _featureRow(Icons.lock_outline, '共享与独立分离',
                  '账本与账户可设为共享或私人，私人内容仅其所有者可见'),
              _featureRow(Icons.bar_chart_outlined, '家庭收支统计',
                  '按成员统计收入、支出与消费占比'),
              _featureRow(Icons.merge_type, '冲突显式裁决',
                  '多人先后修改同一账单时给出冲突提示，由你选择保留哪一版'),
              const SizedBox(height: 12),
              primaryButton('启用家庭共享账本', () => _enableSheet(store)),
              const SizedBox(height: 8),
              Text('启用后你将成为「所有者」，可随时在成员列表里添加其他成员。现有账本默认保持「共享」，可在启用后逐个改为私人。',
                  style: TextStyle(fontSize: 11.5, color: pal.secondary, height: 1.55)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _featureRow(IconData icon, String title, String sub) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: pal.tint),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: pal.label)),
                  const SizedBox(height: 2),
                  Text(sub, style: TextStyle(fontSize: 11.5, color: pal.secondary)),
                ],
              ),
            ),
          ],
        ),
      );

  Future<void> _enableSheet(Store store) async {
    final ctl = TextEditingController(text: '我');
    await showFinSheet<void>(context, title: '启用家庭共享账本', builder: (ctx) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          finNote('先创建你自己的成员身份（所有者）。之后可在成员列表继续添加家人。'),
          finFormLabel('你的称呼'),
          finTextField(ctl, hint: '例如：我 / 爸爸 / 小明'),
          finSheetActions(ctx, okText: '启用', onOk: () {
            final name = ctl.text.trim();
            store.addHouseholdMember({
              'name': name.isEmpty ? '我' : name,
              'role': 'owner',
            });
            widget.controller.commit();
            Navigator.pop(ctx);
            setState(() {});
            showAppToast(context, '家庭共享账本已启用');
          }),
        ],
      );
    });
  }

  // ---------------------------------------------------------------------------
  // 成员
  // ---------------------------------------------------------------------------
  Widget _avatar(String name, double size) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: pal.tint.withValues(alpha: 0.14),
          shape: BoxShape.circle,
        ),
        child: Text(
          name.isEmpty ? '?' : name.characters.first,
          style: TextStyle(
              fontSize: size * 0.42,
              fontWeight: FontWeight.w700,
              color: pal.tint),
        ),
      );

  Widget _memberRow(Store store, Map<String, dynamic> m, String? activeId, bool canManage) {
    final id = '${m['id']}';
    final role = '${m['role'] ?? 'member'}';
    final isActive = id == activeId;
    final roleColor = role == 'owner'
        ? pal.tint
        : (role == 'admin'
            ? pal.orange
            : (role == 'viewer' ? pal.tertiary : pal.green));
    return InkWell(
      onTap: isActive
          ? null
          : () async {
              final ok = await appConfirm(context, '切换身份',
                  '将当前身份切换为「${m['name']}」（${HouseholdService.roleLabel(role)}）。切换后账本列表、统计与记账权限都会按该成员生效。');
              if (ok != true) return;
              store.setActiveMember(id);
              widget.controller.commit();
              setState(() {});
              if (mounted) showAppToast(context, '当前身份：${m['name']}');
            },
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            _avatar('${m['name'] ?? ''}', 36),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text('${m['name'] ?? ''}',
                            style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: pal.label),
                            overflow: TextOverflow.ellipsis),
                      ),
                      if (isActive) ...[
                        const SizedBox(width: 6),
                        finBadge('当前身份', color: pal.green),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(HouseholdService.roleHint(role),
                      style: TextStyle(fontSize: 11, color: pal.tertiary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            finBadge(HouseholdService.roleLabel(role), color: roleColor),
            if (canManage)
              navArrow(Icons.more_horiz, () => _memberMore(store, m)),
          ],
        ),
      ),
    );
  }

  Future<void> _memberMore(Store store, Map<String, dynamic> m) async {
    final id = '${m['id']}';
    await showFinSheet<void>(context, title: '${m['name'] ?? '成员'} · 管理', builder: (ctx) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _actionRow(Icons.edit_outlined, '重命名', () async {
            final name = await appAskText(context, '重命名成员', '${m['name'] ?? ''}');
            if (name == null || name.trim().isEmpty) return;
            store.updateHouseholdMember(id, {'name': name.trim()});
            widget.controller.commit();
            if (context.mounted) {
              Navigator.pop(ctx);
              setState(() {});
            }
          }),
          finFormLabel('角色权限（点击切换）'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final r in HouseholdService.roles)
                pillChip(
                  label: HouseholdService.roleLabel(r),
                  selected: '${m['role']}' == r,
                  onTap: () {
                    final ok = store.updateHouseholdMember(id, {'role': r});
                    if (!ok) {
                      showAppToast(context, '至少需要保留一名所有者');
                      return;
                    }
                    widget.controller.commit();
                    Navigator.pop(ctx);
                    setState(() {});
                    showAppToast(context, '${m['name']} 已设为${HouseholdService.roleLabel(r)}');
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          _actionRow(Icons.delete_outline, '移除成员（其私人账本归属转给所有者）', () async {
            final ok = await appConfirm(context, '移除成员',
                '将「${m['name']}」从家庭账本中移除；其私人账本与私有账户的归属会转给剩余所有者，账单不会删除。确定吗？');
            if (ok != true) return;
            final done = store.removeHouseholdMember(id);
            if (!done) {
              showAppToast(context, '至少需要保留一名所有者，无法移除');
              return;
            }
            widget.controller.commit();
            if (context.mounted) {
              Navigator.pop(ctx);
              setState(() {});
              showAppToast(context, '已移除成员');
            }
          }, danger: true),
        ],
      );
    });
  }

  Future<void> _addMemberSheet(Store store) async {
    final nameCtl = TextEditingController();
    String role = 'member';
    await showFinSheet<void>(context, title: '添加家庭成员', builder: (ctx) {
      return StatefulBuilder(builder: (ctx, setSheet) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            finFormLabel('成员称呼'),
            finTextField(nameCtl, hint: '例如：妈妈 / 孩子'),
            finFormLabel('角色'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in const ['admin', 'member', 'viewer'])
                  pillChip(
                    label: HouseholdService.roleLabel(r),
                    selected: role == r,
                    onTap: () => setSheet(() => role = r),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(HouseholdService.roleHint(role),
                style: TextStyle(fontSize: 11.5, color: pal.secondary, height: 1.5)),
            finSheetActions(ctx, okText: '添加', onOk: () {
              final name = nameCtl.text.trim();
              if (name.isEmpty) {
                showAppToast(context, '请输入成员称呼');
                return;
              }
              store.addHouseholdMember({'name': name, 'role': role});
              widget.controller.commit();
              Navigator.pop(ctx);
              setState(() {});
              showAppToast(context, '已添加成员 $name');
            }),
          ],
        );
      });
    });
  }

  Widget _memberStatRow(Store store, MemberStat s, double totalExpense) {
    final share = totalExpense <= 0 ? 0.0 : (s.expense / totalExpense).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _avatar(s.name, 26),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${s.name} · ${HouseholdService.roleLabel(s.role)}',
                    style: TextStyle(fontSize: 12.5, color: pal.label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ),
              Text('支出 ${finAmt(store, s.expense)}',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: pal.red)),
            ],
          ),
          const SizedBox(height: 5),
          finBar(share, color: pal.red, height: 5),
          const SizedBox(height: 4),
          Text(
            '收入 ${finAmt(store, s.income)} · 结余 ${finAmt(store, s.balance, signed: true)} · '
            '${s.count} 笔 · 支出占比 ${(share * 100).toStringAsFixed(1)}%',
            style: TextStyle(fontSize: 11, color: pal.secondary),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 账本 / 账户共享
  // ---------------------------------------------------------------------------
  String _memberName(Store store, String id) {
    if (id.isEmpty) return '未指定';
    return '${store.householdMemberById(id)?['name'] ?? '已移除成员'}';
  }

  Widget _ledgerRow(Store store, String name, Map<String, dynamic> raw, bool canShare) {
    final scope = '${raw['scope'] ?? 'shared'}';
    final priv = scope == 'private';
    final owner = '${raw['ownerMemberId'] ?? ''}';
    final ids = raw['memberIds'];
    final limited = !priv && ids is List && ids.isNotEmpty;
    final sub = priv
        ? '私人 · 仅 ${_memberName(store, owner)} 可见'
        : (limited
            ? '共享 · 限定 ${ids.map((e) => _memberName(store, '$e')).join('、')} 可见'
            : '共享 · 全体成员可见');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: (priv ? pal.orange : pal.tint).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(priv ? Icons.lock_outline : Icons.folder_shared_outlined,
                size: 16, color: priv ? pal.orange : pal.tint),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: pal.label)),
                const SizedBox(height: 2),
                Text(sub, style: TextStyle(fontSize: 11, color: pal.secondary)),
              ],
            ),
          ),
          if (canShare)
            TextButton(
              onPressed: () => _ledgerSharingSheet(store, name, raw),
              child: Text(tr('设置'), style: const TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }

  Future<void> _ledgerSharingSheet(Store store, String name, Map<String, dynamic> raw) async {
    String scope = '${raw['scope'] ?? 'shared'}';
    String owner = '${raw['ownerMemberId'] ?? ''}';
    final prevIds = raw['memberIds'];
    final ids = <String>{
      if (prevIds is List) ...prevIds.map((e) => '$e')
    };
    final members = store.householdMembers;
    await showFinSheet<void>(context, title: '账本共享 · $name', builder: (ctx) {
      return StatefulBuilder(builder: (ctx, setSheet) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            finFormLabel('可见范围'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                pillChip(
                  label: '共享账本',
                  selected: scope == 'shared',
                  onTap: () => setSheet(() => scope = 'shared'),
                ),
                pillChip(
                  label: '私人账本',
                  selected: scope == 'private',
                  color: pal.orange,
                  onTap: () => setSheet(() => scope = 'private'),
                ),
              ],
            ),
            finFormLabel('账本所有者'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in members)
                  pillChip(
                    label: '${m['name']}',
                    selected: owner == '${m['id']}',
                    onTap: () => setSheet(() => owner = '${m['id']}'),
                  ),
              ],
            ),
            if (scope == 'shared') ...[
              finFormLabel('限定可见成员（不选 = 全体成员可见；所有者与管理员始终可见）'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in members)
                    pillChip(
                      label: '${m['name']}',
                      selected: ids.contains('${m['id']}'),
                      onTap: () => setSheet(() {
                        final id = '${m['id']}';
                        if (!ids.remove(id)) ids.add(id);
                      }),
                    ),
                ],
              ),
            ] else
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('私人账本仅「${_memberName(store, owner.isEmpty ? store.activeMemberId ?? '' : owner)}」可见，'
                    '其他成员（包括所有者 / 管理员）都无法查看其中账单。',
                    style: TextStyle(fontSize: 11.5, color: pal.secondary, height: 1.5)),
              ),
            finSheetActions(ctx, okText: '保存设置', onOk: () {
              store.setLedgerSharing(
                name,
                scope: scope,
                ownerMemberId: owner.isEmpty ? (store.activeMemberId ?? '') : owner,
                memberIds: scope == 'shared' ? ids.toList() : <String>[],
              );
              widget.controller.commit();
              Navigator.pop(ctx);
              setState(() {});
              showAppToast(context, '账本共享设置已保存');
            }),
          ],
        );
      });
    });
  }

  Widget _accountRow(Store store, dynamic a, bool canShare) {
    final scope = '${a.raw['scope'] ?? 'shared'}';
    final priv = scope == 'private';
    final owner = '${a.raw['ownerMemberId'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(a.displayName,
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: pal.label),
                          overflow: TextOverflow.ellipsis),
                    ),
                    const SizedBox(width: 6),
                    finBadge(priv ? '私人' : '共享',
                        color: priv ? pal.orange : pal.green),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  priv ? '仅 ${_memberName(store, owner)} 可见' : '全体成员可见',
                  style: TextStyle(fontSize: 11, color: pal.secondary),
                ),
              ],
            ),
          ),
          if (canShare)
            TextButton(
              onPressed: () => _accountSharingSheet(store, a),
              child: Text(tr('设置'), style: const TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }

  Future<void> _accountSharingSheet(Store store, dynamic a) async {
    String scope = '${a.raw['scope'] ?? 'shared'}';
    String owner = '${a.raw['ownerMemberId'] ?? ''}';
    final members = store.householdMembers;
    await showFinSheet<void>(context, title: '账户共享 · ${a.name}', builder: (ctx) {
      return StatefulBuilder(builder: (ctx, setSheet) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            finFormLabel('可见范围'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                pillChip(
                  label: '共享账户',
                  selected: scope == 'shared',
                  onTap: () => setSheet(() => scope = 'shared'),
                ),
                pillChip(
                  label: '私有账户',
                  selected: scope == 'private',
                  color: pal.orange,
                  onTap: () => setSheet(() => scope = 'private'),
                ),
              ],
            ),
            finFormLabel('账户所有者'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in members)
                  pillChip(
                    label: '${m['name']}',
                    selected: owner == '${m['id']}',
                    onTap: () => setSheet(() => owner = '${m['id']}'),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text('私有账户及其账单仅所有者可见，其他成员在账单列表、统计和搜索中都看不到。',
                style: TextStyle(fontSize: 11.5, color: pal.secondary, height: 1.5)),
            finSheetActions(ctx, okText: '保存设置', onOk: () {
              store.setAccountSharing(
                '${a.id}',
                scope: scope,
                ownerMemberId: owner.isEmpty ? (store.activeMemberId ?? '') : owner,
              );
              widget.controller.commit();
              Navigator.pop(ctx);
              setState(() {});
              showAppToast(context, '账户共享设置已保存');
            }),
          ],
        );
      });
    });
  }

  // ---------------------------------------------------------------------------
  // 冲突
  // ---------------------------------------------------------------------------
  Widget _conflictTile(Store store, Map<String, dynamic> c) {
    String amtOf(Map<String, dynamic> raw) {
      final v = raw['amount'];
      final n = v is num ? v.toDouble() : num.tryParse('$v')?.toDouble() ?? 0;
      return finAmt(store, n);
    }

    final local = c['local'] is Map ? Map<String, dynamic>.from(c['local'] as Map) : <String, dynamic>{};
    final remote = c['remote'] is Map ? Map<String, dynamic>.from(c['remote'] as Map) : <String, dynamic>{};
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: pal.orange.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.warning_amber_rounded, size: 16, color: pal.orange),
              const SizedBox(width: 6),
              Expanded(
                child: Text('账单编辑冲突 · ${c['entityId'] ?? ''}',
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: pal.label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '本机版本（${_memberName(store, '${c['localBy'] ?? ''}')}）：'
            '${local['note'] ?? ''} · ${amtOf(local)} · ${local['date'] ?? ''}',
            style: TextStyle(fontSize: 11.5, color: pal.label, height: 1.5),
          ),
          const SizedBox(height: 2),
          Text(
            '远端版本（${_memberName(store, '${c['remoteBy'] ?? ''}')}）：'
            '${remote['note'] ?? ''} · ${amtOf(remote)} · ${remote['date'] ?? ''}',
            style: TextStyle(fontSize: 11.5, color: pal.secondary, height: 1.5),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _conflictBtn('保留本机版本', pal.tint, () {
                  store.resolveHouseholdConflict('${c['id']}', 'local');
                  widget.controller.commit();
                  setState(() {});
                  showAppToast(context, '已保留本机版本');
                }),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _conflictBtn('采用远端版本', pal.orange, () {
                  store.resolveHouseholdConflict('${c['id']}', 'remote');
                  widget.controller.commit();
                  setState(() {});
                  showAppToast(context, '已采用远端版本');
                }),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _conflictBtn(String label, Color c, VoidCallback onTap) => Pressable(
        onTap: onTap,
        child: Container(
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: 12.5, fontWeight: FontWeight.w600, color: c)),
        ),
      );

  Widget _actionRow(IconData icon, String label, VoidCallback onTap, {bool danger = false}) {
    final c = danger ? pal.red : pal.label;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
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