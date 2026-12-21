import 'package:flutter/material.dart';

import 'package:youshu_app/shared/theme/app_colors.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 图表管理（对齐 Web openChartManagePage）：图表页入口 + 各图表卡片开关
class ChartManagePage extends StatefulWidget {
  final AppController controller;
  const ChartManagePage({super.key, required this.controller});

  @override
  State<ChartManagePage> createState() => _ChartManagePageState();
}

class _ChartManagePageState extends State<ChartManagePage> {
  static const cards = <(String key, String title, String desc, IconData icon)>[
    ('summary', '顶部汇总', '本期结余与收支合计', Icons.pie_chart_outline),
    ('insight', '支出洞察', '本期花得最多的地方', Icons.auto_awesome_outlined),
    ('trend', '趋势分析', '按日或按月柱状走势', Icons.show_chart),
    ('cat', '分类占比', '环形图与分类明细', Icons.donut_large_outlined),
    ('rank', '分类排行', '按金额排序的条形', Icons.format_list_numbered),
    ('acc', '账户占比', '各账户收支分布', Icons.account_balance_wallet_outlined),
  ];

  void _toast(String text) {
    if (!mounted) return;
    showAppToast(context, text);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const SizedBox.shrink();
    final st = store.state.settings;
    final enabled = st.statsEnabled;

    return IcosPage(
      title: '图表管理',
      children: [
        groupTitle('图表页'),
        card([
          _row(
            icon: Icons.grid_view_outlined,
            title: '图表页入口',
            sub: enabled ? '已开启，底部「图表」标签显示中' : '关闭后底部「图表」标签隐藏',
            value: enabled,
            onChanged: (v) {
              st.raw['statsEnabled'] = v;
              widget.controller.commit();
              setState(() {});
              _toast(v ? '已打开图表页' : '已关闭图表页');
            },
          ),
        ]),
        if (enabled) ...[
          groupTitle('图表卡片'),
          card([
            for (final c in cards)
              _row(
                icon: c.$4,
                title: c.$2,
                sub: '${st.chartCardOn(c.$1) ? '显示中' : '已隐藏'} · ${c.$3}',
                value: st.chartCardOn(c.$1),
                onChanged: (v) {
                  st.chartCards[c.$1] = v;
                  widget.controller.commit();
                  setState(() {});
                  _toast(v ? '已显示「${c.$2}」' : '已隐藏「${c.$2}」');
                },
                onTap: () => _openItem(c.$1, c.$2, c.$3),
              ),
          ]),
        ],
        const SizedBox(height: 18),
        SizedBox(
          height: 46,
          child: OutlinedButton(
            onPressed: () {
              for (final c in cards) {
                st.chartCards[c.$1] = true;
              }
              st.raw['statsEnabled'] = true;
              widget.controller.commit();
              setState(() {});
              _toast('已全部显示');
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: pal.label,
              side: BorderSide(color: pal.separator),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: Text(tr('全部显示'),
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
          ),
        ),
      ],
    );
  }

  Widget _row({
    required IconData icon,
    required String title,
    required String sub,
    required bool value,
    required ValueChanged<bool> onChanged,
    VoidCallback? onTap,
  }) {
    final body = Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: pal.blueSoft, borderRadius: BorderRadius.circular(9)),
            child: Icon(icon, size: 17, color: pal.tint),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(fontSize: 14.5, color: pal.label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(sub,
                    style: TextStyle(fontSize: 10.5, color: pal.secondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          icosSwitch(value, onChanged),
        ],
      ),
    );
    return onTap == null ? body : InkWell(onTap: onTap, child: body);
  }

  void _openItem(String key, String title, String desc) {
    final st = widget.controller.store!.state.settings;
    final opt = (st.chartOpts[key] is Map<String, dynamic>)
        ? st.chartOpts[key] as Map<String, dynamic>
        : (st.chartOpts[key] = <String, dynamic>{});
    showAppSheet<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
              builder: (ctx, setSheet) {
                Widget content;
                if (key == 'cat' || key == 'rank' || key == 'acc') {
                  final opts = key == 'cat'
                      ? [(3, '3 条'), (5, '5 条'), (8, '8 条')]
                      : key == 'rank'
                          ? [(5, '5 条'), (8, '8 条'), (12, '12 条')]
                          : [(3, '3 个'), (6, '6 个'), (99, '全部')];
                  final cur = (opt['n'] as num?)?.toInt() ??
                      (key == 'cat' ? 5 : (key == 'rank' ? 8 : 6));
                  content = Row(
                    children: [
                      for (final o in opts)
                        Expanded(
                          child: GestureDetector(
                            onTap: () {
                              opt['n'] = o.$1;
                              widget.controller.commit();
                              setSheet(() {});
                              setState(() {});
                            },
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 3),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: cur == o.$1
                                    ? pal.surfaceAlt
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(o.$2,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color:
                                        cur == o.$1 ? pal.label : pal.secondary,
                                    fontWeight: cur == o.$1
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  )),
                            ),
                          ),
                        ),
                    ],
                  );
                } else {
                  final optKey = key == 'summary'
                      ? 'cmp'
                      : (key == 'insight' ? 'forecast' : 'stats');
                  content = Row(
                    children: [
                      Expanded(
                        child: Text(
                            optKey == 'cmp'
                                ? '结余、支出、收入下方的小字'
                                : (optKey == 'forecast'
                                    ? '按已过天数推算到周期末'
                                    : '柱状图下方的三组数字'),
                            style: TextStyle(
                                fontSize: 11.5, color: pal.secondary)),
                      ),
                      icosSwitch(opt[optKey] != false, (v) {
                        opt[optKey] = v;
                        widget.controller.commit();
                        setSheet(() {});
                        setState(() {});
                      }),
                    ],
                  );
                }
                return SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('$title设置',
                            style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: pal.label)),
                        const SizedBox(height: 3),
                        Text(desc,
                            style:
                                TextStyle(fontSize: 11, color: pal.secondary)),
                        const SizedBox(height: 16),
                        content,
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: Text(tr('完成')),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ));
  }
}
