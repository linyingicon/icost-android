import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 分类账单（全页）：查看某个分类（含二级）在任意月份的账单。
///
/// 对齐「查看账单」全页方案：顶部月份切换（左右箭头 + 本月快捷），
/// 统计卡随月份联动，明细按所选月份列出。由分类「更多 → 查看账单」进入。
class CategoryBillsPage extends StatefulWidget {
  final AppController controller;
  final String catId;
  final String catName;

  const CategoryBillsPage({
    super.key,
    required this.controller,
    required this.catId,
    required this.catName,
  });

  @override
  State<CategoryBillsPage> createState() => _CategoryBillsPageState();
}

class _CategoryBillsPageState extends State<CategoryBillsPage> {
  String _month = nowMonth();

  Store get store => widget.controller.store!;

  @override
  Widget build(BuildContext context) {
    final symbol = symbolOf(store.baseCurrency());

    // 该分类及其二级的 id 集合
    final ids = <String>{widget.catId};
    for (final k in store.state.categories) {
      if (k.parentId == widget.catId) ids.add(k.id);
    }

    // 所选月份、该分类（含二级）的账单
    final recs = store
        .recordsForMonth(_month)
        .where((r) => ids.contains(r.catId))
        .toList();
    final stat = store.summary(recs);
    final count = recs.length;

    return IcosPage(
      title: '「${widget.catName}」的账单',
      children: [
        // 月份切换条：左右箭头 + 月份文字 + 非当月的「本月」快捷按钮
        _monthBar(),
        const SizedBox(height: 4),
        // 统计卡（随月份联动）
        Container(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$symbol${fmtMoney(stat.expense)}',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  color: pal.label,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '支出 · 共 $count 笔${ids.length > 1 ? ' · 含子分类' : ''}',
                style: TextStyle(fontSize: 12, color: pal.secondary),
              ),
              if (stat.income > 0) ...[
                const SizedBox(height: 6),
                Text(
                  '收入 $symbol${fmtMoney(stat.income)}',
                  style: TextStyle(fontSize: 12, color: pal.green),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 6),
        groupTitle('账单明细'),
        if (recs.isEmpty)
          emptyState(
            icon: Icons.receipt_long_outlined,
            title: '${monthLabel(_month)}没有记录',
            pad: 30,
          )
        else
          for (final r in recs) _billRow(r, symbol),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _monthBar() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _monthArrow(
            Icons.chevron_left,
            () => setState(() {
                  _month = shiftMonth(_month, -1);
                })),
        const SizedBox(width: 4),
        Text(
          monthLabel(_month),
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: pal.label,
          ),
        ),
        const SizedBox(width: 4),
        _monthArrow(
            Icons.chevron_right,
            () => setState(() {
                  _month = shiftMonth(_month, 1);
                })),
        const SizedBox(width: 8),
        if (_month != nowMonth())
          GestureDetector(
            onTap: () => setState(() => _month = nowMonth()),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: pal.tint.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: pal.tint),
              ),
              child: Text(
                tr('本月'),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: pal.tint,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _monthArrow(IconData icon, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 30,
          height: 30,
          child: Icon(icon, size: 20, color: pal.tint),
        ),
      );

  Widget _billRow(Record r, String symbol) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: pal.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: pal.separator, width: 0.6),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.note.isEmpty ? widget.catName : r.note,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: pal.label,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    r.date.substring(0, 10),
                    style: TextStyle(fontSize: 11, color: pal.secondary),
                  ),
                ],
              ),
            ),
            Text(
              '${r.type == 'income' ? '+' : '−'}$symbol${fmtMoney(r.amount.abs())}',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: r.type == 'income' ? pal.green : pal.red,
              ),
            ),
          ],
        ),
      );
}
