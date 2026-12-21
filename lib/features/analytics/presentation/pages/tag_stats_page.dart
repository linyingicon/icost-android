import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

/// 标签统计：按标签累计支出排序（对齐 Web openTagStatsPage）
class TagStatsPage extends StatefulWidget {
  final AppController controller;
  const TagStatsPage({super.key, required this.controller});

  @override
  State<TagStatsPage> createState() => _TagStatsPageState();
}

class _TagStatsPageState extends State<TagStatsPage> {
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

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const Scaffold(body: SizedBox.shrink());
    final rows = store.tagStats().where((x) => x.count > 0).toList()
      ..sort((a, b) => (b.expense + b.income).compareTo(a.expense + a.income));
    final symbol = symbolOf(store.baseCurrency());
    final maxExp = rows.isEmpty
        ? 1.0
        : rows
            .map((x) => x.expense > 0 ? x.expense : x.income)
            .fold<double>(1, (a, b) => a > b ? a : b);

    if (rows.isEmpty) {
      return IcosPage(
        title: '标签统计',
        children: [
          emptyState(
            icon: Icons.sell_outlined,
            title: '还没有标签',
            text: '在记一笔里给账单加标签，这里就能按标签看支出',
            pad: 70,
          ),
        ],
      );
    }

    return IcosPage(
      title: '标签统计',
      children: [
        chartCard(
          title: '标签支出',
          right: '${rows.length} 个标签',
          children: [
            const SizedBox(height: 6),
            for (final x in rows) _rankRow(x, maxExp, symbol),
          ],
        ),
      ],
    );
  }

  Widget _rankRow(TagStat x, double maxExp, String symbol) {
    final color = hexColor(x.tag.color.isEmpty ? '#0A84FF' : x.tag.color);
    final value = x.expense > 0 ? x.expense : x.income;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: color.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(9)),
            child: Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(
                              text: x.tag.name,
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: pal.label)),
                          TextSpan(
                              text: '  ${x.count} 笔',
                              style: TextStyle(
                                  fontSize: 10.5, color: pal.secondary)),
                        ]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text('$symbol${fmtMoney(value, decimals: 0)}',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: pal.label)),
                  ],
                ),
                const SizedBox(height: 5),
                // Web：条宽固定 100，按最大值比例填充
                SizedBox(
                  width: 100,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: (value / maxExp).clamp(0.03, 1.0),
                      minHeight: 4,
                      backgroundColor: pal.track,
                      valueColor: AlwaysStoppedAnimation(color),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
