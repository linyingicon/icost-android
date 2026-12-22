import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/domain/financial_health_engine.dart';
import 'package:youshu_app/features/finance_center/presentation/widgets/fin_common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/charts/charts.dart';
import 'package:youshu_app/shared/widgets/common.dart';

/// 财务健康评分（新 5 维度模型）：收支平衡 20% / 储蓄能力 20% / 负债水平 25% /
/// 现金流稳定性 15% / 资产结构 20%，满分 100。
///
/// 与既有「数据体检」的 5 项信用/账单类健康分口径不同，两套并存互不影响；
/// 每月首次打开会把当月分数写入健康分历史，用于展示评分变化趋势。
class HealthScorePage extends StatefulWidget {
  final AppController controller;
  const HealthScorePage({super.key, required this.controller});

  @override
  State<HealthScorePage> createState() => _HealthScorePageState();
}

class _HealthScorePageState extends State<HealthScorePage> {
  bool _savedThisBuild = false;

  void _persistIfChanged(HealthScoreResult r) {
    final store = widget.controller.store!;
    final hist = store.healthScoreHistory;
    final exists = hist.any((h) => '${h['month']}' == r.month && h['score'] == r.total);
    if (exists || _savedThisBuild) return;
    _savedThisBuild = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final s = widget.controller.store;
      if (!mounted || s == null) return;
      final again = s.healthScoreHistory
          .any((h) => '${h['month']}' == r.month && h['score'] == r.total);
      if (!again) {
        s.recordHealthScore(r.month, r.total, r.dimMap);
        widget.controller.commit();
      }
    });
  }

  Color _colorOf(int score) {
    if (score >= 85) return pal.green;
    if (score >= 70) return pal.tint;
    if (score >= 55) return pal.orange;
    return pal.red;
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const SizedBox.shrink();
    final r = FinancialHealthEngine.evaluate(store);
    _persistIfChanged(r);
    final history = store.healthScoreHistory;
    final prev = (() {
      for (var i = history.length - 1; i >= 0; i--) {
        final h = history[i];
        if ('${h['month']}' != r.month && h['score'] is num) {
          return h;
        }
      }
      return null;
    })();
    final prevScore = prev == null ? null : (prev['score'] as num).toInt();
    final delta = prevScore == null ? null : r.total - prevScore;
    final color = _colorOf(r.total);
    final series = [
      for (final h in history)
        if (h['score'] is num) (h['score'] as num).toDouble()
    ];

    return IcosPage(
      title: '财务健康评分',
      children: [
        finCard(
          title: '综合评分 · ${r.month}',
          subtitle: '满分 100，五个维度加权计算 · 评分模型 v${FinancialHealthEngine.version}',
          child: Column(
            children: [
              SizedBox(
                width: 128,
                height: 128,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 128,
                      height: 128,
                      child: CircularProgressIndicator(
                        value: (r.total / 100).clamp(0.0, 1.0),
                        strokeWidth: 10,
                        strokeCap: StrokeCap.round,
                        backgroundColor: pal.surfaceAlt,
                        valueColor: AlwaysStoppedAnimation<Color>(color),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${r.total}',
                            style: TextStyle(
                                fontSize: 38,
                                fontWeight: FontWeight.w800,
                                height: 1.05,
                                color: color)),
                        const SizedBox(height: 2),
                        Text(r.grade,
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: pal.secondary)),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (delta == null)
                Text('首次评分，下个月再来看看变化',
                    style: TextStyle(fontSize: 12, color: pal.secondary))
              else
                Text(
                  '较上次评分（${prevScore == null ? '—' : '${prev!['month']} · $prevScore 分'}）'
                  '${delta == 0 ? '持平' : (delta > 0 ? '上升 $delta 分' : '下降 ${-delta} 分')}',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: delta > 0
                          ? pal.green
                          : (delta < 0 ? pal.red : pal.secondary)),
                ),
              const SizedBox(height: 10),
              finMetrics([
                for (final d in r.dimensions.take(3))
                  ('${d.name}（${(d.weight * 100).round()}%）', '${d.score} 分',
                      _colorOf(d.score)),
              ]),
              const SizedBox(height: 8),
              finMetrics([
                for (final d in r.dimensions.skip(3))
                  ('${d.name}（${(d.weight * 100).round()}%）', '${d.score} 分',
                      _colorOf(d.score)),
              ]),
            ],
          ),
        ),
        finCard(
          title: '五维明细',
          subtitle: '分数越低越需要优先改善，权重代表该维度对总分的影响',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final d in r.dimensions) _dimTile(d),
            ],
          ),
        ),
        finCard(
          title: '改善建议',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < r.suggestions.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 18,
                        height: 18,
                        margin: const EdgeInsets.only(top: 1),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: pal.tint.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: Text('${i + 1}',
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: pal.tint)),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(r.suggestions[i],
                            style: TextStyle(
                                fontSize: 12.5,
                                color: pal.label,
                                height: 1.6)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        finCard(
          title: '评分趋势',
          trailing: Text('历史 ${history.length} 条',
              style: TextStyle(fontSize: 11, color: pal.secondary)),
          child: series.length < 2
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    '至少需要两个不同月份的评分才能绘制趋势；当前已记录 ${history.isEmpty ? 0 : history.length} 条。',
                    style: TextStyle(fontSize: 12, color: pal.secondary),
                  ),
                )
              : SizedBox(
                  height: 150,
                  child: TrendChart(
                    values: series,
                    labels: [
                      for (var i = 0; i < history.length; i++)
                        i == 0 || i == history.length - 1
                            ? '${history[i]['month']}'.substring(2)
                            : '',
                    ],
                    area: true,
                    height: 140,
                    color: color,
                  ),
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 30),
          child: Text(
            '${HealthScoreResult.disclaimer} 该评分由本地账本数据自动计算，与既有「数据体检」的旧版健康分口径不同。',
            style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6),
          ),
        ),
      ],
    );
  }

  Widget _dimTile(HealthDimension d) {
    final c = _colorOf(d.score);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(d.name,
                  style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: pal.label)),
              const SizedBox(width: 6),
              Text('权重 ${(d.weight * 100).round()}%',
                  style: TextStyle(fontSize: 11, color: pal.tertiary)),
              const Spacer(),
              Text('${d.score} 分',
                  style: TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700, color: c)),
            ],
          ),
          const SizedBox(height: 6),
          finBar(d.score / 100, color: c, height: 7),
          const SizedBox(height: 6),
          Text(d.detail,
              style: TextStyle(fontSize: 12, color: pal.secondary, height: 1.5)),
          const SizedBox(height: 2),
          Text('计算规则：${d.rule}',
              style: TextStyle(fontSize: 10.5, color: pal.tertiary, height: 1.5)),
        ],
      ),
    );
  }
}