import 'package:flutter/material.dart';

import 'package:youshu_app/features/assets/domain/entities/allocation.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/charts/charts.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 财务健康详情页：未评分时给出「还差几步」的引导，已评分时展示分数与五项维度。
/// 替代原来内容过少的底部弹层，避免空荡荡地浮在屏幕底部。
class FinancialHealthPage extends StatelessWidget {
  final Store store;
  final Map<String, dynamic> health;

  const FinancialHealthPage(
      {super.key, required this.store, required this.health});

  int? get _score => health['score'] as int?;

  String get _grade {
    final s = _score;
    if (s == null) return '数据不足';
    if (s >= 85) return '优秀';
    if (s >= 70) return '良好';
    if (s >= 55) return '一般';
    return '待改善';
  }

  Color get _tone {
    final s = _score;
    if (s == null) return pal.secondary;
    return s >= 80
        ? pal.green
        : s >= 65
            ? pal.tint
            : s >= 50
                ? pal.orange
                : pal.red;
  }

  @override
  Widget build(BuildContext context) {
    final items = (health['items'] as List?) ?? const [];
    final advice = '${health['advice'] ?? ''}'.trim();
    return IcosPage(
      title: '财务健康',
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 40),
      children: [
        _hero(advice),
        if (_score == null) _todoCard() else _dimensionCard(items),
        _tipsCard(advice, items.isNotEmpty),
        Padding(
          padding: const EdgeInsets.fromLTRB(26, 18, 26, 0),
          child: Text(
            tr('评分按近 3 个月收支、负债、预算和应急金综合计算，每月更新。'),
            style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6),
          ),
        ),
        // 资产配置（原独立入口，已并入财务健康）
        const SizedBox(height: 22),
        _allocationSection(store),
      ],
    );
  }

  /// 资产配置：占比环 + 分类占比 + 再平衡建议，合并自原资产配置页。
  Widget _allocationSection(Store store) {
    final symbol = symbolOf(store.baseCurrency());
    final result = AssetAllocation.compute(store);
    final advice = AssetAllocation.advice(result);
    final hidden = store.state.hideAmounts;
    final sections = result.slices
        .map((s) => DonutSection(s.label, s.value, _colorOf(s.key)))
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        groupTitle('资产配置'),
        if (result.total <= 0)
          emptyState(
            icon: Icons.pie_chart_outline,
            title: '暂无可分析的资产',
            text: '添加账户并记入余额后，这里会显示配置占比',
          )
        else ...[
          _card(
            title: '占比概览',
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Center(
                    child: DonutChart(
                      sections: sections,
                      size: 178,
                      thickness: 20,
                      centerTop: '净资产',
                      centerBottom:
                          hidden ? '****' : '$symbol${fmtMoney(result.net)}',
                    ),
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 10, 0, 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _mini(
                          '总资产',
                          hidden
                              ? '****'
                              : '$symbol${fmtMoney(result.assets)}'),
                      _mini(
                          '总负债',
                          hidden ? '****' : '$symbol${fmtMoney(result.debts)}',
                          pal.red),
                      _mini('账户数', '${store.state.accounts.length}'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _card(
            title: '分类占比',
            child: Column(
              children: [
                for (final s in result.slices)
                  _sliceRow(s, result.total, symbol, hidden),
              ],
            ),
          ),
          _card(
            title: '再平衡建议',
            child: advice.isEmpty
                ? Row(
                    children: [
                      Icon(Icons.check_circle_outline,
                          size: 16, color: pal.posGreen),
                      const SizedBox(width: 8),
                      Text(tr('资产结构较均衡，暂无调整建议'),
                          style: TextStyle(fontSize: 12, color: pal.secondary)),
                    ],
                  )
                : Column(
                    children: [
                      for (final a in advice)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.lightbulb_outline,
                                  size: 16, color: pal.orange),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(a,
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: pal.label,
                                        height: 1.4)),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(26, 8, 26, 0),
            child: Text(
              tr('占比按折算后金额算，负债按未还金额单列；隐藏/不计净资产账户不参与。'),
              style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6),
            ),
          ),
        ],
      ],
    );
  }

  Color _colorOf(String key) {
    switch (key) {
      case 'fund':
        return pal.tint;
      case 'invest':
        return pal.blueSoft;
      case 'recharge':
        return pal.orange;
      case 'debt':
        return pal.red;
      case 'points':
        return pal.tertiary;
      default:
        return pal.secondary;
    }
  }

  Widget _sliceRow(
      AllocationSlice s, double total, String symbol, bool hidden) {
    final pct = total > 0 ? s.value / total : 0.0;
    return Padding(
      padding: const EdgeInsets.only(top: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                    color: _colorOf(s.key),
                    borderRadius: BorderRadius.circular(3)),
              ),
              const SizedBox(width: 9),
              Text(s.label, style: TextStyle(fontSize: 12.5, color: pal.label)),
              const SizedBox(width: 6),
              Text('${s.count} 个',
                  style: TextStyle(fontSize: 10.5, color: pal.tertiary)),
              const Spacer(),
              Text(hidden ? '****' : '$symbol${fmtMoney(s.value)}',
                  style: TextStyle(fontSize: 12, color: pal.label)),
              const SizedBox(width: 8),
              SizedBox(
                width: 42,
                child: Text('${(pct * 100).toStringAsFixed(1)}%',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 12, color: pal.secondary)),
              ),
            ],
          ),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: pct.clamp(0.0, 1.0),
              minHeight: 5,
              backgroundColor: pal.track,
              valueColor: AlwaysStoppedAnimation<Color>(_colorOf(s.key)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _mini(String label, String value, [Color? color]) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 10.5, color: pal.secondary)),
            const SizedBox(height: 3),
            Text(value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: color ?? pal.label)),
          ],
        ),
      );

  Widget _hero(String advice) {
    final tone = _tone;
    final score = _score;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tone.withValues(alpha: 0.16), pal.surface],
        ),
        border: Border.all(color: tone.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 104,
            height: 104,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 104,
                  height: 104,
                  child: CircularProgressIndicator(
                    value: score == null ? 0 : (score / 100).clamp(0.0, 1.0),
                    strokeWidth: 9,
                    strokeCap: StrokeCap.round,
                    backgroundColor: tone.withValues(alpha: 0.14),
                    valueColor: AlwaysStoppedAnimation<Color>(tone),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(score == null ? '—' : '$score',
                        style: TextStyle(
                            fontSize: 30,
                            height: 1.1,
                            fontWeight: FontWeight.w800,
                            color: tone)),
                    Text(score == null ? '待评分' : '分',
                        style: TextStyle(fontSize: 10.5, color: pal.secondary)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: tone.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(_grade,
                      style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: tone)),
                ),
                const SizedBox(height: 8),
                Text(score == null ? '还没有足够数据' : '近 3 个月综合评分',
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: pal.label)),
                const SizedBox(height: 6),
                Text(
                  advice.isEmpty
                      ? '记账越完整，评分越准确。'
                      : (score == null ? advice : '继续保持，关注下方各维度变化。'),
                  style: TextStyle(
                      fontSize: 11, color: pal.secondary, height: 1.55),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 未评分：用清单告诉用户还差什么，比一句"暂无评分"更有方向感
  Widget _todoCard() {
    final inc = store.summaryOf(store.recordsForMonth(nowMonth())).income;
    final validMonths = (health['validMonths'] as int?) ?? 0;
    final budget = store.state.budget.monthly;
    final steps = <List<dynamic>>[
      ['记录本月收入', inc > 0],
      ['累计一个完整月的收支', validMonths > 0],
      ['设置月度预算', budget > 0],
    ];
    return _card(
      title: '评分还差这几步',
      child: Column(
        children: [
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 4 : 14),
              child: Row(
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: (steps[i][1] as bool)
                          ? pal.green.withValues(alpha: 0.14)
                          : pal.surfaceAlt,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      (steps[i][1] as bool)
                          ? Icons.check_rounded
                          : Icons.circle,
                      size: (steps[i][1] as bool) ? 14 : 7,
                      color: (steps[i][1] as bool) ? pal.green : pal.tertiary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('${steps[i][0]}',
                        style: TextStyle(
                            fontSize: 13,
                            color: (steps[i][1] as bool)
                                ? pal.label
                                : pal.secondary)),
                  ),
                  Text((steps[i][1] as bool) ? '已完成' : '未完成',
                      style: TextStyle(
                          fontSize: 10.5,
                          color: (steps[i][1] as bool)
                              ? pal.green
                              : pal.tertiary)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// 已评分：五项维度，每行带图标、进度和数值
  Widget _dimensionCard(List items) {
    final meta = <String, List<dynamic>>{
      '储蓄率': [Icons.savings_outlined, pal.green],
      '支出率': [Icons.pie_chart_outline, pal.orange],
      '负债/年收入': [Icons.credit_card, pal.red],
      '预算遵守': [Icons.track_changes_outlined, pal.tint],
      '应急金': [Icons.shield_outlined, const Color(0xFFAF52DE)],
    };
    final map = <String, Map>{
      for (final it in items) '${(it as Map)['k']}': it,
    };
    return _card(
      title: '评分维度',
      child: Column(
        children: [
          for (final k in meta.keys)
            Padding(
              padding: EdgeInsets.only(top: k == meta.keys.first ? 4 : 16),
              child: _dimensionRow(
                name: k,
                icon: meta[k]![0] as IconData,
                color: meta[k]![1] as Color,
                value: map[k] == null ? '暂无数据' : '${map[k]!['v']}',
                score: map[k] == null ? null : (map[k]!['s'] as num).toInt(),
              ),
            ),
        ],
      ),
    );
  }

  Widget _dimensionRow({
    required String name,
    required IconData icon,
    required Color color,
    required String value,
    required int? score,
  }) {
    final pct = score == null ? 0.0 : (score.clamp(0, 100) / 100).toDouble();
    final tone = score == null
        ? pal.tertiary
        : score >= 80
            ? pal.green
            : score >= 60
                ? pal.orange
                : pal.red;
    return Row(
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 16, color: color),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(name,
                      style: TextStyle(fontSize: 12.5, color: pal.label)),
                  const Spacer(),
                  Text(value,
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: score == null ? pal.tertiary : tone)),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: pct,
                  minHeight: 5,
                  backgroundColor: pal.surfaceAlt,
                  valueColor: AlwaysStoppedAnimation<Color>(score == null
                      ? pal.tertiary.withValues(alpha: 0.35)
                      : tone),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tipsCard(String advice, bool hasItems) {
    final tip = advice.isNotEmpty ? advice : '保持每月记账完整、控制负债占比，评分会逐步提升。';
    return _card(
      title: '建议',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: pal.tint.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.lightbulb_outline, size: 16, color: pal.tint),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(tip,
                style:
                    TextStyle(fontSize: 12, color: pal.secondary, height: 1.6)),
          ),
        ],
      ),
    );
  }

  Widget _card({required String title, required Widget child}) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600, color: pal.label)),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}
