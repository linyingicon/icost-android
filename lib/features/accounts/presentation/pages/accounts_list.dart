part of 'accounts_page.dart';

/// 账户管理：新增 / 编辑 / 删除 / 隐藏
class AccountsPage extends StatefulWidget {
  final AppController controller;

  /// 预览/截图用：进入后自动弹出新增表单
  final bool openForm;
  const AccountsPage(
      {super.key, required this.controller, this.openForm = false});

  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage> {
  String? _err;

  @override
  void initState() {
    super.initState();
    // 本页常作为独立路由打开，不经过 AppShell；需自行监听数据变化，
    // 否则偏好开关点击后只有 toast、开关状态不会翻转。
    widget.controller.addListener(_refresh);
    if (widget.openForm) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openForm());
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Store get store => widget.controller.store!;

  // ---------- 显示与记账偏好（从原二级页面并入）----------

  void _setPref(String key, dynamic value, String toastText) {
    store.setAssetSetting(key, value);
    // 先本地刷新，开关第一时间翻转，不依赖数据落盘/通知
    if (mounted) setState(() {});
    widget.controller.commit();
    if (mounted) {
      showAppToast(context, toastText);
    }
  }

  void _pickPriority(bool expense) {
    final accounts = store.state.accounts.where((a) => !a.hidden).toList();
    final st = store.state.settings;
    final current =
        expense ? st.priorityExpenseAccount : st.priorityIncomeAccount;
    showAppSheet(
        context: context,
        builder: (_) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                    child: Text(expense ? '优先支出账户' : '优先收入账户',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: pal.label)),
                  ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        pickRow(
                          icon: Icons.remove_circle_outline,
                          iconColor: pal.secondary,
                          title: '未设置',
                          selected: current.isEmpty,
                          onTap: () {
                            _setPref(
                                expense
                                    ? 'priorityExpenseAccount'
                                    : 'priorityIncomeAccount',
                                '',
                                '已取消优先账户');
                            Navigator.pop(context);
                          },
                        ),
                        for (final a in accounts)
                          pickRow(
                            icon: Icons.account_balance_wallet_outlined,
                            title: a.displayName,
                            titleWidget: AccountNameText(
                              account: a,
                              style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w400,
                                  color: pal.label),
                            ),
                            selected: current == a.id,
                            onTap: () {
                              _setPref(
                                  expense
                                      ? 'priorityExpenseAccount'
                                      : 'priorityIncomeAccount',
                                  a.id,
                                  expense ? '已设置优先支出账户' : '已设置优先收入账户');
                              Navigator.pop(context);
                            },
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ));
  }

  Widget _prefSwitchRow({
    required IconData icon,
    required String title,
    required String sub,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
      child: Row(
        children: [
          Icon(icon, size: 20, color: pal.tint),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontSize: 15, color: pal.label)),
                const SizedBox(height: 3),
                Text(sub, style: TextStyle(fontSize: 11, color: pal.secondary)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          icosSwitch(value, onChanged),
        ],
      ),
    );
  }

  Widget _prefPriorityRow(bool expense) {
    final st = store.state.settings;
    final acc = store.account(
        expense ? st.priorityExpenseAccount : st.priorityIncomeAccount);
    return InkWell(
      onTap: () => _pickPriority(expense),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 12, 0),
        child: SizedBox(
          height: 62,
          child: Row(
            children: [
              Icon(expense ? Icons.call_received : Icons.call_made,
                  size: 20, color: pal.tint),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(expense ? '优先支出账户' : '优先收入账户',
                        style: TextStyle(fontSize: 15, color: pal.label)),
                    const SizedBox(height: 3),
                    Text(tr('记账时优先显示在账户列表顶部'),
                        style: TextStyle(fontSize: 11, color: pal.secondary)),
                  ],
                ),
              ),
              Text(acc?.name ?? '未设置',
                  style: TextStyle(fontSize: 12.5, color: pal.secondary)),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, size: 16, color: pal.chevron),
            ],
          ),
        ),
      ),
    );
  }

  Widget _prefSection() {
    final st = store.state.settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        groupTitle('显示与记账偏好'),
        card([
          _prefSwitchRow(
            icon: Icons.account_balance_wallet_outlined,
            title: '资产',
            sub: '关闭后底部不显示资产标签',
            value: st.assetsEnabled,
            onChanged: (v) =>
                _setPref('assetsEnabled', v, v ? '已开启资产' : '已关闭资产'),
          ),
          _prefSwitchRow(
            icon: Icons.visibility_outlined,
            title: '记账时可选隐藏账户',
            sub: '开启后，已隐藏账户也会出现在账户选择里',
            value: st.showHiddenInEditor,
            onChanged: (v) => _setPref(
                'showHiddenInEditor', v, v ? '记账时可选择隐藏账户' : '记账时隐藏账户不可选'),
          ),
          _prefSwitchRow(
            icon: Icons.bookmark_border_outlined,
            title: '账户可选择归属账本',
            sub: '开启后，添加/编辑账户时可指定归属账本',
            value: st.accountLedgerSelectable,
            onChanged: (v) => _setPref(
                'accountLedgerSelectable', v, v ? '已开启账户选择账本' : '账户默认归属当前账本'),
          ),
        ]),
        groupTitle('账户排序'),
        card([
          ListTile(
            leading: Icon(Icons.sort_outlined, color: pal.tint),
            title: Text(tr('自定义账户顺序'),
                style: TextStyle(fontSize: 14, color: pal.label)),
            subtitle: Text('拖动排序，记账选账户时按此顺序展示',
                style: TextStyle(fontSize: 12, color: pal.tertiary)),
            trailing: Icon(Icons.chevron_right, color: pal.chevron),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => AccountOrderPage(controller: widget.controller),
              ),
            ),
          ),
        ]),
        groupTitle('记账优先账户'),
        card([
          _prefPriorityRow(true),
          const Padding(
              padding: EdgeInsets.only(left: 16), child: Divider(height: 0.5)),
          _prefPriorityRow(false),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
          child: Text(tr('未设置时，账户选择按名称顺序排序。'),
              style: TextStyle(fontSize: 11, color: pal.tertiary)),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return IcosPage(
      title: '账户管理',
      children: [
        if (_err != null)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: pal.redSoft, borderRadius: BorderRadius.circular(12)),
            child: Text(_err!, style: TextStyle(fontSize: 13, color: pal.red)),
          ),
        // 显示与记账偏好（整页并入账户页，对齐 Web openAssetSheet，取消二级页面）
        _prefSection(),
        const SizedBox(height: 16),
      ],
    );
  }

  Future<void> _openForm([Account? acc]) async {
    // 新增账户：直接进「选择类型」，不再先经过账户管理列表
    if (acc == null) {
      final added = await createAccountFlow(context, widget.controller);
      if (added && mounted) setState(() => _err = null);
      return;
    }
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => AccountFormSheet(
            controller: widget.controller, account: acc, fullPage: true),
      ),
    );
    if (result == null) return;
    if (!mounted) return;
    if (result['delete'] == true) {
      final deleted = await deleteAccountFlow(context, widget.controller, acc);
      if (deleted && mounted) setState(() => _err = null);
      return;
    }
    setState(() {
      // 余额走留痕路径（差额生成「余额调整」账单），不直接覆盖
      store.updateAccountWithBalanceTrace(acc.id, result);
      _err = null;
    });
    widget.controller.commit();
  }
}

