import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 本地备份分段：自动备份开关 + 立即备份 + 从 .bak 恢复。
/// [embedded] 为 true 时只返回内容列（供统一「备份与同步」页复用）；
/// 为 false 时仍是独立 IcosPage（保留深链与旧测试兼容）。
class BackupPage extends StatefulWidget {
  final AppController controller;
  final bool embedded;
  const BackupPage({
    super.key,
    required this.controller,
    this.embedded = false,
  });

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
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

  void _refresh() => setState(() {});

  void _toast(String msg) => showAppToast(context, msg);

  @override
  Widget build(BuildContext context) {
    final body = _content();
    if (widget.embedded) return body;
    return IcosPage(title: '备份与恢复', children: [body]);
  }

  Widget _content() {
    final c = widget.controller;
    final store = c.store;
    if (store == null) return const SizedBox.shrink();
    final info = c.backupInfo;
    final auto = store.state.settings.autoBackup;
    final last = store.state.lastBackup;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        card([
          optionRow(
            icon: Icons.autorenew,
            title: '自动备份',
            sub: last != null && last.isNotEmpty ? '最近备份：$last' : '开启后每天自动备份',
            right: icosSwitch(auto, (v) {
              store.state.settings.raw['autoBackup'] = v;
              c.commit();
              _refresh();
              _toast(v ? '每天自动备份已开启' : '已关闭自动备份');
            }),
          ),
          optionRow(
            icon: Icons.save_outlined,
            title: '立即备份',
            sub: c.snapshotCount > 0
                ? '已保留 ${c.snapshotCount} 份每日快照'
                : '立即生成包含账单与偏好设置的本地快照',
            onTap: () async {
              final snap = await c.takeSnapshot();
              _refresh();
              _toast(snap == null
                  ? '暂无可备份的数据'
                  : '备份已生成：${snap.split('/').last}（${store.state.records.length} 条账单）');
            },
          ),
          optionRow(
            icon: Icons.upload_outlined,
            title: '恢复备份',
            sub: info == null
                ? '暂无可用备份'
                : '最近备份包含 ${info.count} 条账单及配套数据',
            onTap: () async {
              if (info == null) {
                _toast('暂无可用备份');
                return;
              }
              // 恢复前差异预览：逐条级新增 / 缺失 / 变更统计
              final cur = store.state.records.length;
              final curAcc = store.state.accounts.length;
              final diff = await c.previewLocalBackupDiff();
              final diffText = diff == null ? '' : '\n${diff.summary}\n';
              final ok = await askConfirm(
                  context,
                  '恢复备份？',
                  '备份包含 ${info.count} 条账单，以及账户、分类、预算和应用偏好设置。\n'
                      '当前数据：$cur 条账单、$curAcc 个账户。$diffText\n'
                      '恢复后将整体替换当前数据。系统会在恢复前自动创建快照，必要时可回退；锁屏密码等本机安全设置将保留。',
                  okText: '恢复');
              if (ok != true) return;
              final done = await c.restoreBackupAsync();
              if (!mounted) return;
              if (done) {
                // 恢复后核对：条数与备份一致才提示成功，不一致如实报数
                final after = store.state.records.length;
                final afterAcc = store.state.accounts.length;
                _toast(after == info.count
                    ? '恢复完成：$after 条账单、$afterAcc 个账户，数量核对一致'
                    : '恢复完成：当前 $after 条账单、$afterAcc 个账户；备份为 ${info.count} 条，请核对恢复结果');
              } else {
                _toast('备份文件无法读取，可能已损坏或密码不正确');
              }
              _refresh();
            },
          ),
          if (info != null)
            optionRow(
              icon: Icons.playlist_add_outlined,
              title: '选择性恢复（按日期导入）',
              sub: '按日期、账户或账本筛选账单并合并到当前账本，不替换现有设置',
              onTap: () => _selectiveRestore(c),
            ),
        ]),
        const SizedBox(height: 16),
        groupTitle('历史快照'),
        card([
          optionRow(
            icon: Icons.history,
            title: '恢复指定日期快照',
            sub: c.snapshotCount > 0
                ? '已保留 ${c.snapshotCount} 份，选择某天恢复'
                : '暂无每日快照，开启自动备份后每天生成',
            onTap: c.snapshotCount == 0 ? null : () => _showSnapshotPicker(c),
          ),
        ]),
        if (info != null)
          fieldHint(
              '最近备份：${last ?? '—'} · 约 ${(info.size / 1024).toStringAsFixed(1)} KB')
        else
          fieldHint('每次保存留一份 .bak，自动备份保留最近 7 天。'),
      ],
    );
  }

  /// 选择某一天的每日快照恢复：展示日期与当时记录条数，二次确认后覆盖。
  void _showSnapshotPicker(AppController c) {
    final store = c.store;
    if (store == null) return;
    final snaps = c.listSnapshots();
    if (snaps.isEmpty) {
      _toast('暂无每日快照');
      return;
    }
    showAppSheet<void>(
        context: context,
        builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                    child: Row(children: [
                      Text(tr('恢复指定日期快照'),
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: pal.label)),
                      const Spacer(),
                      closeButton(() => Navigator.pop(ctx)),
                    ]),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Text(tr('将恢复指定日期的快照并替换当前数据。恢复前会自动创建回退快照，锁屏密码等本机安全设置保留。'),
                        style: TextStyle(
                            fontSize: 11, color: pal.tertiary, height: 1.5)),
                  ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final s in snaps)
                          optionRow(
                            icon: Icons.calendar_today_outlined,
                            title: s.id,
                            sub: '${s.count} 条记录',
                            onTap: () async {
                              Navigator.pop(ctx);
                              final cur = store.state.records.length;
                              final diff = await c.previewSnapshotDiff(s.id);
                              final diffText =
                                  diff == null ? '' : '\n${diff.summary}\n';
                              final ok = await askConfirm(
                                  context,
                                  '恢复到 ${s.id}？',
                                  '该快照包含 ${s.count} 条账单，当前有 $cur 条。$diffText\n'
                                      '恢复后将替换当前数据；系统会在恢复前自动创建回退快照。',
                                  okText: '恢复');
                              if (ok != true || !mounted) return;
                              final restored =
                                  await c.restoreSnapshotAsync(s.id);
                              if (!mounted) return;
                              if (restored == null) {
                                _toast('快照已损坏，无法恢复');
                              } else {
                                // 恢复后核对：条数一致才提示核对通过
                                final after = store.state.records.length;
                                _toast(after == restored
                                    ? '恢复完成：$after 条账单，数量核对一致'
                                    : '恢复完成：当前 $after 条，快照为 $restored 条，请核对恢复结果');
                              }
                              _refresh();
                            },
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ));
  }

  /// 选择性恢复：日期范围 + 可选账户 / 账本范围，先展示逐条差异预览再并入
  /// （只增不删，同 id 以当前为准；按账户 / 账本限定只恢复该范围内的账单）。
  void _selectiveRestore(AppController c) {
    final store = c.store;
    if (store == null) return;
    final now = DateTime.now();
    String dayKey(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final fromCtl = TextEditingController(
        text: dayKey(now.subtract(const Duration(days: 30))));
    final toCtl = TextEditingController(text: dayKey(now));
    final fromNode = FocusNode();
    final toNode = FocusNode();
    var accountIds = <String>{};
    String? ledger;
    var includePreferences = false;

    String accountLabel() {
      if (accountIds.isEmpty) return '全部账户';
      final names = store.state.accounts
          .where((a) => accountIds.contains(a.id))
          .map((a) => a.displayName)
          .toList();
      if (names.isEmpty) return '已选 ${accountIds.length} 个账户';
      return names.length <= 2
          ? names.join('、')
          : '${names.take(2).join('、')} 等 ${names.length} 个';
    }

    Future<Set<String>?> pickAccounts() {
      var temp = <String>{...accountIds};
      return showAppSheet<Set<String>>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setPick) => SafeArea(
            child: ConstrainedBox(
              constraints:
                  BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  pickerHeader(
                    title: '选择账户范围',
                    trailing: accountIds.isEmpty ? '全部' : '${accountIds.length} 个',
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text('不勾选任何账户 = 全部账户',
                              style: TextStyle(
                                  fontSize: 11, color: pal.tertiary)),
                        ),
                        TextButton(
                          onPressed: () => setPick(() => temp = <String>{}),
                          child: Text(tr('清空')),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final a in store.state.accounts)
                          ListTile(
                            dense: true,
                            leading: Icon(
                              temp.contains(a.id)
                                  ? Icons.check_circle
                                  : Icons.radio_button_unchecked,
                              size: 20,
                              color: temp.contains(a.id)
                                  ? pal.tint
                                  : pal.tertiary,
                            ),
                            title: Text(a.displayName,
                                style: TextStyle(
                                    fontSize: 13, color: pal.label)),
                            subtitle: Text(a.type == 'credit' ? '信用卡' : '账户',
                                style: TextStyle(
                                    fontSize: 10.5, color: pal.tertiary)),
                            onTap: () => setPick(() {
                              if (!temp.add(a.id)) temp.remove(a.id);
                            }),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(ctx, temp),
                        style: ElevatedButton.styleFrom(
                            backgroundColor: pal.tint,
                            foregroundColor: Colors.white),
                        child: Text(tr('确定')),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Future<String?> pickLedger() {
      return showAppSheet<String?>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              pickerHeader(title: '选择账本范围'),
              ListTile(
                dense: true,
                leading: Icon(
                    ledger == null
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    size: 20,
                    color: ledger == null ? pal.tint : pal.tertiary),
                title: Text('全部账本', style: TextStyle(fontSize: 13)),
                onTap: () => Navigator.pop(ctx, ''),
              ),
              for (final l in store.state.ledgers)
                ListTile(
                  dense: true,
                  leading: Icon(
                      ledger == l.id
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      size: 20,
                      color: ledger == l.id ? pal.tint : pal.tertiary),
                  title: Text(l.name, style: TextStyle(fontSize: 13)),
                  onTap: () => Navigator.pop(ctx, l.id),
                ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      );
    }

    showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
                16, 14, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('选择性恢复',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: pal.label)),
                const SizedBox(height: 6),
                Text(
                  '将备份中指定日期、账户或账本范围内的账单合并到当前账本：\n'
                  '· 只增不删，范围外账单与账户结构保持不变\n'
                  '· 同一账单两边都有时以当前版本为准\n'
                  '· 缺失的账户、分类和标签会自动补齐\n'
                  '· 默认不修改偏好设置，可在下方选择一并恢复',
                  style:
                      TextStyle(fontSize: 12, color: pal.tertiary, height: 1.6),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: fromCtl,
                        focusNode: fromNode,
                        keyboardType: TextInputType.datetime,
                        decoration: const InputDecoration(
                          labelText: '开始日期',
                          hintText: 'yyyy-MM-dd',
                        ),
                        onSubmitted: (_) => toNode.requestFocus(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: toCtl,
                        focusNode: toNode,
                        keyboardType: TextInputType.datetime,
                        decoration: const InputDecoration(
                          labelText: '结束日期',
                          hintText: 'yyyy-MM-dd',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                optionRow(
                  icon: Icons.account_balance_wallet_outlined,
                  title: '账户范围',
                  sub: accountLabel(),
                  right: Icon(Icons.chevron_right,
                      size: 18, color: pal.tertiary),
                  onTap: () async {
                    final picked = await pickAccounts();
                    if (picked == null) return;
                    setSheet(() => accountIds = {...picked});
                  },
                ),
                optionRow(
                  icon: Icons.menu_book_outlined,
                  title: '账本范围',
                  sub: ledger == null ? '全部账本' : ledger,
                  right: Icon(Icons.chevron_right,
                      size: 18, color: pal.tertiary),
                  onTap: () async {
                    final picked = await pickLedger();
                    if (picked == null) return;
                    setSheet(() => ledger = picked.isEmpty ? null : picked);
                  },
                ),
                optionRow(
                  icon: Icons.tune,
                  title: '恢复偏好设置',
                  sub: '预算、汇率、主题与功能显示等；不含密码和云登录凭据',
                  right: icosSwitch(includePreferences, (v) {
                    setSheet(() => includePreferences = v);
                  }),
                  onTap: () =>
                      setSheet(() => includePreferences = !includePreferences),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('取消'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () async {
                          final from = fromCtl.text.trim();
                          final to = toCtl.text.trim();
                          final re = RegExp(r'^\d{4}-\d{2}-\d{2}$');
                          if (!re.hasMatch(from) || !re.hasMatch(to)) {
                            _toast('日期格式应为 yyyy-MM-dd');
                            return;
                          }
                          if (from.compareTo(to) > 0) {
                            _toast('开始日期不能晚于结束日期');
                            return;
                          }
                          // 先做差异预览（总数 / 新增 / 已存在 + 样本）
                          final preview = await c.previewLocalBackupRange(
                              from, to,
                              accountIds:
                                  accountIds.isEmpty ? null : accountIds,
                              ledger: ledger);
                          if (!mounted) return;
                          if (preview == null) {
                            _toast('本地备份不存在或校验失败');
                            return;
                          }
                          if (preview.matched == 0) {
                            _toast('备份中该范围没有符合条件的账单');
                            return;
                          }
                          Navigator.pop(ctx);
                          if (preview.newCount == 0) {
                            _toast(
                                '该范围 ${preview.matched} 条账单当前都已存在，无需导入');
                            return;
                          }
                          final samples = preview.items.take(5).map((it) =>
                              '· ${it.date.length >= 10 ? it.date.substring(0, 10) : it.date} ${it.note.isEmpty ? '（无备注）' : it.note} ${it.currency} ${it.amount.toStringAsFixed(2)}${it.exists ? '（已存在，跳过）' : '（将新增）'}');
                          final ok = await askConfirm(
                              context,
                              '导入 ${preview.newCount} 条账单？',
                              '匹配 ${preview.matched} 条：将新增 ${preview.newCount} 条、'
                                  '已存在跳过 ${preview.existingCount} 条。\n'
                                  '${samples.join('\n')}'
                                  '${preview.items.length < preview.matched || preview.matched > 5 ? '\n…' : ''}\n'
                                  '账单只增不删，同 id 以当前为准。'
                                  '${includePreferences ? '\n预算、汇率、主题和功能显示等偏好设置将采用备份值；密码及云登录凭据保留本机。' : ''}',
                              okText: '导入');
                          if (ok != true || !mounted) return;
                          final added = await c.mergeLocalBackupRange(from, to,
                              accountIds:
                                  accountIds.isEmpty ? null : accountIds,
                              ledger: ledger,
                              includePreferences: includePreferences);
                          if (!mounted) return;
                          final preferenceText =
                              includePreferences ? '，偏好设置已同步' : '';
                          _toast(added == null
                              ? '导入失败：备份不可用'
                              : added == 0
                                  ? '没有新账单需要导入（重复账单以当前版本为准）$preferenceText'
                                  : '已并入 $added 条账单$preferenceText');
                          _refresh();
                        },
                        style: ElevatedButton.styleFrom(
                            backgroundColor: pal.tint,
                            foregroundColor: Colors.white),
                        child: const Text('预览并导入'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() {
      fromCtl.dispose();
      toCtl.dispose();
      fromNode.dispose();
      toNode.dispose();
    });
  }
}
