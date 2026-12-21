import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 数据体检：检查重复 ID、孤儿账户、无效账本、转账缺失等一致性问题。
class HealthPage extends StatefulWidget {
  final AppController controller;

  const HealthPage({super.key, required this.controller});

  @override
  State<HealthPage> createState() => _HealthPageState();
}

class _HealthPageState extends State<HealthPage> {
  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const Scaffold(body: SizedBox.shrink());
    final issues = store.healthCheck();

    return IcosPage(
      title: '数据体检',
      children: [
        if (issues.isEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(18, 22, 18, 22),
            decoration: BoxDecoration(
                color: pal.surface, borderRadius: BorderRadius.circular(20)),
            child: Column(
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: pal.green.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.check_rounded, size: 28, color: pal.green),
                ),
                const SizedBox(height: 12),
                Text(tr('数据正常'),
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: pal.label)),
                const SizedBox(height: 6),
                Text(tr('账单、账户、账本和转账关系都检查通过。'),
                    style: TextStyle(fontSize: 11.5, color: pal.secondary)),
              ],
            ),
          )
        else ...[
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            decoration: BoxDecoration(
                color: pal.surface, borderRadius: BorderRadius.circular(20)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('发现 ${issues.length} 项待处理',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: pal.label)),
                const SizedBox(height: 4),
                Text(tr('建议先在「导入 / 导出」里备份数据，再逐项处理。'),
                    style: TextStyle(fontSize: 11, color: pal.secondary)),
                const SizedBox(height: 10),
                for (var i = 0; i < issues.length; i++) ...[
                  if (i > 0)
                    Divider(
                        height: 18,
                        color: pal.separator.withValues(alpha: 0.6)),
                  _issueRow(issues[i]),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: pal.surfaceAlt,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, size: 15, color: pal.tertiary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('体检只读不改账单；发现问题建议先备份，再到账单页手动修正或删除。'),
                  style:
                      TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _issueRow(HealthIssue issue) {
    final tone = issue.level == 'high'
        ? pal.red
        : issue.level == 'mid'
            ? pal.orange
            : pal.secondary;
    final tag = issue.level == 'high'
        ? '严重'
        : issue.level == 'mid'
            ? '中等'
            : '轻微';
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(issue.label,
              style: TextStyle(fontSize: 12.5, color: pal.label)),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: tone.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(tag,
              style: TextStyle(
                  fontSize: 10, fontWeight: FontWeight.w600, color: tone)),
        ),
      ],
    );
  }
}