/// 新增账户全流程：直接弹「选择类型」页 → 选完进表单 → 保存落库
/// 资产页 / 账户管理页共用，不再中间套一层账户管理列表。
/// 返回 true 表示已新增成功。
Future<bool> createAccountFlow(
    BuildContext context, AppController controller) async {
  // 「选类型 → 填表单」是一个两步向导：表单页点返回应退回「选择类型」页，
  // 让用户能重选类型/银行，而不是一次退到底直接回到主界面。
  // 类型选择页选完即 pop，因此这里用循环：表单返回(null)时重新打开类型页，
  // 只有用户在类型页主动返回(null)才真正结束整个流程。
  Map<String, String>? preset;
  Map<String, dynamic>? result;
  while (true) {
    if (!context.mounted) return false;
    preset = await Navigator.of(context).push<Map<String, String>>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: pal.bg,
          body: AccountTypePicker(controller: controller),
        ),
      ),
    );
    if (preset == null || !context.mounted) return false;
    result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => AccountFormSheet(
            controller: controller, preset: preset!, fullPage: true),
      ),
    );
    // 表单返回（未保存）→ 回到类型选择页重新选，而不是退出到主界面。
    if (result == null) {
      if (!context.mounted) return false;
      continue;
    }
    break;
  }
  // 拆分模式：一次生成多个独立账户
  final split = result['_splitAccounts'];
  if (split is List && split.isNotEmpty) {
    for (final a in split) {
      if (a is Map<String, dynamic>) {
        final acc = Map<String, dynamic>.from(a);
        if ((preset['icon'] ?? '').isNotEmpty && (acc['icon'] ?? '').isEmpty) {
          acc['icon'] = preset['icon'];
        }
        acc['openingRecord'] = true;
        controller.store?.addAccount(acc);
      }
    }
    controller.commit();
    return true;
  }
  if ((preset['icon'] ?? '').isNotEmpty) result['icon'] = preset['icon'];
  result['openingRecord'] = true;
  // 「共享同银行额度」内部标记：不写进账户，保存后把同银行已有信用卡
  // 一并纳入新卡的 limitGroup，额度才能真正联动（取最高、欠款累加）。
  final shareBank = '${result.remove('_shareBank') ?? ''}';
  final created = controller.store?.addAccount(result);
  if (created != null && shareBank.isNotEmpty) {
    final grp = created.limitGroup;
    if (grp.isNotEmpty) {
      final ids = accountsToRegroup(
          controller.store?.state.accounts ?? <Account>[],
          shareBank,
          created.id);
      for (final id in ids) {
        controller.store?.updateAccount(id, {'limitGroup': grp});
      }
    }
  }
  controller.commit();
  // 股票账户：初始余额视为账户现金，保存后直接进入「添加持仓」，
  // 用户可以马上搜索并选择股票，不用再回资产页二次进入。
  if (created != null &&
      preset['type'] == 'invest' &&
      (preset['_autoAddHoldings'] == '1' ||
          preset['name'] == '股票' ||
          preset['name'] == '基金' ||
          preset['icon'] == 'svg:stock' ||
          preset['icon'] == 'svg:fund')) {
    if (!created.raw.containsKey('stockCash')) {
      created.raw['stockCash'] = created.balance;
      controller.commit();
    }
    if (context.mounted) {
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) =>
            StockPage(controller: controller, account: created, autoAdd: true),
      ));
    }
  }
  return true;
}

