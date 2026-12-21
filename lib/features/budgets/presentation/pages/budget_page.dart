import 'package:flutter/material.dart';

import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 预算管理：月预算 + 分类预算，口径对齐 Web 端 budgetSpendRecords
class BudgetPage extends StatefulWidget {
  final AppController controller;
  BudgetPage({super.key, required this.controller});

  @override
  State<BudgetPage> createState() => _BudgetPageState();
}

class _BudgetPageState extends State<BudgetPage> {
  AppController get c => widget.controller;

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

  void _refresh() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final store = c.store;
    if (store == null) return Scaffold(body: SizedBox.shrink());
    final state = store.state;
    final month = nowMonth();
    final symbol = symbolOf(store.baseCurrency());
    final monthly = state.budget.monthly;
    // 预算口径：排除系统账单、不计收支 / 不计预算、已退款与未到账，
    // 与账单页「总预算」和预算提醒共用 Store.monthBudgetSpend。
    final spent = store.monthBudgetSpend(month);
    final ratio = monthly <= 0 ? 0.0 : (spent / monthly).clamp(0.0, 1.0);
    final over = monthly > 0 && spent > monthly;
    final kids = <String, List<String>>{};
    for (final cat in state.categories) {
      if (cat.parentId == null || cat.parentId!.isEmpty) kids[cat.id] = [];
    }
    for (final cat in state.categories) {
      if (cat.parentId != null && cat.parentId!.isNotEmpty)
        kids[cat.parentId!]?.add(cat.id);
    }
    final parents = state.categories
        .where((x) =>
            x.type == 'expense' && (x.parentId == null || x.parentId!.isEmpty))
        .toList();
    final catBudgetEnabled = state.settings.categoryBudgetEnabled;
    final budgets = state.categoryBudget;

