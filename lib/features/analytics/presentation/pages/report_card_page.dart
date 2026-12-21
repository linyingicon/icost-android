import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/analytics/data/report_share.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 月度报告分享卡：把回顾数据渲染成一张深色卡片，可导出 PNG 走系统分享。
class ReportCardPage extends StatefulWidget {
  final AppController controller;
  final String month;
  const ReportCardPage(
      {super.key, required this.controller, required this.month});

  @override
  State<ReportCardPage> createState() => _ReportCardPageState();
}

class _ReportCardPageState extends State<ReportCardPage> {
  final GlobalKey _cardKey = GlobalKey();
  bool _busy = false;

  void _toast(String msg) => showAppToast(context, msg);

  Future<Uint8List?> _capture() async {
    final boundary =
        _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }

  Future<void> _share(Store store, ReviewData d, String symbol) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await _capture();
      if (bytes == null) {
        _toast('生成图片失败，请重试');
        return;
      }
      final ok = await shareReportImage(
        bytes,
        name: 'icost-${widget.month}',
        text: '有数 ${monthLabel(widget.month)} 账单报告',
      );
      if (!ok) {
        await _copy(store, d, symbol, tip: false);
        if (mounted) _toast('当前平台暂不支持图片分享，已复制文字摘要');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy(Store store, ReviewData d, String symbol,
      {bool tip = true}) async {
    final lines = <String>[
      '有数 月度报告 · ${monthLabel(widget.month)}',
      '本期结余 $symbol${fmtMoney(d.sum.balance)}',
      '支出 $symbol${fmtMoney(d.sum.expense)} · 收入 $symbol${fmtMoney(d.sum.income)}',
      '',
      '分类排行',
      for (final x in d.top.take(10))
        '${x.cat?.name ?? '未分类'}  $symbol${fmtMoney(x.value)}',
    ];
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (tip && mounted) _toast('已复制文字摘要');
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const Scaffold(body: SizedBox.shrink());
    final d = store.reviewData('month', widget.month);
    final symbol = symbolOf(store.baseCurrency());

    return IcosPage(
      title: '月度报告卡片',
      children: [
        RepaintBoundary(
          key: _cardKey,
          child: _card(store, d, symbol),
        ),
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: _busy ? null : () => _share(store, d, symbol),
            icon: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.ios_share, size: 18),
            label: Text(_busy ? '正在生成…' : '分享图片'),
            style: ElevatedButton.styleFrom(
              backgroundColor: pal.tint,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () => _copy(store, d, symbol),
            icon: const Icon(Icons.content_copy, size: 17),
            label: Text(tr('复制文字摘要')),
            style: OutlinedButton.styleFrom(
              foregroundColor: pal.label,
              padding: const EdgeInsets.symmetric(vertical: 11),
              side: BorderSide(color: pal.separator),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
        const SizedBox(height: 8),
        fieldHint('图片仅存本地临时目录，不会上传。'),
      ],
    );
  }

  Widget _card(Store store, ReviewData d, String symbol) {
    final sum = d.sum;
    final top = d.top.take(4).toList();
    final insights = store.reviewInsights(widget.month);
    final white = Colors.white;
    final dim = Colors.white.withValues(alpha: 0.62);
    final faint = Colors.white.withValues(alpha: 0.14);

    return Container(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1B1B1F), Color(0xFF2B2B33)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [
                    Color(0xFF0A84FF),
                    Color(0xFF5E5CE6),
                  ]),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text('i',
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: white)),
              ),
              const SizedBox(width: 9),
              Text(tr('有数 月度报告'),
                  style: TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600, color: white)),
              const Spacer(),
              Text(monthLabel(widget.month),
                  style: TextStyle(fontSize: 12, color: dim)),
            ],
          ),
          const SizedBox(height: 26),
          Text(tr('本期结余'), style: TextStyle(fontSize: 11.5, color: dim)),
          const SizedBox(height: 4),
          Text(
            '${sum.balance < 0 ? '-' : ''}$symbol${fmtMoney(sum.balance.abs())}',
            style: TextStyle(
                fontSize: 38,
                fontWeight: FontWeight.w700,
                letterSpacing: -1,
                color: white,
                fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          const SizedBox(height: 6),
          Text(
            '支出 $symbol${fmtMoney(sum.expense)}   ·   收入 $symbol${fmtMoney(sum.income)}',
            style: TextStyle(fontSize: 12, color: dim),
          ),
          const SizedBox(height: 20),
          Container(height: 0.6, color: faint),
          const SizedBox(height: 16),
          Text(tr('支出结构'),
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w600, color: white)),
          const SizedBox(height: 10),
          if (top.isEmpty)
            Text(tr('这期没有支出记录'), style: TextStyle(fontSize: 12, color: dim))
          else
            for (var i = 0; i < top.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              _topRow(top[i].cat?.name ?? '未分类', top[i].value, sum.expense,
                  symbol, i, white, dim, faint),
            ],
          if (d.biggest != null) ...[
            const SizedBox(height: 16),
            Container(height: 0.6, color: faint),
            const SizedBox(height: 12),
            Row(
              children: [
                Text(tr('最大单笔'), style: TextStyle(fontSize: 11, color: dim)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    d.biggest!.note.isEmpty
                        ? (store.category(d.biggest!.catId)?.name ?? '未分类')
                        : d.biggest!.note,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: white),
                  ),
                ),
                Text('$symbol${fmtMoney(store.baseOf(d.biggest))}',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: white)),
              ],
            ),
          ],
          if (insights.isNotEmpty) ...[
            const SizedBox(height: 14),
            for (final it in insights.take(2))
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Row(
                  children: [
                    Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                            color: it.warn
                                ? const Color(0xFFFF6B6B)
                                : const Color(0xFF34C759),
                            shape: BoxShape.circle)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(it.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: dim)),
                    ),
                    Text('$symbol${fmtMoney(it.amount)}',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: it.warn ? const Color(0xFFFF6B6B) : white)),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 18),
          Container(height: 0.6, color: faint),
          const SizedBox(height: 10),
          Text(tr('由有数生成 · 数据仅保存在本地'),
              style: TextStyle(fontSize: 9.5, color: dim)),
        ],
      ),
    );
  }

  Widget _topRow(String name, double value, double total, String symbol,
      int index, Color white, Color dim, Color faint) {
    final pct = total <= 0 ? 0.0 : (value / total).clamp(0.0, 1.0);
    const colors = [
      Color(0xFF0A84FF),
      Color(0xFF34C759),
      Color(0xFFFF9F0A),
      Color(0xFFAF52DE),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: white)),
            ),
            Text('$symbol${fmtMoney(value)}  ${(pct * 100).round()}%',
                style: TextStyle(
                    fontSize: 11,
                    color: dim,
                    fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: pct,
            minHeight: 4,
            backgroundColor: faint,
            valueColor: AlwaysStoppedAnimation(colors[index % colors.length]),
          ),
        ),
      ],
    );
  }
}
