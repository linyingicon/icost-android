import 'package:flutter/material.dart';

import 'package:youshu_app/shared/theme/app_colors.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/features/benefits/presentation/pages/benefit_pages.dart';
import 'package:youshu_app/features/analytics/presentation/pages/currency_net_worth_page.dart';
import 'package:youshu_app/features/analytics/presentation/pages/financial_health_page.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/features/credit_cards/presentation/pages/credit_manager_page.dart';
import 'package:youshu_app/features/accounts/presentation/pages/hidden_accounts_page.dart';
import 'package:youshu_app/features/analytics/presentation/pages/net_trend_page.dart';
import 'package:youshu_app/features/credit_cards/presentation/widgets/quick_repay.dart';
import 'package:youshu_app/features/assets/presentation/pages/receivable_page.dart';
import 'package:youshu_app/shared/widgets/lists/swipe_actions.dart';
import 'package:youshu_app/shared/widgets/visible_tab.dart';
import 'package:youshu_app/features/assets/presentation/pages/xborder_pnl_page.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

class AssetsPage extends StatefulWidget {
  final AppController controller;
  AssetsPage({super.key, required this.controller});

  @override
  State<AssetsPage> createState() => _AssetsPageState();
}

class _AssetsPageState extends State<AssetsPage>
    with VisibleTabMixin<AssetsPage> {
  /// 折叠的分组名
  final Set<String> _collapsed = {};

  /// 每个账户行的定位 key：新增账户后自动滚动到该行，避免新账户排在
  /// 资金账户列表末尾、需要用户手动下滑才能看到（表现为「添加后显示不出来」）。
  final Map<String, GlobalKey> _accKeys = {};

  /// 刚添加的账户 id：短暂高亮，提示用户新账户的位置
  String? _highlightId;

  @override
  void initState() {
    super.initState();
    // 资产页需自行监听：恢复数据 / 登录 / 清空后要立即刷新账户列表，
    // 不能依赖外层 Shell 的 setState（页面实例可能被复用）。
    widget.controller.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() => refreshIfVisible();

  void _toggle(String key) => setState(() {
        if (_collapsed.contains(key)) {
          _collapsed.remove(key);
        } else {
          _collapsed.add(key);
        }
      });

  /// 账户类型对应的资产页分组 key（用于自动展开被折叠的分组）
  String? _sectionKeyOf(String type) {
    switch (type) {
      case 'credit':
      case 'huabei':
        return 'credit';
      case 'rc':
        return 'points';
      case 'benefit':
        return 'benefit';
      case 'fund':
        return 'cash';
      case 'recharge':
        return 'recharge';
      case 'invest':
      case 'investChart':
      case 'safe':
        return 'invest';
      default:
        return null;
    }
  }

  /// 左上角 +：直接进「选择类型」，选完表单保存后回资产页。
  /// 保存后定位并高亮新账户：资产页账户较多时，新账户会排在所属分组的
  /// 列表末尾，用户不滚动就看不到，误以为没保存成功。
  Future<void> _openCreate() async {
    final before =
        widget.controller.store?.state.accounts.map((a) => a.id).toSet() ??
            <String>{};
    final added = await createAccountFlow(context, widget.controller);
    if (!mounted || !added) return;
    final accounts = widget.controller.store?.state.accounts ?? const [];
    Account? created;
    for (final a in accounts) {
      if (!before.contains(a.id)) {
        created = a;
        break;
      }
    }
    setState(() {
      if (created == null) return;
      final section = _sectionKeyOf(created.type);
      if (section != null) _collapsed.remove(section);
      _highlightId = created.id;
    });
    if (created == null) return;
    final id = created.id;
    final name = created.name;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final ctx = _accKeys[id]?.currentContext;
      if (ctx != null) {
        await Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
          alignment: 0.4,
        );
      }
      if (!mounted) return;
      showAppToast(context, '已添加「$name」');
    });
    Future<void>.delayed(const Duration(milliseconds: 1800), () {
      if (mounted && _highlightId == id) setState(() => _highlightId = null);
    });
  }

  /// 点账户行：直接进该账户详情（不再先跳账户管理）
  Future<void> _openDetail(Account a) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) =>
          AccountDetailPage(controller: widget.controller, account: a),
    ));
    if (mounted) setState(() {});
  }

  /// 左滑操作：编辑账户（对齐 Web accActionRow 的编辑）
  Future<void> _editAccount(Account a) async {
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => AccountFormSheet(
            controller: widget.controller, account: a, fullPage: true),
      ),
    );
    if (result == null || !mounted) return;
    if (result['delete'] == true) {
      _deleteAccount(a);
      return;
    }
    widget.controller.store?.updateAccount(a.id, result);
    widget.controller.commit();
    setState(() {});
  }

  /// 左滑操作：隐藏 / 取消隐藏账户（对齐 Web confirmHideAccount）
  Future<void> _toggleHide(Account a) async {
    if (!a.hidden) {
      final ok = await askConfirm(
        context,
        '隐藏账户',
        '隐藏后「${a.name}」不会显示在资产列表，也不计入净资产。\n可在净资产旁的「已隐藏 N 个账户」进入查看和恢复。',
        okText: '隐藏',
      );
      if (ok != true) return;
    }
    widget.controller.store?.setAccountHidden(a.id, !a.hidden);
    widget.controller.commit();
    setState(() {});
    if (mounted) {
      showAppToast(context, a.hidden ? '已取消隐藏' : '已隐藏 · 可在净资产旁查看');
    }
  }

  /// 左滑操作：删除账户（有记录时先让用户选择保留还是一起删除）
  Future<void> _deleteAccount(Account a) async {
    final ok = await deleteAccountFlow(context, widget.controller, a);
    if (ok && mounted) setState(() {});
  }

  /// 信用卡左滑快速还款：内地卡用内地储蓄卡，香港卡用香港同币种储蓄卡
  Future<void> _quickRepay(Account a) async {
    final ok = await showQuickRepay(context, widget.controller, a);
    if (ok && mounted) setState(() {});
  }

  /// 账户行左滑按钮（对齐 Web accActionRow：编辑 / 隐藏 / 删除）
  List<SwipeAct> _accountSwipeActions(Account a) => [
        if (a.type == 'credit')
          SwipeAct(
            label: '还款',
            icon: Icons.payments_outlined,
            color: pal.green,
            onTap: () => _quickRepay(a),
          ),
        SwipeAct(
          label: '编辑',
          icon: Icons.edit_outlined,
          color: pal.tint,
          onTap: () => _editAccount(a),
        ),
        SwipeAct(
          label: a.hidden ? '取消隐藏' : '隐藏',
          icon: a.hidden
              ? Icons.visibility_outlined
              : Icons.visibility_off_outlined,
          color: pal.orange,
          onTap: () => _toggleHide(a),
        ),
        SwipeAct(
          label: '删除',
          icon: Icons.delete_outline,
          color: pal.red,
          onTap: () => _deleteAccount(a),
        ),
      ];

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return SizedBox.shrink();
    final symbol = symbolOf(store.baseCurrency());
    final allAccounts = store.state.accounts;
    // 归属到账本：非空时账户只在该账本显示；隐藏账户仍排除。
    // 账本标记失效（恢复旧数据、账本已删除）时按「全部账本」处理，
    // 与记账选择器共用 Store.accountInLedger，避免两边口径不一致。
    final curLedger = store.state.ledger;
    // 顶部总额必须与下面列出的账户同口径，否则多账本用户会看到
    // 「总资产 1000、列表只加起来 100」。
    final totals = store.accountTotals(ledger: curLedger);
    final accounts = allAccounts
        .where((a) => !a.hidden && store.accountInLedger(a, curLedger))
        .toList();
    // 分别统计「主动隐藏」与「属于其他账本」的账户：
    // 两者都不会出现在当前列表，但恢复方式不同，不能混成一个数字。
    final hiddenCount =
        allAccounts.where((a) => a.hidden && !a.archived).length;
    final archivedCount = allAccounts.where((a) => a.archived).length;
    final otherLedgerCount =
        allAccounts.length - accounts.length - hiddenCount - archivedCount;

    // 五个类别各自独立成组：资金 / 信用 / 充值 / 理财 / 积分，
    // 与「选择账户类型」里的五个大类一一对应，新增账户不会再被并进别的类别。
    final cash = accounts.where((a) => a.type == 'fund').toList();
    final recharge = accounts.where((a) => a.type == 'recharge').toList();
    final invest = accounts
        .where((a) =>
            a.type == 'invest' || a.type == 'investChart' || a.type == 'safe')
        .toList();
    final credits = accounts
        .where((a) => a.type == 'credit' || a.type == 'huabei')
        .toList();
    final points = accounts.where((a) => a.type == 'rc').toList();
    // 兜底：恢复的旧数据里可能出现当前版本不认识的账户类型，
    // 不能因为分组没匹配上就整张卡消失，统一并入「资金账户」。
    const knownTypes = {
      'fund',
      'recharge',
      'invest',
      'investChart',
      'safe',
      'credit',
      'huabei',
      'rc',
      'receivable',
      'payable',
      'benefit',
    };
    for (final a in accounts) {
      if (!knownTypes.contains(a.type) && !cash.contains(a)) cash.add(a);
    }

    // 授信额度汇总
    final usages = store.creditUtilizations();
    double creditLimit = 0;
    double creditUsed = 0;
    for (final u in usages) {
      creditLimit += u.limit;
      creditUsed += u.used;
    }

    return Material(
      color: pal.bg,
      child: SafeArea(
        bottom: false,
        // 用 SingleChildScrollView 一次性构建全部账户行：账户数量不大，
        // 但新增账户后需要立即 ensureVisible 定位到新行，ListView 懒加载时
        // 屏幕外的行没有 context，会定位失败。
        child: TabLargeTitlePage(
          title: '资产',
          collapseAt: 64,
          header: Padding(
            padding: const EdgeInsets.only(left: 16, right: 16),
            child: Padding(
              padding: EdgeInsets.fromLTRB(4, 10, 4, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      // 主操作放左上，与页面大标题左对齐
                      KeyedSubtree(
                        key: const Key('assets-add'),
                        child: tabAction(Icons.add, _openCreate, size: 22),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(tr('资产'),
                      style: TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.5,
                          color: pal.label)),
                ],
              ),
            ),
          ),
          children: [
            // 净资产主卡（对齐 Web .asset-hero）
            GestureDetector(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                    builder: (_) =>
                        NetTrendPage(controller: widget.controller)),
              ),
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.fromLTRB(20, 18, 20, 20),
                decoration: BoxDecoration(
                  color: pal.brightness == Brightness.dark ? null : pal.surface,
                  gradient: pal.brightness == Brightness.dark
                      ? LinearGradient(
                          colors: [pal.surfaceAlt, pal.surface],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        )
                      : null,
                  borderRadius: BorderRadius.circular(kRadiusCard),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(tr('净资产'),
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: pal.secondary)),
                        if (hiddenCount > 0) ...[
                          const SizedBox(width: 8),
                          GestureDetector(
                            key: const Key('hidden-accounts-entry'),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => HiddenAccountsPage(
                                    controller: widget.controller),
                              ),
                            ),
                            behavior: HitTestBehavior.opaque,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                  color: pal.surfaceAlt,
                                  borderRadius: BorderRadius.circular(8)),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.visibility_off_outlined,
                                      size: 11, color: pal.secondary),
                                  const SizedBox(width: 3),
                                  Text('已隐藏 $hiddenCount 个账户',
                                      style: TextStyle(
                                          fontSize: 10, color: pal.secondary)),
                                  const SizedBox(width: 2),
                                  Icon(Icons.chevron_right,
                                      size: 11, color: pal.tertiary),
                                ],
                              ),
                            ),
                          ),
                        ],
                        const Spacer(),
                        GestureDetector(
                          onTap: () {
                            store.state.raw['hideAmounts'] =
                                !store.state.hideAmounts;
                            widget.controller.commit();
                          },
                          child: Icon(
                              store.state.hideAmounts
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 18,
                              color: pal.secondary),
                        ),
                      ],
                    ),
                    SizedBox(height: 6),
                    Text(
                        store.state.hideAmounts
                            ? '****'
                            : '$symbol${fmtMoney(totals.net)}',
                        style: TextStyle(
                            fontSize: 36,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -1,
                            color: pal.label)),
                    SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                            child: _mini(
                                '总资产',
                                store.state.hideAmounts
                                    ? '****'
                                    : '$symbol${fmtMoney(totals.assets)}',
                                pal.label)),
                        SizedBox(width: 20),
                        Expanded(
                            child: _mini(
                                '总负债',
                                store.state.hideAmounts
                                    ? '****'
                                    : '$symbol${fmtMoney(totals.debts)}',
                                pal.red)),
                      ],
                    ),
                    // 授信额度行
                    if (creditLimit > 0) ...[
                      SizedBox(height: 14),
                      // 授信额度块点击进入「信用卡管家」
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () =>
                            Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) =>
                              CreditManagerPage(controller: widget.controller),
                        )),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                          decoration: BoxDecoration(
                              color: pal.surface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                  color: pal.separator.withValues(alpha: 0.7),
                                  width: 0.5)),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(tr('授信额度'),
                                      style: TextStyle(
                                          fontSize: 11, color: pal.secondary)),
                                  const Spacer(),
                                  Text(
                                      '已用 ${(creditUsed / creditLimit * 100).round()}%',
                                      style: TextStyle(
                                          fontSize: 11,
                                          color: creditUsed / creditLimit >= 0.8
                                              ? pal.red
                                              : pal.secondary)),
                                  Icon(Icons.chevron_right,
                                      key: const ValueKey('arrow-credit'),
                                      size: 15,
                                      color: pal.tertiary),
                                ],
                              ),
                              const SizedBox(height: 6),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(3),
                                child: LinearProgressIndicator(
                                  value: (creditUsed / creditLimit)
                                      .clamp(0.0, 1.0),
                                  minHeight: 4,
                                  backgroundColor: pal.bg,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    creditUsed / creditLimit >= 0.8
                                        ? pal.red
                                        : pal.posGreen,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                store.state.hideAmounts
                                    ? '已用 **** / ****'
                                    : '已用 $symbol${fmtMoney(creditUsed)} / $symbol${fmtMoney(creditLimit)}',
                                style: TextStyle(
                                    fontSize: 10, color: pal.tertiary),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    _healthRow(store),
                    _xborderPnlRow(store),
                    _currencyNetWorthRow(store),
                  ],
                ),
              ),
            ),
            // 应收 / 应付并排卡
            _receivableCards(store, symbol),
            // 当前账本一个账户都看不到时给出明确去处，
            // 避免「记账里能选到、资产里却没有」的困惑。
            if (accounts.isEmpty)
              _emptyAccountsHint(hiddenCount, otherLedgerCount),
            if (archivedCount > 0)
              TextButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => HiddenAccountsPage(
                      controller: widget.controller, archived: true),
                )),
                icon: const Icon(Icons.archive_outlined),
                label: Text('已归档账户 · $archivedCount'),
              ),
            if (cash.isNotEmpty)
              _section('资金账户', [
                for (var i = 0; i < cash.length; i++)
                  _accRow(store, cash[i], showTopDivider: i > 0),
              ],
                  key: 'cash',
                  total:
                      cash.fold<double>(0, (s, a) => s + store.accTotalBase(a)),
                  symbol: symbol),
            if (credits.isNotEmpty)
              _section('信用账户', [
                for (var i = 0; i < credits.length; i++)
                  _creditRow(store, credits[i], showTopDivider: i > 0),
              ],
                  key: 'credit',
                  total: credits.fold<double>(
                      0, (s, a) => s + store.accTotalBase(a)),
                  symbol: symbol,
                  isDebt: true),
            if (recharge.isNotEmpty)
              _section('充值账户', [
                for (var i = 0; i < recharge.length; i++)
                  _accRow(store, recharge[i], showTopDivider: i > 0),
              ],
                  key: 'recharge',
                  total: recharge.fold<double>(
                      0, (s, a) => s + store.accTotalBase(a)),
                  symbol: symbol),
            if (invest.isNotEmpty)
              _section('理财账户', [
                for (var i = 0; i < invest.length; i++)
                  _accRow(store, invest[i], showTopDivider: i > 0),
              ],
                  key: 'invest',
                  total: invest.fold<double>(
                      0, (s, a) => s + store.accTotalBase(a)),
                  symbol: symbol),
            if (points.isNotEmpty)
              _section('积分账户', [
                for (var i = 0; i < points.length; i++)
                  _accRow(store, points[i],
                      muted: true, showTopDivider: i > 0),
              ],
                  key: 'points',
                  total: points.fold<double>(
                      0, (s, a) => s + store.accTotalBase(a)),
                  points: true),
            // 权益账户：每个券包一行，余额为该包累计净赚（卖券 − 自付）
            _benefitSection(store, accounts),
          ],
        ),
      ),
    );
  }

  /// 权益账户分组：
  /// - 普通权益账户（type='benefit'）：与其他账户一样走标准表单创建，
  ///   但没有卡号 / 额度等银行卡专属字段；点击进账户详情、可左滑编辑。
  /// - 券包：一个权益账户可挂多个券包，资产页每个券包只显示名称，
  ///   金额 / 使用进度统一进详情页看，避免多个券包各自算账对不上账户余额。
  /// 没有任何券包 / 权益账户时不显示整组；「管理 / 添加券包」入口已移到
  /// 权益账户详情页内，资产页不再露出孤立按钮。
  Widget _benefitSection(Store store, List<Account> visibleAccounts) {
    // 与其他分组一样遵循隐藏状态与当前账本筛选。
    final manual = visibleAccounts.where((a) => a.type == 'benefit').toList();
    final pkgs = store.benefitPackages;
    final hasAnyBenefitAccount =
        store.state.accounts.any((a) => a.type == 'benefit');
    // 仅为没有权益账户的旧数据保留入口，不泄露已隐藏或其他账本的账户。
    if (manual.isEmpty && (pkgs.isEmpty || hasAnyBenefitAccount))
      return const SizedBox.shrink();
    // 每个权益账户挂的券包：优先按 linkedAccountId；旧数据完全没有关联时，全部归到第一个账户。
    final anyLinked =
        pkgs.any((p) => manual.any((a) => a.id == p.linkedAccountId));
    List<BenefitPkg> pkgsOf(Account a) {
      final linked = pkgs.where((p) => p.linkedAccountId == a.id).toList();
      if (linked.isNotEmpty) return linked;
      if (!anyLinked && manual.isNotEmpty && a == manual.first) return pkgs;
      return const <BenefitPkg>[];
    }

    // 资产页不再显示账户余额，改为显示权益成本（该账户下所有券包剩余成本之和）。
    final benefitPkgs =
        manual.isNotEmpty ? manual.expand(pkgsOf).toList() : pkgs;
    final remainingCost = store.benefitRemainingCostOf(benefitPkgs);
    final rows = <Widget>[
      for (final a in manual)
        _accRow(store, a,
            amountOverride: store.benefitRemainingCostOf(pkgsOf(a)),
            subOverride: '权益成本 · 共 ${pkgsOf(a).length} 个券包'),
      // 旧数据若尚无权益账户，保留券包入口以免无法访问；已有账户时只显示账户。
      if (manual.isEmpty)
        for (final p in pkgs) _benefitRow(store, p),
      _benefitOrdersRow(store),
    ];
    return _section('权益账户', rows,
        key: 'benefit',
        // 没有手动权益账户时不显示合计（券包金额只在详情里看）
        total: manual.isNotEmpty ? remainingCost.toDouble() : null,
        symbol: '¥');
  }

  /// 代充进度入口：只显示尚未完成的代充单；全部完成时本行不展示，
  /// 已完成记录仍可在「代充进度」详情页（及权益页入口）查看。
  Widget _benefitOrdersRow(Store store) {
    final pending = store.benefitSaleOrders
        .where((o) => !store.isBenefitSaleOrderDone(o.id))
        .length;
    if (pending <= 0) return const SizedBox.shrink();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => BenefitSaleOrdersPage(controller: widget.controller),
      )),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Icon(Icons.pending_actions_outlined, size: 22, color: pal.tint),
            const SizedBox(width: 10),
            Expanded(
              child: Text(tr('代充进度'),
                  style: TextStyle(fontSize: 14, color: pal.label)),
            ),
            Text('$pending 单进行中',
                style: TextStyle(fontSize: 12, color: pal.orange)),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, size: 16, color: pal.tertiary),
          ],
        ),
      ),
    );
  }

  Widget _benefitRow(Store store, BenefitPkg p) {
    // 资产页只显示券包名称；金额与使用进度进详情页查看
    return GestureDetector(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) =>
            BenefitDetailPage(controller: widget.controller, pkgId: p.id),
      )),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            icoGlyph(p.icon, size: 30),
            const SizedBox(width: 10),
            Expanded(
              child: Text(p.shortName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: pal.label)),
            ),
            Icon(Icons.chevron_right, size: 16, color: pal.tertiary),
          ],
        ),
      ),
    );
  }

  /// 当前账本没有可见账户时的引导卡：
  /// 优先提示隐藏账户并提供恢复入口，避免「记账能选到、资产里却看不到」。
  Widget _emptyAccountsHint(int hidden, int otherLedger) {
    final hasHidden = hidden > 0;
    final String title;
    final String desc;
    final String action;
    if (hasHidden) {
      title = '账户被隐藏了';
      desc = '你有 $hidden 个账户处于隐藏状态，恢复后就会重新出现在资产页。';
      action = '查看隐藏账户';
    } else if (otherLedger > 0) {
      title = '当前账本还没有账户';
      desc = '其他账本里还有 $otherLedger 个账户，切换到对应账本后即可查看。';
      action = '切换账本';
    } else {
      title = '还没有账户';
      desc = '点左上角 + 添加第一个账户，开始记录资产。';
      action = '添加账户';
    }
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
          color: pal.surface, borderRadius: BorderRadius.circular(kRadiusCard)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w600, color: pal.label)),
          const SizedBox(height: 6),
          Text(desc,
              style:
                  TextStyle(fontSize: 12, color: pal.secondary, height: 1.5)),
          const SizedBox(height: 12),
          secondaryButton(action, () {
            if (hasHidden) {
              Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) =>
                      HiddenAccountsPage(controller: widget.controller)));
            } else if (otherLedger > 0) {
              showAppToast(context, '请在账单页左上角切换账本');
            } else {
              _openCreate();
            }
          }),
        ],
      ),
    );
  }

  Widget _mini(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11, color: pal.secondary)),
        SizedBox(height: 2),
        Text(value,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 15, fontWeight: FontWeight.w600, color: color)),
      ],
    );
  }

  Widget _section(String title, List<Widget> rows,
      {required String key,
      double? total,
      String? symbol,
      bool isDebt = false,
      bool points = false}) {
    final collapsed = _collapsed.contains(key);
    // 分组标题右侧显示该类目所有账户金额合计（对齐「单个类目加起来所有金额」）。
    // 信用卡为负债，accTotalBase 为负，取绝对值展示为待还合计。
    final hide = widget.controller.store?.state.hideAmounts ?? false;
    final amount = total ?? 0.0;
    final totalText = hide
        ? '****'
        // 积分没有货币概念，只显示积分数
        : points
            ? '${fmtMoney(amount.abs(), decimals: 0)} 分'
            // 只有真负数（欠款）才带负号；信用分组净溢缴（amount>0）按正向资产展示
            : '${amount < -0.005 ? '-' : ''}${symbol ?? ''}${fmtMoney(amount.abs())}';
    return Container(
      margin: EdgeInsets.only(top: 16),
      decoration: BoxDecoration(
          color: pal.surface, borderRadius: BorderRadius.circular(kRadiusCard)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => _toggle(key),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 10),
              child: Row(
                children: [
                  Text(title,
                      style: TextStyle(fontSize: 13, color: pal.secondary)),
                  const Spacer(),
                  if (total != null)
                    Text(totalText,
                        style: TextStyle(
                          // 与账户行余额字号保持一致，避免分组合计看起来更小一档
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color:
                              isDebt && amount < -0.005 ? pal.red : pal.label,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        )),
                  const SizedBox(width: 6),
                  Icon(
                      collapsed
                          ? Icons.keyboard_arrow_down
                          : Icons.keyboard_arrow_up,
                      size: 16,
                      color: pal.tertiary),
                ],
              ),
            ),
          ),
          if (!collapsed)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(children: rows),
            ),
        ],
      ),
    );
  }

  /// 资产行左下角的类型文案（储蓄卡 / 信用卡 / 其他等）
  String _assetTypeLabel(String type) {
    switch (type) {
      case 'credit':
      case 'huabei':
        return '信用卡';
      case 'fund':
        return '储蓄卡';
      case 'recharge':
        return '充值账户';
      case 'invest':
      case 'investChart':
      case 'safe':
        return '理财账户';
      case 'rc':
        return '积分';
      case 'benefit':
        return '权益账户';
      case 'receivable':
        return '应收';
      case 'payable':
        return '应付';
      default:
        return '其他';
    }
  }

  /// 账户展示名末尾的 4 位尾号（兼容全角/半角括号），如「信用卡 (3748)」。
  static final RegExp _cardTail4 = RegExp(r'[（(]\s*(\d{4})\s*[）)]$');

  /// 把账户名拆成「主体 + 尾号」：既兼容模型自动追加的 cardSuffix，
  /// 也兼容用户直接把尾号写进名称的情况。资产页标题只留主体名，
  /// 尾号由 [_accountSubText] 放进副标题，避免名称行出现额外标签。
  (String, String) _splitAccountName(Account a) {
    final suffix = a.cardSuffix;
    if (suffix.isNotEmpty) {
      final digits = _cardTail4.firstMatch(suffix)?.group(1);
      return (a.displayNameBase.trim(), digits ?? '');
    }
    final m = _cardTail4.firstMatch(a.displayName);
    if (m != null) {
      return (a.displayName.substring(0, m.start).trim(), m.group(1) ?? '');
    }
    return (a.displayName, '');
  }

  /// 各分组账户行共用的标题：只显示单行主体名，尾号放到副标题里，
  /// 避免账户名右侧出现多余的灰底小标签。
  Widget _accountNameLine(Account a) {
    final (base, _) = _splitAccountName(a);
    return Text(
      base,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
          fontSize: 14, fontWeight: FontWeight.w500, color: pal.label),
    );
  }

  /// 副标题前缀带上 4 位尾号（如「尾号 2862 · 本期应还 …」），
  /// 无尾号时原样返回。
  String _accountSubText(Account a, String sub) {
    final (_, tail) = _splitAccountName(a);
    return tail.isEmpty ? sub : '尾号 $tail · $sub';
  }

  Widget _accRow(Store store, Account a,
      {bool muted = false,
      num? amountOverride,
      String? subOverride,
      bool showTopDivider = false}) {
    final base = store.baseCurrency();
    // dueDate 在数据里可能是空串（非应收/应付账户），空串要按“没有到期日”处理，
    // 否则副标题会多出一个孤零零的「到期」。
    final dueRaw = a.dueDate;
    final due = (dueRaw == null || dueRaw.isEmpty) ? null : dueRaw;
    final overdue = due != null && due.compareTo(todayDateKey()) < 0;
    final key = _accKeys.putIfAbsent(a.id, () => GlobalKey());
    final highlight = a.id == _highlightId;
    final balanceBase = store.accTotalBase(a);
    return Container(
      key: key,
      decoration: showTopDivider
          ? BoxDecoration(
              border: Border(top: BorderSide(color: pal.separator, width: 0.5)))
          : null,
      child: SwipeActions(
        onTap: () => _openDetail(a),
        actions: _accountSwipeActions(a),
        backgroundColor: highlight
            ? Color.alphaBlend(pal.tint.withValues(alpha: 0.12), pal.surface)
            : pal.surface,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            children: [
              accountTypeIcon(a.type, a.icon, size: 34, glyphSize: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _accountNameLine(a),
                    const SizedBox(height: 2),
                    Text(
                      _accountSubText(
                        a,
                        subOverride ??
                            (due != null
                                ? '${_assetTypeLabel(a.type)} · 到期 $due'
                                : _assetTypeLabel(a.type)),
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 10.5,
                          color: overdue ? pal.red : pal.secondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                flex: 0,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      store.state.hideAmounts
                          ? '****'
                          : (amountOverride != null
                              // 权益账户显示权益成本（券包剩余成本之和），始终为本币 ¥。
                              ? '¥${fmtMoney(amountOverride)}'
                              : (a.type == 'rc'
                                  ? '${fmtMoney(a.balance, decimals: 0)} 分'
                                  // 账户行按账户自身币种展示（与账户详情一致），
                                  // 不再把折成本币的数值套上外币符号。
                                  : '${symbolOf(a.currency)}${fmtMoney(store.accTotalIn(a))}')),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: muted ||
                                amountOverride != null ||
                                balanceBase.abs() < 0.005
                            ? pal.secondary
                            : (balanceBase < 0 ? pal.red : pal.label),
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    // 外币账户额外标注折合本币金额，方便和净资产/分组合计对照
                    // 权益账户显示的是权益成本（本币），不再标注账户余额折合。
                    if (amountOverride == null &&
                        !store.state.hideAmounts &&
                        a.type != 'rc' &&
                        a.currency.isNotEmpty &&
                        a.currency != base)
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Text(
                          '≈ ${symbolOf(base)}${fmtMoney(store.accTotalBase(a))}',
                          style: TextStyle(
                            fontSize: 10,
                            color: pal.tertiary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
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

  Widget _creditRow(Store store, Account a, {bool showTopDivider = false}) {
    final usage = store
        .creditUtilizations()
        .where((u) => u.account.id == a.id)
        .firstOrNull;
    final used = usage?.used ?? -store.accTotalBase(a);
    final total = usage?.limit ?? 0;
    final symbol = symbolOf(store.baseCurrency());
    final pctText = (usage == null || usage.limit == 0)
        ? ''
        : '已用 ${(usage.used / usage.limit * 100).round()}%';
    final dueHint = creditDueHint(a.dueDay.toInt());
    // 资产页列表行空间有限：精简账单/还款文案，让「尾号 · 应还 · 还款日」单行显示。
    final compactDue = dueHint == '今天还款'
        ? '今天'
        : dueHint.replaceFirstMapped(RegExp(r'(\d+) 天后还款'), (m) => '${m[1]}天');
    final st = store.creditStatement(a);
    String subText;
    if (st != null) {
      final stSym = symbolOf(st.currency);
      if (st.amount > 0) {
        subText = '应还 $stSym${fmtMoney(st.amount)}'
            '${compactDue.isNotEmpty ? ' · $compactDue' : ''}'
            '${st.unbilled > 0 ? ' · 未出 $stSym${fmtMoney(st.unbilled)}' : ''}';
      } else if (st.unbilled > 0) {
        // 已还清但有未出账消费：右侧 ¥0.00 已表达还清，副标题优先完整显示未出账金额。
        subText = '未出账 $stSym${fmtMoney(st.unbilled)}';
      } else {
        subText = '已还清';
      }
    } else if (compactDue.isNotEmpty) {
      subText = compactDue;
    } else if (total > 0) {
      subText =
          '${usage!.multi ? '共用额度' : '额度'} $symbol${fmtMoney(total)}${pctText.isEmpty ? '' : ' · $pctText'}';
    } else {
      subText = '未设置账单日';
    }
    subText = _accountSubText(a, subText);
    final avail = (usage?.available ?? 0).toDouble();
    final ratio = total > 0 ? (used / total).clamp(0.0, 1.0) : 0.0;
    final barColor =
        ratio > 0.8 ? pal.red : (ratio > 0.6 ? pal.orange : pal.posGreen);
    final pctColor = ratio > 0.8
        ? pal.red
        : (ratio > 0.6 ? pal.orange : pal.secondary);
    final key = _accKeys.putIfAbsent(a.id, () => GlobalKey());
    final highlight = a.id == _highlightId;
    // used = -余额：欠款为正、溢缴款为负。溢缴款按正向资产展示；
    // 零欠款不再显示成红色 -¥0.00，改用中性灰 ¥0.00。
    final amountText = used < -0.005
        ? '溢缴 $symbol${fmtMoney(used.abs())}'
        : (used.abs() < 0.005
            ? '$symbol${fmtMoney(0)}'
            : '-$symbol${fmtMoney(used)}');
    final amountColor = used < -0.005
        ? pal.green
        : (used.abs() < 0.005 ? pal.secondary : pal.red);
    return Container(
      key: key,
      decoration: showTopDivider
          ? BoxDecoration(
              border: Border(top: BorderSide(color: pal.separator, width: 0.5)))
          : null,
      child: SwipeActions(
        onTap: () => _openDetail(a),
        actions: _accountSwipeActions(a),
        backgroundColor: highlight
            ? Color.alphaBlend(pal.tint.withValues(alpha: 0.12), pal.surface)
            : pal.surface,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              accountTypeIcon(a.type, a.icon, size: 34, glyphSize: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _accountNameLine(a),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            subText,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style:
                                TextStyle(fontSize: 10.5, color: pal.secondary),
                          ),
                        ),
                        // 短进度条并入副标题同一排，行高由 3 行减为 2 行；
                        // 副标题保留最多两行，避免窄屏下尾号/应还/未出账被截断。
                        if (total > 0) ...[
                          const SizedBox(width: 5),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: SizedBox(
                              width: 26,
                              height: 3,
                              child: LinearProgressIndicator(
                                value: ratio,
                                minHeight: 3,
                                backgroundColor: pal.bg,
                                valueColor:
                                    AlwaysStoppedAnimation<Color>(barColor),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    store.state.hideAmounts ? '****' : amountText,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: amountColor,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    store.state.hideAmounts
                        ? '****'
                        : '可用 $symbol${fmtMoney(avail < 0 ? 0 : avail)}',
                    style: TextStyle(
                      fontSize: 10,
                      color: pal.tertiary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (total > 0) ...[
                    const SizedBox(height: 7),
                    Text(
                      '已用 ${(ratio * 100).round()}%',
                      style: TextStyle(
                        fontSize: 10,
                        color: pctColor,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 应收 / 应付并排卡（对齐 Web .ar-pair）
  Widget _receivableCards(Store store, String symbol) {
    final recvAccs = store.state.accounts
        .where((a) => !a.hidden && a.type == 'receivable')
        .toList();
    final payAccs = store.state.accounts
        .where((a) => !a.hidden && a.type == 'payable')
        .toList();
    if (recvAccs.isEmpty && payAccs.isEmpty) return const SizedBox.shrink();
    // 只有还有未收 / 未付金额的账户才计入「待收 / 待付」笔数：
    // AA 账单收齐后应收账户余额归零，但账户仍在，不能继续显示「1 笔待收」。
    final recvPending = recvAccs
        .where((a) =>
            !store.aaReceivableDone(a) && store.accTotalBase(a).abs() > 0.005)
        .toList();
    final payPending =
        payAccs.where((a) => store.accTotalBase(a).abs() > 0.005).toList();
    double sumOf(List<Account> list) =>
        list.fold<double>(0.0, (s, a) => s + store.accTotalBase(a));
    int overdueOf(List<Account> list) => list.where((a) {
          final due = a.dueDate;
          return due != null &&
              due.isNotEmpty &&
              due.compareTo(todayDateKey()) < 0;
        }).length;

    return Row(
      children: [
        Expanded(
            child: _arCard(
                Icons.call_received,
                '应收',
                sumOf(recvPending),
                recvPending.length,
                overdueOf(recvPending),
                pal.green,
                symbol,
                store,
                'receivable')),
        const SizedBox(width: 10),
        Expanded(
            child: _arCard(
                Icons.call_made,
                '应付',
                sumOf(payPending),
                payPending.length,
                overdueOf(payPending),
                pal.red,
                symbol,
                store,
                'payable')),
      ],
    );
  }

  Widget _arCard(IconData icon, String label, double amount, int count,
      int overdue, Color color, String symbol, Store store, String type) {
    return GestureDetector(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              ReceivablePage(controller: widget.controller, type: type),
        ),
      ),
      behavior: HitTestBehavior.opaque,
      child: Container(
        margin: const EdgeInsets.only(top: 16),
        padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
        decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: BorderRadius.circular(kRadiusCard)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 5),
                Text(label,
                    style: TextStyle(fontSize: 12, color: pal.secondary)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              store.state.hideAmounts
                  ? '****'
                  : '$symbol${fmtMoney(amount.abs())}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w700, color: color),
            ),
            const SizedBox(height: 4),
            Text(
              count == 0
                  ? '暂无'
                  : '$count 笔${label == '应收' ? '待收' : '待付'}${overdue > 0 ? ' · $overdue 笔逾期' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 10, color: overdue > 0 ? pal.red : pal.tertiary),
            ),
          ],
        ),
      ),
    );
  }

  /// 财务健康入口：收进净资产卡内的一行，不再单独占一张卡
  Widget _healthRow(Store store) {
    final h = computeHealth(store);
    final score = h['score'] as int?;
    final tone = score == null
        ? pal.secondary
        : (score >= 80
            ? pal.green
            : score >= 65
                ? pal.tint
                : score >= 50
                    ? pal.orange
                    : pal.red);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => FinancialHealthPage(store: store, health: h))),
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.fromLTRB(10, 9, 6, 9),
        decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                color: pal.separator.withValues(alpha: 0.7), width: 0.5)),
        child: Row(
          children: [
            Icon(Icons.insights_outlined, size: 14, color: pal.tint),
            const SizedBox(width: 6),
            // Expanded 独占左侧剩余空间，把右侧数值与箭头顶到行末，四行箭头同列对齐
            Expanded(
              child: Text(tr('财务健康 · 资产配置'),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: pal.secondary)),
            ),
            const SizedBox(width: 6),
            if (score != null) ...[
              SizedBox(
                width: 72,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: (score / 100).clamp(0.0, 1.0),
                    minHeight: 4,
                    backgroundColor: pal.bg,
                    valueColor: AlwaysStoppedAnimation<Color>(tone),
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Text(score == null ? '未评分' : '$score 分',
                style: TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w600, color: tone)),
            Icon(Icons.chevron_right,
                key: const ValueKey('arrow-health'),
                size: 15,
                color: pal.tertiary),
          ],
        ),
      ),
    );
  }

  /// 换汇盈亏总账入口：汇总所有港币往返的人民币损益。
  Widget _xborderPnlRow(Store store) {
    final ledger = store.crossBorderPnlLedger();
    final tone = ledger.isEmpty
        ? pal.secondary
        : (ledger.diff > 0
            ? pal.red
            : ledger.diff < 0
                ? pal.green
                : pal.secondary);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => XborderPnlPage(controller: widget.controller))),
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(10, 9, 6, 9),
        decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                color: pal.separator.withValues(alpha: 0.7), width: 0.5)),
        child: Row(
          children: [
            Icon(Icons.currency_exchange, size: 14, color: pal.tint),
            const SizedBox(width: 6),
            Expanded(
              child: Text(tr('换汇盈亏总账'),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: pal.secondary)),
            ),
            const SizedBox(width: 6),
            if (!ledger.isEmpty)
              Text(
                  ledger.diff >= 0
                      ? '+${fmtMoney(ledger.diff)}'
                      : fmtMoney(ledger.diff),
                  style: TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600, color: tone)),
            if (ledger.isEmpty)
              Text(tr('暂无回程'),
                  style: TextStyle(fontSize: 11.5, color: pal.tertiary)),
            Icon(Icons.chevron_right,
                key: const ValueKey('arrow-xborder'),
                size: 15,
                color: pal.tertiary),
          ],
        ),
      ),
    );
  }

  /// 多币种净资产总览入口：按币种聚合账户余额并折合本位币。
  Widget _currencyNetWorthRow(Store store) {
    final positions = store.currencyNetWorth();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => CurrencyNetWorthPage(controller: widget.controller))),
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(10, 9, 6, 9),
        decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                color: pal.separator.withValues(alpha: 0.7), width: 0.5)),
        child: Row(children: [
          Icon(Icons.public_outlined, size: 14, color: pal.tint),
          const SizedBox(width: 6),
          Expanded(
            child: Text(tr('多币种净资产'),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: pal.secondary)),
          ),
          const SizedBox(width: 6),
          Text('${positions.length} 个币种',
              style: TextStyle(fontSize: 11.5, color: pal.tertiary)),
          Icon(Icons.chevron_right,
              key: const ValueKey('arrow-currency'),
              size: 15,
              color: pal.tertiary),
        ]),
      ),
    );
  }
}

/// P2 C10：健康分唯一口径——统一委托给 Store.healthScore()，
/// 资产页与财务健康页（含深链）共用同一实现，不再各自计算导致分数不一致。
Map<String, dynamic> computeHealth(Store store) {
  final h = store.healthScore();
  return {
    'score': h.score,
    'grade': h.grade,
    'items': [
      for (final it in h.items)
        {'k': it.k, 'v': it.v, 's': it.score, 'note': it.note}
    ],
    'validMonths': h.validMonths,
    'advice': h.advice,
  };
}