    return IcosPage(
      title: '预算管理',
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 28),
      children: [
        Container(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16),
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(14)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(tr('每月总预算'),
                      style: TextStyle(fontSize: 12, color: pal.secondary)),
                  Spacer(),
                  // P2 C1：历史预算查询入口
                  TextButton(
                      onPressed: _showHistory,
                      child: Text(tr('历史'), style: TextStyle(fontSize: 12))),
                  if (store.budgetCarryOver)
                    Padding(
                      padding: EdgeInsets.only(right: 4),
                      child: Text(
                          '含结转 ${symbolOf(store.baseCurrency())}${fmtMoney(store.budgetCarryIn(month))}',
                          style: TextStyle(fontSize: 10.5, color: pal.tint)),
                    ),
                  TextButton(
                      onPressed: _editMonthly,
                      child: Text(tr('修改'), style: TextStyle(fontSize: 12))),
                ],
              ),
              Text(monthly > 0 ? '$symbol${fmtMoney(monthly)}' : '未设置',
                  style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.6)),
              SizedBox(height: 8),
              Text(
                monthly > 0
                    ? '本月已用 $symbol${fmtMoney(spent)} · ${over ? '超出 $symbol${fmtMoney(spent - monthly)}' : '剩余 $symbol${fmtMoney(monthly - spent)}'}'
                    : '本月已用 $symbol${fmtMoney(spent)}',
                style: TextStyle(
                    fontSize: 12, color: over ? pal.red : pal.secondary),
              ),
              SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 7,
                  backgroundColor: pal.bg,
                  valueColor: AlwaysStoppedAnimation(over
                      ? pal.red
                      : (ratio > 0.8 ? pal.orange : pal.posGreen)),
                ),
              ),
              if (monthly > 0)
                Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    over
                        ? '已超出预算，建议暂停非必要支出'
                        : '本月还剩 ${_daysLeft()} 天 · 日均可用 $symbol${fmtMoney((monthly - spent) / _daysLeft())}',
                    style: TextStyle(
                        fontSize: 11.5, color: over ? pal.red : pal.secondary),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(height: 18),
        Padding(
          padding: EdgeInsets.only(left: 6, bottom: 6),
          child: Row(
            children: [
              Text(tr('分类预算'),
                  style: TextStyle(
                      fontSize: 11, color: pal.secondary, letterSpacing: 0.4)),
              Spacer(),
              _miniSwitch(
                value: catBudgetEnabled,
                onChanged: (v) {
                  state.settings.raw['categoryBudgetEnabled'] = v;
                  c.commit();
                },
              ),
            ],
          ),
        ),
        Container(
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(14)),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < parents.length; i++) ...[
                if (i > 0)
                  Padding(
                      padding: EdgeInsets.only(left: 16),
                      child: Container(height: 0.5, color: pal.separator)),
                _catRow(
                    store,
                    parents[i].id,
                    parents[i].name,
                    kids[parents[i].id] ?? [],
                    budgets[parents[i].id] ?? 0,
                    symbol,
                    month,
                    catBudgetEnabled),
              ],
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(6, 12, 6, 0),
          child: Text(tr('分类预算只统计该分类（含二级分类）的支出，不计转账与退款抵消。'),
              style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6)),
        ),
      ],
    );
  }

  Widget _catRow(Object store, String id, String name, List<String> kids,
      num budget, String symbol, String month, bool enabled) {
    final s = c.store!;
    final spent = s.catMonthSpend(id, month);
    final ratio = budget <= 0 ? 0.0 : (spent / budget).clamp(0.0, 1.0);
    final over = budget > 0 && spent > budget;
    return InkWell(
      onTap: enabled ? () => _editCategory(id, name, budget) : null,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 11, 14, 11),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          style: TextStyle(
                              fontSize: 14.5,
                              color: enabled ? pal.label : pal.tertiary)),
                      if (kids.isNotEmpty)
                        Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Text('含 ${kids.length} 个二级分类',
                              style: TextStyle(
                                  fontSize: 10.5, color: pal.tertiary)),
                        ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(budget > 0 ? '$symbol${fmtMoney(budget)}' : '不限额',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: budget > 0 ? pal.label : pal.tertiary,
                          fontFeatures: [FontFeature.tabularFigures()],
                        )),
                    SizedBox(height: 2),
                    Text('已用 $symbol${fmtMoney(spent)}',
                        style: TextStyle(
                            fontSize: 10.5,
                            color: over ? pal.red : pal.secondary)),
                  ],
                ),
                SizedBox(width: 4),
                if (enabled)
                  Icon(Icons.chevron_right, size: 16, color: pal.chevron)
                else
                  SizedBox(width: 16),
              ],
            ),
            if (budget > 0 && enabled)
              Padding(
                padding: EdgeInsets.only(top: 7),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 4,
                    backgroundColor: pal.bg,
                    valueColor: AlwaysStoppedAnimation(
                        over ? pal.red : (ratio > 0.8 ? pal.orange : pal.tint)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _miniSwitch(
          {required bool value, required ValueChanged<bool> onChanged}) =>
      icosSwitch(value, onChanged);

  /// 本月剩余天数（含今天），用于把剩余预算摊到每天
  int _daysLeft() {
    final now = DateTime.now();
    final last = DateTime(now.year, now.month + 1, 0).day;
    return (last - now.day + 1).clamp(1, 31).toInt();
  }

  Future<void> _editMonthly() async => _editMonth(nowMonth());

  /// P2 C1：编辑指定月份预算（写入历史，不影响其他月份）
  Future<void> _editMonth(String month) async {
    final s = c.store!;
    final v = await _askNumber('$month 总预算', s.budgetForMonth(month));
    if (v == null) return;
    s.setBudgetForMonth(month, v);
    c.commit();
  }

  /// P2 C1：历史预算查询弹层——列出所有已设置月份，可点选编辑。
  void _showHistory() {
    final s = c.store!;
    final history = s.budgetHistory();
    final symbol = symbolOf(s.baseCurrency());
    final months = history.keys.toList()..sort();
    showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              pickerHeader(title: '历史预算', trailing: '${months.length} 个月'),
              if (months.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(tr('暂无历史预算'),
                      style: TextStyle(fontSize: 13, color: pal.secondary)),
                )
              else
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final m in months)
                        ListTile(
                          title: Text(m,
                              style: TextStyle(fontSize: 14, color: pal.label)),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('$symbol${fmtMoney(history[m] ?? 0)}',
                                  style: TextStyle(
                                      fontSize: 13, color: pal.secondary)),
                              const SizedBox(width: 6),
                              Icon(Icons.chevron_right,
                                  size: 16, color: pal.chevron),
                            ],
                          ),
                          onTap: () {
                            Navigator.pop(ctx);
                            _editMonth(m);
                          },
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

  Future<void> _editCategory(String id, String name, num current) async {
    final s = c.store!;
    final v = await _askNumber('$name 的月预算', current);
    if (v == null) return;
    s.setCategoryBudget(id, v);
    c.commit();
  }

  Future<num?> _askNumber(String title, num current) async {
    final v = await appAskNumber(
      context,
      title: title,
      initial: current.toDouble(),
      prefix: symbolOf(c.store!.baseCurrency()),
    );
    return v;
  }
}
