import 'package:flutter/material.dart';

import 'package:youshu_app/shared/theme/app_colors.dart';

import 'package:youshu_app/shared/widgets/common.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/budgets/presentation/pages/budget_page.dart';
import 'package:youshu_app/features/categories/presentation/pages/categories_page.dart';
import 'package:youshu_app/features/analytics/presentation/pages/chart_manage_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/currency_page.dart';
import 'package:youshu_app/features/ledgers/presentation/pages/ledgers_page.dart';
import 'package:youshu_app/features/records/presentation/pages/tags_page.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/features/records/presentation/pages/template_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/about_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/appearance_page.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/backup_sync_page.dart';
import 'package:youshu_app/features/automation/presentation/pages/recurring_page.dart';
import 'package:youshu_app/features/automation/presentation/pages/rule_editor_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/password_page.dart';
import 'package:youshu_app/features/accounts/presentation/pages/account_page.dart';
import 'package:youshu_app/features/reminders/presentation/pages/reminder_page.dart';
import 'package:youshu_app/features/assets/presentation/pages/saving_setting_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/system_page.dart';
import 'package:youshu_app/features/finance_center/presentation/finance_feature_registry.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/finance_center_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/feature_display_page.dart';
import 'package:youshu_app/shared/widgets/visible_tab.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 「我的」：个人资料 + 分组设置入口，与 Web 版信息架构对齐
class ProfilePage extends StatefulWidget {
  final AppController controller;

