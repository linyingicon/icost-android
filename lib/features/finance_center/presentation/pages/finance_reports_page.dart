import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/utils/date_keys.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/domain/financial_report_service.dart';
import 'package:youshu_app/features/finance_center/presentation/widgets/fin_common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/common.dart';

/// 智能财务报告：日报 / 月报 / 年报，自动汇总收支、储蓄率、分类排行、
/// 环比变化、净资产与负债变化与要点提示；支持保存报告与导出 Markdown。
class FinanceReportsPage extends StatefulWidget {
  final AppController controller;
  const FinanceReportsPage({super.key, required this.controller});

  @override
  State<FinanceReportsPage> createState() => _FinanceReportsPageState();
}

class _FinanceReportsPageState extends State<FinanceReportsPage> {
  String _kind = 'monthly';
  late String _period;

  @override
  void initState() {
    super.initState();
    _period = _currentPeriodOf(_kind);
  }

  String _currentPeriodOf(String kind) {
    final now = DateTime.now();
    switch (kind) {
      case 'daily':
        return dateKey(now);
      case 'yearly':
        return '${now.year}';
      case 'monthly':
      default:
        return '${now.year}-${pad2(now.month)}';
    }
  }

  void _shiftPeriod(int delta) {
    switch (_kind) {
      case 'daily':
        final d = DateTime.tryParse(_period) ?? DateTime.now();
        setState(() => _period = dateKey(DateTime(d.year, d.month, d.day + delta)));
        break;
      case 'yearly':
        final y = int.tryParse(_period) ?? DateTime.now().year;
        setState(() => _period = '${y + delta}');
        break;
      case 'monthly':
      default:
        setState(() => _period = finShiftMonth(_period, delta));
    }
  }

  String _periodLabel() {
    switch (_kind) {
      case 'daily':
        return _period;
      case 'yearly':
        return '$_period 年';
      case 'monthly':
      default:
        final p = _period.split('-');
        return '${p[0]} 年 ${(p.length > 1 ? p[1] : '').padLeft(2, '0')} 月';
    }
  }

  Future<void> _saveReport(Store store, FinancialReport r) async {
    FinancialReportService.save(store, r);
    widget.controller.commit();
    if (mounted) showAppToast(context, '报告已保存');
  }