/// 删除账户：有记录时让用户选择「仅删账户」或「账户和记录一起删」，
/// 无记录时沿用简单确认。成功删除返回 true。
Future<bool> deleteAccountFlow(
    BuildContext context, AppController controller, Account acc) async {
  final store = controller.store;
  if (store == null) return false;
  final group = store.splitGroupOf(acc.id);
  final groupIds = {for (final a in group) a.id};
  final recordIds = <String>{};
  for (final r in store.records) {
    if (groupIds.contains(r.accountId) ||
        (r.toAccountId != null && groupIds.contains(r.toAccountId))) {
      recordIds.add(r.id);
    }
  }

  var keepRecords = false;
  var withRecords = false;
  // 账户余额：删除后随账户一并移除，弹窗里明确告知，避免净资产"凭空少一笔"。
  final bal = store.accTotalBase(acc);
  final balText = bal.abs() > 0.004
      ? '${symbolOf(acc.currency)}${fmtMoney(bal.abs())}'
      : '';
  if (recordIds.isNotEmpty) {
    final choice = await showOptionDialog<int>(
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
                          title: '仅删除账户',
                          fullWidth: true,
                          solid: true,
                          onTap: () => Navigator.pop(ctx, 0),
                        ),
                        const SizedBox(height: 6),
                        SheetOptionCard(
                          danger: true,
                          title: '账户和账单一起删除',
                          fullWidth: true,
                          solid: true,
                          onTap: () => Navigator.pop(ctx, 1),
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
    if (choice == null) return false;
    keepRecords = choice == 0;
    withRecords = choice == 1;
  } else {
    final groupSize = group.length;
    final base = groupSize > 1
        ? '「${acc.name}」与同组另外 ${groupSize - 1} 个账户（多币种拆分）会一起删除，且不可恢复。'
        : '删除「${acc.name}」后不可恢复。';
    final tip = balText.isNotEmpty ? '$base\n账户余额 $balText 将随账户一并移除。' : base;
    final ok = await appConfirm(context, '删除账户', tip, okText: '删除');
    if (ok != true) return false;
  }

  // 「账户和账单一起删除」不可恢复且会连带删掉流水：加一道随机验证码二次确认，
  // 只有用户输入正确才真正删除；「仅删账户」不触发，保持轻量。
  if (!context.mounted) return false;
  if (withRecords) {
    final verified = await appVerifyCode(
      context,
      message: '即将删除「${acc.name}」及 ${recordIds.length} 笔账单'
          '${balText.isNotEmpty ? '，余额 $balText 将一并移除' : ''}，'
          '删除后不可恢复。请输入验证码确认。',
    );
    if (!verified) return false;
  }

  final err = store.deleteAccount(acc.id,
      keepRecords: keepRecords, withRecords: withRecords);
  if (err != null) {
    if (context.mounted) {
      showAppToast(context, err);
    }
    return false;
  }
  controller.commit();
  if (context.mounted) {
    showAppToast(
        context,
        withRecords
            ? '已删除账户和 ${recordIds.length} 笔记录'
            : keepRecords
                ? '账户已删除，记录已保留'
                : '账户已删除');
  }
  return true;
}
