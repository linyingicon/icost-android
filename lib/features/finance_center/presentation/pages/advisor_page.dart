import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/finance_center/domain/financial_advisor.dart';
import 'package:youshu_app/features/finance_center/presentation/widgets/fin_common.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';

/// AI 财务顾问：基于本地真实账本数据生成结构化的财务洞察（收入结构 / 支出结构 /
/// 储蓄 / 负债 / 应急金 / 订阅 / 消费习惯 / 预算）与数据问答。
///
/// 所有结论均由本地统计规则计算并附带数据依据，不接入外部大模型、不编造数据；
/// 未匹配到问答意图时明确告知，并提示可以问什么。
class AdvisorPage extends StatefulWidget {
  final AppController controller;
  const AdvisorPage({super.key, required this.controller});

  @override
  State<AdvisorPage> createState() => _AdvisorPageState();
}

class _AdvisorPageState extends State<AdvisorPage> {
  final _qCtl = TextEditingController();
  final List<AdvisorAnswer> _answers = [];
  bool _expandedInsights = false;

  @override
  void dispose() {
    _qCtl.dispose();
    super.dispose();
  }

  void _ask([String? preset]) {
    final store = widget.controller.store;
    if (store == null) return;
    final q = (preset ?? _qCtl.text).trim();
    if (q.isEmpty) {
      showAppToast(context, '请输入你想了解的财务问题');
      return;
    }
    final a = FinancialAdvisor.ask(store, q);
    setState(() {
      _answers.insert(0, a);
      if (preset == null) _qCtl.clear();
    });
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const SizedBox.shrink();
    final report = FinancialAdvisor.analyze(store);
    final insights = _expandedInsights ? report.insights : report.insights.take(4).toList();

    return IcosPage(
      title: 'AI 财务顾问',
      children: [
        finCard(
          title: '财务概览',
          subtitle: '基于本地账本真实数据自动分析 · 非投资建议',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(report.overview,
                  style: TextStyle(
                      fontSize: 13, color: pal.label, height: 1.6)),
              if (report.quickStats.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in report.quickStats)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: pal.surfaceAlt,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(s,
                            style: TextStyle(
                                fontSize: 11.5, color: pal.secondary)),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        finCard(
          title: '智能洞察（${report.insights.length}）',
          trailing: report.insights.length > 4
              ? TextButton(
                  onPressed: () =>
                      setState(() => _expandedInsights = !_expandedInsights),
                  child: Text(tr(_expandedInsights ? '收起' : '展开全部'),
                      style: const TextStyle(fontSize: 12)),
                )
              : null,
          child: report.insights.isEmpty
              ? emptyState(
                  icon: Icons.lightbulb_outline,
                  title: '暂无足够数据生成洞察',
                  text: '记录几笔收支后再来看看',
                  pad: 20,
                )
              : Column(
                  children: [
                    for (final i in insights) _insightTile(i),
                  ],
                ),
        ),
        finCard(
          title: '问问顾问',
          subtitle: '回答只引用账本中的真实数字；不知道的会直接说明',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _qCtl,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _ask(),
                      decoration: appInputDecoration(
                          hintText: '例如：我每个月能存多少钱？'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Pressable(
                    onTap: _ask,
                    child: Container(
                      height: 44,
                      width: 56,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: pal.tint,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.send_rounded,
                          size: 18, color: Colors.white),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final q in FinancialAdvisor.sampleQuestions.take(6))
                    pillChip(label: q, onTap: () => _ask(q)),
                ],
              ),
              if (_answers.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final a in _answers.take(8)) _answerCard(a),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 30),
          child: Text(
            tr('AI 财务顾问是本地规则引擎：不联网、不调用外部大模型、不上传任何账本数据。'
                '分析结论与建议仅供个人财务管理参考，不构成投资、信贷或税务建议。'),
            style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6),
          ),
        ),
      ],
    );
  }

  Widget _insightTile(AdvisorInsight i) {
    final c = i.severity == 'high'
        ? pal.red
        : (i.severity == 'medium' ? pal.orange : pal.tint);
    final label = i.severity == 'high'
        ? '重要'
        : (i.severity == 'medium' ? '关注' : '提示');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: pal.surfaceAlt.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              finBadge(label, color: c),
              const SizedBox(width: 6),
              finBadge(i.category, color: pal.secondary),
              const Spacer(),
            ],
          ),
          const SizedBox(height: 6),
          Text(i.title,
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: pal.label)),
          const SizedBox(height: 4),
          Text(i.detail,
              style: TextStyle(
                  fontSize: 12, color: pal.secondary, height: 1.55)),
          const SizedBox(height: 6),
          Text('建议：${i.suggestion}',
              style: TextStyle(
                  fontSize: 12, color: pal.label, height: 1.55)),
          if (i.evidence.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('数据依据：${i.evidence.join('；')}',
                style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.5)),
          ],
        ],
      ),
    );
  }

  Widget _answerCard(AdvisorAnswer a) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: pal.tint.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('问：${a.question}',
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: pal.label)),
              ),
              if (!a.matched) finBadge('未匹配到账本数据', color: pal.orange),
            ],
          ),
          const SizedBox(height: 6),
          Text(a.answer,
              style: TextStyle(
                  fontSize: 12.5, color: pal.label, height: 1.6)),
          if (a.dataPoints.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (final p in a.dataPoints)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text('· $p',
                    style: TextStyle(fontSize: 11.5, color: pal.secondary)),
              ),
          ],
        ],
      ),
    );
  }
}