  Future<void> _exportMarkdown(FinancialReport r) async {
    final md = FinancialReportService.toMarkdown(r);
    final name = FinancialReportService.fileNameOf(r);
    String? saved;
    try {
      saved = await widget.controller.writeExport(name, md);
    } catch (_) {}
    await Clipboard.setData(ClipboardData(text: md));
    if (mounted) {
      showAppToast(context,
          saved == null ? '已复制 $name 内容到剪贴板' : '已保存 $saved，并复制到剪贴板');
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const SizedBox.shrink();
    final r = FinancialReportService.build(store, kind: _kind, period: _period);
    final saved = store.financialReports;
    final sym = symbolOf(store.baseCurrency());

    return IcosPage(
      title: '财务报告',
      children: [
        icosSegmented(
          const [('daily', '日报'), ('monthly', '月报'), ('yearly', '年报')],
          _kind,
          (v) => setState(() {
            _kind = v;
            _period = _currentPeriodOf(v);
          }),
        ),
        const SizedBox(height: 10),
        finCard(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: Row(
            children: [
              navArrow(Icons.chevron_left, () => _shiftPeriod(-1)),
              Expanded(
                child: Column(
                  children: [
                    Text(_periodLabel(),
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: pal.label)),
                    const SizedBox(height: 1),
                    Text('${r.recordCount} 笔记录',
                        style: TextStyle(fontSize: 11, color: pal.secondary)),
                  ],
                ),
              ),
              navArrow(Icons.chevron_right, () => _shiftPeriod(1)),
            ],
          ),
        ),
        finCard(
          title: r.title,
          subtitle: r.summary.isEmpty ? null : r.summary,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              finMetrics([
                ('收入', finAmt(store, r.income), pal.green),
                ('支出', finAmt(store, r.expense), pal.red),
                (
                  '结余',
                  finAmt(store, r.balance, signed: true),
                  r.balance >= 0 ? pal.label : pal.red
                ),
              ]),
              const SizedBox(height: 10),
              Container(height: 0.5, color: pal.separator),
              const SizedBox(height: 10),
              finMetrics([
                (
                  '储蓄率',
                  r.income > 0.004
                      ? '${(r.savingRate * 100).toStringAsFixed(1)}%'
                      : '—',
                  r.savingRate >= 0.2 ? pal.green : null
                ),
                (
                  '收入环比',
                  r.incomeChangePct == null
                      ? '—'
                      : '${r.incomeChangePct! >= 0 ? '+' : ''}${(r.incomeChangePct! * 100).toStringAsFixed(1)}%',
                  r.incomeChangePct == null
                      ? null
                      : (r.incomeChangePct! >= 0 ? pal.green : pal.red)
                ),
                (
                  '支出环比',
                  r.expenseChangePct == null
                      ? '—'
                      : '${r.expenseChangePct! >= 0 ? '+' : ''}${(r.expenseChangePct! * 100).toStringAsFixed(1)}%',
                  r.expenseChangePct == null
                      ? null
                      : (r.expenseChangePct! > 0 ? pal.red : pal.green)
                ),
              ]),
              if (r.netWorthEnd != null || r.debtEnd != null) ...[
                const SizedBox(height: 10),
                Container(height: 0.5, color: pal.separator),
                const SizedBox(height: 10),
                finMetrics([
                  (
                    '期末净资产',
                    r.netWorthEnd == null ? '—' : finAmt(store, r.netWorthEnd!),
                    null
                  ),
                  (
                    '净资产变化',
                    r.netWorthChange == null
                        ? '—'
                        : finAmt(store, r.netWorthChange!, signed: true),
                    r.netWorthChange == null
                        ? null
                        : finDeltaColor(r.netWorthChange!)
                  ),
                  (
                    '负债变化',
                    r.debtChange == null
                        ? '—'
                        : finAmt(store, r.debtChange!, signed: true),
                    r.debtChange == null
                        ? null
                        : (r.debtChange! > 0 ? pal.red : pal.green)
                  ),
                ]),
              ],
              if (r.highlights.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(height: 0.5, color: pal.separator),
                const SizedBox(height: 8),
                Text('本期要点',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: pal.secondary)),
                const SizedBox(height: 4),
                for (final h in r.highlights)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 7),
                          child: Container(
                            width: 4,
                            height: 4,
                            decoration: BoxDecoration(
                                color: pal.tint, shape: BoxShape.circle),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(h,
                              style: TextStyle(
                                  fontSize: 12,
                                  color: pal.label,
                                  height: 1.55)),
                        ),
                      ],
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Pressable(
                      onTap: () => _saveReport(store, r),
                      child: Container(
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: pal.tint.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text('保存报告',
                            style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: pal.tint)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Pressable(
                      onTap: () => _exportMarkdown(r),
                      child: Container(
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: pal.surfaceAlt,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text('导出 Markdown',
                            style: TextStyle(
                                fontSize: 13.5, color: pal.label)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        finCard(
          title: '支出分类排行',
          trailing: r.topCategories.isEmpty
              ? null
              : Text('${r.topCategories.length} 个分类',
                  style: TextStyle(fontSize: 11, color: pal.secondary)),
          child: r.topCategories.isEmpty
              ? emptyState(
                  icon: Icons.pie_chart_outline,
                  title: '本期没有支出记录',
                  text: '换个周期看看，或先记几笔支出',
                  pad: 20,
                )
              : Column(
                  children: [
                    for (final c in r.topCategories.take(10))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(c.name,
                                      style: TextStyle(
                                          fontSize: 12.5, color: pal.label)),
                                ),
                                Text('$sym${fmtMoney(c.amount)}',
                                    style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: pal.label)),
                                const SizedBox(width: 8),
                                SizedBox(
                                  width: 46,
                                  child: Text(
                                      '${(c.pct * 100).toStringAsFixed(1)}%',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                          fontSize: 11.5,
                                          color: pal.secondary)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            finBar(c.pct, color: pal.tint, height: 5),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        finCard(
          title: '已保存的报告（${saved.length}）',
          child: saved.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text('点击上方「保存报告」可把当前周期的报告存入本地，随时回看 Markdown 原文。',
                      style: TextStyle(fontSize: 12, color: pal.secondary)),
                )
              : Column(
                  children: [
                    for (final s in saved.take(30))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            finBadge(
                                FinancialReport.kindLabel('${s['kind']}'),
                                color: pal.tint),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('${s['title'] ?? s['period'] ?? ''}',
                                      style: TextStyle(
                                          fontSize: 13, color: pal.label),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis),
                                  Text(
                                      '生成于 ${'${s['generatedAt'] ?? ''}'.replaceFirst('T', ' ').split('.').first}',
                                      style: TextStyle(
                                          fontSize: 10.5,
                                          color: pal.tertiary)),
                                ],
                              ),
                            ),
                            TextButton(
                              onPressed: () => _viewSaved(s),
                              child: Text(tr('查看'),
                                  style: const TextStyle(fontSize: 12)),
                            ),
                            TextButton(
                              onPressed: () async {
                                final md = '${s['markdown'] ?? ''}';
                                await Clipboard.setData(ClipboardData(text: md));
                                if (context.mounted) {
                                  showAppToast(context, '已复制 Markdown 到剪贴板');
                                }
                              },
                              child: Text(tr('复制'),
                                  style: const TextStyle(fontSize: 12)),
                            ),
                            TextButton(
                              onPressed: () async {
                                store.removeFinancialReport('${s['id']}');
                                widget.controller.commit();
                                setState(() {});
                              },
                              child: Text(tr('删除'),
                                  style: TextStyle(
                                      fontSize: 12, color: pal.red)),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 30),
          child: Text(
            tr('报告数据来自本地账本真实记录；导出会写入应用文档目录并在可用时复制到剪贴板，'
                '报告为统计口径，不构成投资建议。'),
            style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6),
          ),
        ),
      ],
    );
  }

  Future<void> _viewSaved(Map<String, dynamic> s) async {
    final md = '${s['markdown'] ?? ''}';
    await showFinSheet<void>(context, title: '${s['title'] ?? '报告'}', builder: (ctx) {
      return SelectableText(
        md.isEmpty ? '（该报告没有保存 Markdown 内容）' : md,
        style: TextStyle(fontSize: 12.5, color: pal.label, height: 1.6),
      );
    });
  }
}