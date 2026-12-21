import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:youshu_app/shared/widgets/charts/charts.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/features/analytics/presentation/pages/report_card_page.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 月度 / 年度回顾：一屏看完结余、结构、账户净变化与最大单笔（对齐 Web openReviewPage）
class ReviewPage extends StatefulWidget {
  final AppController controller;
  ReviewPage({super.key, required this.controller});

  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  String _mode = 'month';
  String _period = nowMonth();

  // 分类色板统一到 common.dart（图表页与回顾页共用，随深浅色切换）
  List<Color> get _palette => chartPalette();

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null)
      return Scaffold(backgroundColor: pal.bg, body: SizedBox.shrink());
    final d = store.reviewData(_mode, _period);
    final symbol = symbolOf(store.baseCurrency());
    final sum = d.sum;
    final totalExp = sum.expense;
    final totalInc = sum.income;
    final top5 = d.top.length > 5 ? d.top.sublist(0, 5) : d.top;
    final topSum = top5.fold<double>(0.0, (a, x) => a + x.value);
    // 年模式期间是 4 位年份；若期间格式异常则回退到今年，避免解析抛异常导致灰屏
    final yearNum =
        int.tryParse(_period.length >= 4 ? _period.substring(0, 4) : _period) ??
            DateTime.now().year;
    final prevLabel = _mode == 'year'
        ? '${yearNum - 1} 年'
        : monthLabel(shiftMonth(_period, -1));
    final prev = store.reviewData(
        _mode, _mode == 'year' ? '${yearNum - 1}' : shiftMonth(_period, -1));
    final mom = prev.sum.expense > 0
        ? (totalExp - prev.sum.expense) / prev.sum.expense
        : 0.0;
    // 洞察只按月计算，年度没有「环比」概念
    final insights = _mode == 'month'
        ? store.reviewInsights(_period)
        : const <ReviewInsight>[];

    return IcosPage(
      title: '月度 / 年度回顾',
      actions: [
        pageAction(
            icon: Icons.ios_share, onTap: () => _export(store, d, symbol)),
      ],
      children: [
        // 按月 / 按年切换
        Align(
          alignment: Alignment.centerLeft,
          child: icosSegmented(
            const [('month', '按月'), ('year', '按年')],
            _mode,
            (v) => setState(() {
              if (v == _mode) return;
              // 按月/按年切换时同步换算期间：年模式只需 4 位年份，
              // 月模式补回月份，避免把 '2026-12' 当日历年解析而崩溃
              if (v == 'year') {
                _period = _period.length >= 4
                    ? _period.substring(0, 4)
                    : '${DateTime.now().year}';
              } else {
                final y = _period.length >= 4
                    ? _period.substring(0, 4)
                    : '${DateTime.now().year}';
                _period = '$y-${nowMonth().substring(5)}';
              }
              _mode = v;
            }),
          ),
        ),
        const SizedBox(height: 12),
        // 期间导航
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            navArrow(
              Icons.chevron_left,
              () => setState(() => _period =
                  _mode == 'year' ? '${yearNum - 1}' : shiftMonth(_period, -1)),
            ),
            Text(_mode == 'year' ? '$_period 年' : monthLabel(_period),
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            navArrow(
              Icons.chevron_right,
              () => setState(() => _period =
                  _mode == 'year' ? '${yearNum + 1}' : shiftMonth(_period, 1)),
            ),
          ],
        ),
        // 本期结余
        _card(Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('本期结余'),
                style: TextStyle(fontSize: 12, color: pal.secondary)),
            const SizedBox(height: 4),
            Text(
                '${sum.balance < 0 ? '-' : ''}$symbol${fmtMoney(sum.balance.abs())}',
                style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                    color: sum.balance < 0 ? pal.red : pal.label)),
            const SizedBox(height: 6),
            Text(
                '支出 $symbol${fmtMoney(totalExp)} · 收入 $symbol${fmtMoney(totalInc)}',
                style: TextStyle(fontSize: 11.5, color: pal.secondary)),
            if (prev.sum.expense > 0)
              Text(
                  '支出较 $prevLabel ${mom >= 0 ? '+' : ''}${(mom * 100).round()}%',
                  style: TextStyle(
                      fontSize: 11.5, color: mom >= 0 ? pal.red : pal.green)),
          ],
        )),
        // 本期洞察：分类环比、大额单笔、收支为负
        if (insights.isNotEmpty)
          _card(Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(tr('本期洞察'),
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  Text('${insights.length} 条',
                      style: TextStyle(fontSize: 11, color: pal.secondary)),
                ],
              ),
              const SizedBox(height: 6),
              for (var i = 0; i < insights.length; i++) ...[
                if (i > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Container(height: 0.5, color: pal.separator),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: (insights[i].warn ? pal.red : pal.tint)
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(_insightIcon(insights[i].key),
                            size: 16,
                            color: insights[i].warn ? pal.red : pal.tint),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(insights[i].title,
                                style:
                                    TextStyle(fontSize: 13, color: pal.label),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                            Text(insights[i].detail,
                                style: TextStyle(
                                    fontSize: 10.5, color: pal.secondary)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text('$symbol${fmtMoney(insights[i].amount)}',
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: insights[i].warn ? pal.red : pal.label)),
                    ],
                  ),
                ),
              ],
            ],
          )),
        // 收支结构
        _card(Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(tr('收支结构'),
                    style:
                        TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                const Spacer(),
                Text('${d.recs.length} 笔',
                    style: TextStyle(fontSize: 11, color: pal.secondary)),
              ],
            ),
            const SizedBox(height: 12),
            if (top5.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                    child: Text(tr('这期没有支出'),
                        style: TextStyle(color: pal.secondary, fontSize: 12))),
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  DonutChart(
                    sections: [
                      for (var i = 0; i < top5.length; i++)
                        DonutSection(top5[i].cat?.name ?? '未分类', top5[i].value,
                            _palette[i % _palette.length]),
                      if (totalExp > topSum)
                        DonutSection(
                            '其他', totalExp - topSum, const Color(0xFFD9DCE3)),
                    ],
                    size: 120,
                    thickness: 15,
                    centerTop: '总支出',
                    centerBottom: '$symbol${fmtMoney(totalExp, decimals: 0)}',
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      children: [
                        for (var i = 0; i < top5.length; i++)
                          _legend(top5[i].cat?.name ?? '未分类', top5[i].value,
                              totalExp, _palette[i % _palette.length]),
                        if (totalExp > topSum)
                          _legend('其他', totalExp - topSum, totalExp,
                              const Color(0xFFD9DCE3)),
                      ],
                    ),
                  ),
                ],
              ),
          ],
        )),
        // 账户净变化
        if (d.accChanges.isNotEmpty)
          _card(Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('账户净变化'),
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              for (final x in d.accChanges.take(6))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(x.acc.name,
                                style:
                                    TextStyle(fontSize: 13, color: pal.label),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                            Text(_accTypeLabel(x.acc.type),
                                style: TextStyle(
                                    fontSize: 10, color: pal.secondary)),
                          ],
                        ),
                      ),
                      Text(
                          '${x.value >= 0 ? '+' : '-'}$symbol${fmtMoney(x.value.abs())}',
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: x.value >= 0 ? pal.green : pal.red)),
                    ],
                  ),
                ),
            ],
          )),
        // 最大单笔
        if (d.biggest != null)
          _card(Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('最大单笔'),
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                        d.biggest!.note.isEmpty
                            ? (store.category(d.biggest!.catId)?.name ?? '未分类')
                            : d.biggest!.note,
                        style: TextStyle(fontSize: 14, color: pal.label),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  ),
                  Text(_timeOf(d.biggest!.date),
                      style: TextStyle(fontSize: 11, color: pal.secondary)),
                  const SizedBox(width: 10),
                  Text('-$symbol${fmtMoney(store.baseOf(d.biggest))}',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: pal.red)),
                ],
              ),
            ],
          )),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 12, 6, 4),
          child: Text(tr('口径与统计页一致：不计收支的账单、已抵消的退款不计入。'),
              style:
                  TextStyle(fontSize: 10.5, color: pal.tertiary, height: 1.6)),
        ),
        const SizedBox(height: 8),
        if (_mode == 'month') ...[
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => ReportCardPage(
                      controller: widget.controller, month: _period))),
              icon: const Icon(Icons.image_outlined, size: 18),
              label: Text(tr('生成分享卡片')),
              style: OutlinedButton.styleFrom(
                foregroundColor: pal.tint,
                padding: const EdgeInsets.symmetric(vertical: 12),
                side: BorderSide(color: pal.tint.withValues(alpha: 0.5)),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: () => _export(store, d, symbol),
            icon: const Icon(Icons.content_copy, size: 18),
            label: Text(tr('复制摘要')),
            style: ElevatedButton.styleFrom(
              backgroundColor: pal.tint,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
      ],
    );
  }

  /// 区块卡片（Web: chart-card 同规格）
  Widget _card(Widget child) => Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: pal.surface, borderRadius: BorderRadius.circular(18)),
        child: child,
      );

  /// 环形图右侧图例：色点 + 名称 + 金额 + 占比
  Widget _legend(String name, double value, double total, Color color) {
    final pct = total <= 0 ? 0 : (value / total * 100).round();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: pal.label)),
          ),
          Text(fmtMoney(value, decimals: 0),
              style: TextStyle(fontSize: 11, color: pal.label)),
          const SizedBox(width: 8),
          SizedBox(
            width: 34,
            child: Text('$pct%',
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 11, color: pal.secondary)),
          ),
        ],
      ),
    );
  }

  IconData _insightIcon(String key) {
    switch (key) {
      case 'deficit':
        return Icons.trending_down;
      case 'big_one':
        return Icons.receipt_long_outlined;
      default:
        return Icons.trending_up;
    }
  }

  String _accTypeLabel(String type) {
    switch (type) {
      case 'fund':
        return '资金账户';
      case 'credit':
        return '信用账户';
      case 'invest':
        return '理财账户';
      case 'receivable':
        return '应收账户';
      case 'payable':
        return '应付账户';
      case 'rc':
        return '积分账户';
      default:
        return '账户';
    }
  }

  String _timeOf(String date) =>
      date.length >= 16 ? date.substring(11, 16) : '';

  void _export(Store store, ReviewData d, String symbol) {
    final lines = <String>[
      '有数 月度/年度回顾 · $_period',
      '本期结余 $symbol${fmtMoney(d.sum.balance)}',
      '支出 $symbol${fmtMoney(d.sum.expense)} · 收入 $symbol${fmtMoney(d.sum.income)}',
      '',
      '分类排行',
      for (final x in d.top.take(10))
        '${x.cat?.name ?? '未分类'}  $symbol${fmtMoney(x.value)}',
      '',
      '账户净变化',
      for (final x in d.accChanges)
        '${x.acc.name}  ${x.value >= 0 ? '+' : '-'}$symbol${fmtMoney(x.value.abs())}',
    ];
    // 真实产出：把摘要复制到系统剪贴板，用户可直接粘贴分享，而非空提示
    Clipboard.setData(ClipboardData(text: lines.join('\n')));
    showAppToast(context, '已复制回顾摘要（共 ${lines.length} 行）到剪贴板');
  }
}
