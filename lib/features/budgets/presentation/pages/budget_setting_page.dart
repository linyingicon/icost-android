import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/budgets/presentation/pages/budget_page.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

/// 预算设置入口页：对齐 Web openBudgetSettingSheet
/// 开启预算开关 + 预算管理入口 + 分类预算开关
class BudgetSettingPage extends StatefulWidget {
  final AppController controller;
  const BudgetSettingPage({super.key, required this.controller});

  @override
  State<BudgetSettingPage> createState() => _BudgetSettingPageState();
}

class _BudgetSettingPageState extends State<BudgetSettingPage> {
  AppController get c => widget.controller;

  void _refresh() => setState(() {});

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

  @override
  Widget build(BuildContext context) {
    final store = c.store;
    if (store == null) return SizedBox.shrink();
    final settings = store.state.settings;
    final on = settings.budgetEnabled;
    final catOn = settings.categoryBudgetEnabled;

    return IcosPage(
      title: '预算',
      children: [
        Container(
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(14)),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              _switchRow(
                icon: Icons.bar_chart,
                label: '开启预算',
                value: on,
                onChanged: (v) {
                  settings.raw['budgetEnabled'] = v;
                  c.commit();
                },
              ),
              if (on) ...[
                _divider,
                navRow(
                  label: '预算管理',
                  leading: Icon(Icons.account_balance_wallet_outlined,
                      size: 19, color: pal.tint),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => BudgetPage(controller: c))),
                ),
                _divider,
                _switchRow(
                  icon: Icons.category_outlined,
                  label: '分类预算（可选）',
                  value: catOn,
                  onChanged: (v) {
                    settings.raw['categoryBudgetEnabled'] = v;
                    c.commit();
                  },
                  sub: catOn ? null : '默认关闭',
                ),
                _divider,
                _switchRow(
                  icon: Icons.swap_horiz,
                  label: '预算结转',
                  value: store.budgetCarryOver,
                  onChanged: (v) {
                    store.setBudgetCarryOver(v);
                    c.commit();
                  },
                  sub: '上月剩余（超支为负）计入下月可用预算',
                ),
                _divider,
                _alertPctRow(settings),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget get _divider => Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Container(height: 0.5, color: pal.separator),
      );

  /// 预算提醒阈值：达到该比例时提示「接近上限」（超支仍按 100% 提醒）。
  Widget _alertPctRow(dynamic settings) {
    final cur = num.tryParse('${settings.raw['budgetAlertPct'] ?? 80}') ?? 80;
    final curInt = (cur < 50 || cur > 100 ? 80 : cur.toInt());
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 14, 8),
      child: SizedBox(
        height: 56,
        child: Row(
          children: [
            Icon(Icons.notifications_active_outlined,
                size: 19, color: pal.tint),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('预算提醒阈值',
                      style: TextStyle(fontSize: 15, color: pal.label)),
                  Text('用到 $curInt% 时提醒，超支仍按 100% 提醒',
                      style: TextStyle(fontSize: 11, color: pal.secondary)),
                ],
              ),
            ),
            TextButton(
              onPressed: () => _pickAlertPct(curInt),
              child: Text('$curInt%',
                  style: TextStyle(fontSize: 14, color: pal.tint)),
            ),
          ],
        ),
      ),
    );
  }

  void _pickAlertPct(int current) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: pal.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('预算提醒阈值',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: pal.label)),
              ),
            ),
            for (final v in [50, 60, 70, 80, 90])
              ListTile(
                dense: true,
                title: Text('$v%',
                    style: TextStyle(fontSize: 14, color: pal.label)),
                trailing: v == current
                    ? Icon(Icons.check, color: pal.tint, size: 18)
                    : null,
                onTap: () {
                  Navigator.pop(ctx);
                  c.store?.state.settings.raw['budgetAlertPct'] = v;
                  c.commit();
                  setState(() {});
                  showAppToast(context, '提醒阈值已设为 $v%');
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _switchRow({
    required IconData icon,
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
    String? sub,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 14, 8),
      child: SizedBox(
        height: 50,
        child: Row(
          children: [
            Icon(icon, size: 19, color: pal.tint),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: TextStyle(fontSize: 15, color: pal.label)),
                  if (sub != null)
                    Text(sub,
                        style: TextStyle(fontSize: 11, color: pal.secondary)),
                ],
              ),
            ),
            icosSwitch(value, onChanged),
          ],
        ),
      ),
    );
  }
}