  /// 从头像 push 进来时为 true：左上角给返回按钮，否则用户只能靠手势退出
  final bool showBack;
  ProfilePage({super.key, required this.controller, this.showBack = false});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage>
    with VisibleTabMixin<ProfilePage> {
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

  void _refresh() => refreshIfVisible();

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return SizedBox.shrink();
    final state = store.state;
    final name = store.accountDisplayName();
    final recs = store.currentLedgerRecords();
    final days = {
      for (final r in recs)
        r.date.length >= 10 ? r.date.substring(0, 10) : r.date
    };
    final streak = _streak(days);
    final month = _nowMonth();
    final budget = state.budget.monthly;
    // 预算口径：与账单页 / 预算管理页 / 预算提醒共用同一计算
    final spent = store.monthBudgetSpend(month);
    final symbol = _symbol(store.baseCurrency());
    final simpleMode = state.settings.simpleMode;

    return Material(
      color: pal.bg,
      child: SafeArea(
        bottom: false,
        child: TabLargeTitlePage(
          title: '我的',
          collapseAt: 72,
          header: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 顶部操作行：与其它 Tab 同高，返回按钮只在这个行里出现
                SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      if (widget.showBack)
                        GestureDetector(
                          onTap: () => Navigator.of(context).maybePop(),
                          behavior: HitTestBehavior.opaque,
                          child: SizedBox(
                            width: 40,
                            height: 48,
                            child: Icon(Icons.chevron_left,
                                size: 26, color: pal.tint),
                          ),
                        ),
                      const Spacer(),
                      // 右上角留位给悬浮头像，避免压住标题行元素
                      const SizedBox(width: 46),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding:
                      EdgeInsets.fromLTRB(widget.showBack ? 0 : 4, 0, 4, 6),
                  child: Text(tr('我的'),
                      style: TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.5,
                          color: pal.label)),
                ),
              ],
            ),
          ),
          children: [
            // 个人资料 Hero：品牌渐变底 + 头像昵称 + 三项统计
            _heroCard(
              name: name,
              days: days.length,
              streak: streak,
              ledgers: state.ledgers.length,
              accounts: state.accounts.where((a) => !a.hidden).length,
              records: recs.length,
            ),
            // 使用模式切换：简易 / 完整。始终显示，保证任何模式下都能切回完整模式。
            groupTitle('使用模式'),
            card([_modeSwitch(simpleMode)]),
            // ① 记账：把原「账单工具」并入，同类功能收在同一个列表
            groupTitle('记账'),
            card([
              _row('账本管理', '${state.ledgers.length} 个 · ${state.ledger}',
                  () => _push(LedgersPage(controller: widget.controller))),
              _row('分类管理', '${state.categories.length} 个',
                  () => _push(CategoriesPage(controller: widget.controller))),
              if (!simpleMode)
                _row(
                    '图表管理',
                    _chartLabel(store),
                    () =>
                        _push(ChartManagePage(controller: widget.controller))),
              // 与账单页「预算管理」入口一致：直接进入真正的预算管理页
              _row(
                  '预算管理',
                  budget > 0
                      ? '$symbol${_money(budget)} · ${(spent / budget * 100).round()}%'
                      : '未设置',
                  () => _push(BudgetPage(controller: widget.controller))),
              _row('记账模板', '${state.templates.length} 个',
                  () => _push(TemplatePage(controller: widget.controller))),
              // 分期与周期拆成两个独立入口，不再合并在同一个列表里
              _row('分期管理', '$_installmentCount 项分期',
                  () => _push(RecurringPage(controller: widget.controller))),
              _row(
                  '周期管理',
                  '$_periodicCount 项周期规则',
                  () => _push(RecurringPage(
                      controller: widget.controller, initialKind: 'bill'))),
              if (!simpleMode)
                _row('标签管理', '${state.tags.length} 个',
                    () => _push(TagsPage(controller: widget.controller))),
              if (!simpleMode)
                _row(
                    '自动化规则',
                    '${store.automationRules().length} 条 · ${store.automationRuns().length} 次执行',
                    () => _push(RuleEditorPage(controller: widget.controller))),
              // 退款开关原在「延迟到账」页，该页取消后移到设置里
              optionRow(
                icon: Icons.receipt_long_outlined,
                title: '退款功能',
                sub: '开启后账单左滑可标记退款',
                right: icosSwitch(state.settings.refundEnabled, (v) {
                  state.settings.raw['refundEnabled'] = v;
                  widget.controller.commit();
                  if (mounted) setState(() {});
                }),
              ),
            ]),
            if (!simpleMode) ...[
              // ② 资产与存钱
              groupTitle('资产与存钱'),
              card([
                _row('资产管理', '${state.accounts.length} 个账户 · 显示偏好',
                    () => _push(AccountsPage(controller: widget.controller))),
                _row('货币与汇率', '${store.baseCurrency()} $symbol',
                    () => _push(CurrencyPage(controller: widget.controller))),
                _row(
                    '存钱设置',
                    state.settings.savingEnabled ? '已开启' : '已关闭',
                    () => _push(
                        SavingSettingPage(controller: widget.controller))),
                _row(
                    '财务工具',
                    _featureDisplayLabel(store),
                    () => _push(
                        FinanceCenterPage(controller: widget.controller))),
              ]),
              // ③ 数据与安全：备份/恢复/云同步合并为统一入口
              groupTitle('数据与安全'),
              card([
                _row('备份与同步', _backupLabel(),
                    () => _push(BackupSyncPage(controller: widget.controller))),
                _row('密码保护', state.settings.passwordOn ? '已开启' : '未开启',
                    () => _push(PasswordPage(controller: widget.controller))),
                _row('数据与系统', '体检 · 导入导出 · 语言与时间',
                    () => _push(SystemPage(controller: widget.controller))),
              ]),
              // ④ 系统与关于：原「通用」+「关于」合并
              groupTitle('个性化'),
              card([
                _row('外观', _themeLabel(state.theme),
                    () => _push(AppearancePage(controller: widget.controller))),
                _row(
                    '功能显示',
                    _featureDisplayLabel(store),
                    () => _push(
                        FeatureDisplayPage(controller: widget.controller))),
              ]),
              groupTitle('提醒与关于'),
              card([
                _row('记账提醒', _reminderLabel(state.settings.reminder),
                    () => _push(ReminderPage(controller: widget.controller))),
                _row('关于有数', '版本 · 检查更新 · 清空数据',
                    () => _push(AboutPage(controller: widget.controller))),
              ]),

            ],
            Padding(
              padding: EdgeInsets.only(top: 24, bottom: 10),
              child: Column(
                children: [
                  Text(tr('有数 · 让每一笔都有迹可循'),
                      style: TextStyle(fontSize: 11, color: pal.tertiary)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 个人资料卡：白卡底，上半区头像 + 昵称 + 记账天数，下半区三栏统计
  Widget _heroCard({
    required String name,
    required int days,
    required int streak,
    required int ledgers,
    required int accounts,
    required int records,
  }) {
    return Container(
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
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _push(AccountPage(controller: widget.controller)),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 14, 16),
              child: Row(
                children: [
                  userAvatar(58,
                      ring: pal.separator,
                      shadow: true,
                      imagePath:
                          widget.controller.store?.state.profile.avatarPath),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                                color: pal.label)),
                        const SizedBox(height: 4),
                        Text('已记账 $days 天 · 连续 $streak 天',
                            style:
                                TextStyle(fontSize: 12, color: pal.secondary)),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 20, color: pal.tertiary),
                ],
              ),
            ),
            Container(height: 0.5, color: pal.separator),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 13),
              child: Row(
                children: [
                  _heroStat('$ledgers', '账本'),
                  _heroDivider(),
                  _heroStat('$accounts', '账户'),
                  _heroDivider(),
                  _heroStat('$records', '记录'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _heroStat(String value, String label) => Expanded(
        child: Column(
          children: [
            Text(value,
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: pal.label,
                    fontFeatures: const [FontFeature.tabularFigures()])),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(fontSize: 11, color: pal.secondary)),
          ],
        ),
      );

  Widget _heroDivider() =>
      Container(width: 0.5, height: 24, color: pal.separator);

  /// 使用模式分段切换：两枚 pill，点选后写回 settings.appMode 并落盘
  Widget _modeSwitch(bool simpleMode) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Expanded(
            child: _modePill(
              label: '完整模式',
              sub: '全部功能',
              selected: !simpleMode,
              onTap: () => _setMode(false),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _modePill(
              label: '简易模式',
              sub: '只保留记账相关功能',
              selected: simpleMode,
              onTap: () => _setMode(true),
            ),
          ),
        ],
      ),
    );
  }

  Widget _modePill({
    required String label,
    required String sub,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: selected ? pal.blueSoft : pal.surfaceAlt,
          borderRadius: BorderRadius.circular(kRadiusTile),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w600,
                          color: selected ? pal.tint : pal.label)),
                ),
                if (selected)
                  Icon(Icons.check_circle, size: 14, color: pal.tint)
                else
                  const SizedBox(width: 14),
              ],
            ),
            const SizedBox(height: 3),
            Text(sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.5, color: pal.secondary)),
          ],
        ),
      ),
    );
  }

  void _setMode(bool simple) {
    final store = widget.controller.store;
    if (store == null) return;
    if (store.state.settings.simpleMode == simple) return;
    store.state.settings.raw['appMode'] = simple ? 'simple' : 'full';
    widget.controller.commit();
  }

  int _streak(Set<String> days) {
    var d = DateTime.now();
    String key(DateTime x) =>
        '${x.year}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
    if (!days.contains(key(d))) d = d.subtract(Duration(days: 1));
    var n = 0;
    while (days.contains(key(d))) {
      n++;
      d = d.subtract(Duration(days: 1));
    }
    return n;
  }

  String _backupLabel() {
    final info = widget.controller.backupInfo;
    return info == null
        ? '未备份'
        : '${info.count} 条 · ${(info.size / 1024).toStringAsFixed(1)} KB';
  }

  /// 分期计划（state.periodic）与周期规则（state.periodicBills）分别统计，
  /// 两个入口各显示自己的数量，不再混在一起。
  int get _installmentCount {
    final st = widget.controller.store?.state;
    if (st == null) return 0;
    return st.periodic
        .where((p) => p['enabled'] == true && p['archived'] != true)
        .length;
  }

  int get _periodicCount {
    final st = widget.controller.store?.state;
    if (st == null) return 0;
    return st.periodicBills.where((p) => p['enabled'] != false).length;
  }

  void _push(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  String _themeLabel(String mode) =>
      const {'light': '浅色', 'dark': '深色', 'system': '跟随系统'}[mode] ?? '浅色';

  String _reminderLabel(Map<String, dynamic> rm) {
    if (rm['enabled'] != true) return '关闭';
    final h = (rm['hour'] is num) ? (rm['hour'] as num).toInt() : 21;
    final m = (rm['minute'] is num) ? (rm['minute'] as num).toInt() : 0;
    return '每天 ${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }

  String _chartLabel(Store store) {
    final st = store.state.settings;
    if (!st.statsEnabled) return '已关闭';
    const keys = ['summary', 'insight', 'trend', 'cat', 'rank', 'acc'];
    final off = keys.where((k) => st.chartCards[k] == false).length;
    return off > 0 ? '已隐藏 $off 项' : '全部显示';
  }

  String _featureDisplayLabel(Store store) {
    final enabled =
        kFinanceFeatures.where((f) => store.financeFeatureEnabled(f.id)).length;
    return '$enabled / ${kFinanceFeatures.length} 项已显示';
  }

  static const _rowIcons = <String, IconData>{
    '账本管理': Icons.menu_book_outlined,
    '分类管理': Icons.grid_view_outlined,
    '图表管理': Icons.bar_chart,
    '预算管理': Icons.pie_chart_outline,
    '记账模板': Icons.copy_all_outlined,
    '分期管理': Icons.credit_card,
    '周期管理': Icons.autorenew,
    '标签管理': Icons.sell_outlined,
    '资产管理': Icons.account_balance_wallet_outlined,
    '货币与汇率': Icons.currency_exchange,
    '存钱设置': Icons.savings_outlined,
    '备份与同步': Icons.backup_outlined,
    '密码保护': Icons.lock_outlined,
    '数据与系统': Icons.settings_outlined,
    '财务工作台': Icons.dashboard_customize_outlined,
    '财务中心': Icons.dashboard_customize_outlined,
    '凭证管理': Icons.receipt_long_outlined,
    '家庭共享账本': Icons.family_restroom,
    '桌面小组件': Icons.widgets_outlined,
    '记账提醒': Icons.notifications_none,
    '外观': Icons.palette_outlined,
    '功能显示': Icons.dashboard_customize_outlined,
    '关于有数': Icons.info_outline,
  };

  /// 统一设置行：复用全局 settingRow（图标磁贴 + 文案 + 值 + 箭头）
  Widget _row(String label, String value, VoidCallback onTap) => settingRow(
        icon: _rowIcons[label] ?? Icons.circle_outlined,
        label: label,
        value: value,
        onTap: onTap,
      );
}

String _nowMonth() {
  final n = DateTime.now();
  return '${n.year}-${n.month.toString().padLeft(2, '0')}';
}

String _money(num v) {
  final s = v.abs().toStringAsFixed(v == v.roundToDouble() ? 0 : 2);
  final parts = s.split('.');
  final b = StringBuffer();
  for (var i = 0; i < parts[0].length; i++) {
    if (i > 0 && (parts[0].length - i) % 3 == 0) b.write(',');
    b.write(parts[0][i]);
  }
  return '${v < 0 ? '-' : ''}$b${parts.length > 1 ? '.${parts[1]}' : ''}';
}

String _symbol(String code) {
  const map = {
    'CNY': '¥',
    'USD': '\$',
    'HKD': 'HK\$',
    'EUR': '€',
    'JPY': 'JP¥',
    'GBP': '£',
    'KRW': '₩',
    'TWD': 'NT\$',
    'SGD': 'S\$',
    'AUD': 'A\$',
    'CAD': 'C\$',
    'THB': '฿',
  };
  return map[code] ?? '';
}
