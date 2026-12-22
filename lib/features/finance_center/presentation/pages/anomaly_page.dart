import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/domain/anomaly_detector.dart';
import 'package:youshu_app/features/finance_center/presentation/widgets/fin_common.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/common.dart';

/// 消费异常检测：大额消费、疑似重复消费、周期支出上涨、分类支出激增。
///
/// 完全基于本地账本规则的确定性检测（不调用云端模型），阈值可在页面内调整；
/// 每条异常可标记「正常」或「确认异常」，标记结果持久化并跨次检测保留。
class AnomalyPage extends StatefulWidget {
  final AppController controller;
  const AnomalyPage({super.key, required this.controller});

  @override
  State<AnomalyPage> createState() => _AnomalyPageState();
}

class _AnomalyPageState extends State<AnomalyPage> {
  String _type = 'all';

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const SizedBox.shrink();
    final all = AnomalyDetector.detect(store);
    final shown = all.where((f) {
      switch (_type) {
        case 'large':
          return f.type == AnomalyType.large;
        case 'duplicate':
          return f.type == AnomalyType.duplicate;
        case 'periodicIncrease':
          return f.type == AnomalyType.periodicIncrease;
        case 'categorySpike':
          return f.type == AnomalyType.categorySpike;
        case 'abnormal':
          return f.markedAbnormal;
        default:
          return true;
      }
    }).toList();
    final highCount = all.where((f) => f.level == 'high').length;
    final confirmed = all.where((f) => f.markedAbnormal).length;

    return IcosPage(
      title: '消费异常检测',
      actions: [
        tabAction(Icons.tune, () => _configSheet(context)),
      ],
      children: [
        const SizedBox(height: 2),
        finCard(
          title: '检测概览',
          trailing: Text('阈值可在右上角调整',
              style: TextStyle(fontSize: 11, color: pal.secondary)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              finMetrics([
                ('发现异常', '${all.length} 条', all.isEmpty ? null : pal.label),
                ('高风险', '$highCount 条', highCount > 0 ? pal.red : null),
                ('已确认异常', '$confirmed 条', confirmed > 0 ? pal.orange : null),
              ]),
              const SizedBox(height: 8),
              Text(
                '检测口径：单笔支出 ≥ 大额阈值；同金额、时间接近的疑似重复；'
                '周期账单环比涨幅超阈值；某分类月支出环比涨幅超阈值（样本充足时）。',
                style: TextStyle(fontSize: 11, color: pal.secondary, height: 1.55),
              ),
            ],
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in const [
              ('all', '全部'),
              ('large', '大额消费'),
              ('duplicate', '疑似重复'),
              ('periodicIncrease', '周期上涨'),
              ('categorySpike', '分类激增'),
              ('abnormal', '已确认异常'),
            ])
              pillChip(
                label: t.$2,
                selected: _type == t.$1,
                onTap: () => setState(() => _type = t.$1),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (shown.isEmpty)
          emptyState(
            icon: Icons.verified_outlined,
            title: all.isEmpty ? '暂未发现消费异常' : '该分类下暂无异常',
            text: all.isEmpty
                ? '继续记账，系统会在出现大额消费、疑似重复或支出激增时提醒你'
                : '切换上方筛选查看其他类型',
            pad: 28,
          )
        else
          for (final f in shown) _findingCard(store, f),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 30),
          child: Text(
            tr('异常检测是本地规则提醒，不是事实认定；标记为「正常」的条目会保留一个「正常」标签，'
                '标记为「确认异常」的条目可在筛选「已确认异常」中集中查看。'),
            style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6),
          ),
        ),
      ],
    );
  }

  Widget _findingCard(Store store, AnomalyFinding f) {
    final high = f.level == 'high';
    final levelColor = high ? pal.red : pal.orange;
    final markColor = f.markedNormal
        ? pal.green
        : (f.markedAbnormal ? pal.red : pal.tertiary);
    return finCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: levelColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(
                    switch (f.type) {
                      AnomalyType.large => Icons.payments_outlined,
                      AnomalyType.duplicate => Icons.copy_all_outlined,
                      AnomalyType.periodicIncrease => Icons.trending_up,
                      AnomalyType.categorySpike => Icons.bar_chart_outlined,
                    },
                    size: 18,
                    color: levelColor),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(f.title,
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: pal.label)),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        finBadge(AnomalyDetector.typeLabel(f.type), color: pal.tint),
                        finBadge(high ? '高风险' : '中风险', color: levelColor),
                        finBadge(f.date, color: pal.secondary),
                        if (f.mark != null)
                          finBadge(f.markedNormal ? '已标记：正常' : '已确认：异常',
                              color: markColor),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Text(finAmt(store, f.amount),
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: high ? pal.red : pal.label)),
            ],
          ),
          const SizedBox(height: 8),
          Text(f.reason,
              style: TextStyle(fontSize: 12, color: pal.secondary, height: 1.55)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _markBtn(
                  label: '标记正常',
                  active: f.markedNormal,
                  color: pal.green,
                  onTap: () {
                    if (f.markedNormal) {
                      store.clearAnomalyMark(f.key);
                    } else {
                      store.markAnomaly(f.key, 'normal');
                    }
                    widget.controller.commit();
                    setState(() {});
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _markBtn(
                  label: '确认异常',
                  active: f.markedAbnormal,
                  color: pal.red,
                  onTap: () {
                    if (f.markedAbnormal) {
                      store.clearAnomalyMark(f.key);
                    } else {
                      store.markAnomaly(f.key, 'abnormal');
                    }
                    widget.controller.commit();
                    setState(() {});
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _markBtn({
    required String label,
    required bool active,
    required Color color,
    required VoidCallback onTap,
  }) =>
      Pressable(
        onTap: onTap,
        child: Container(
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? color.withValues(alpha: 0.16) : pal.surfaceAlt,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            active ? '取消标记' : label,
            style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: active ? color : pal.secondary),
          ),
        ),
      );

  Future<void> _configSheet(BuildContext context) async {
    final store = widget.controller.store!;
    final cfg = store.anomalyConfig;
    final largeCtl = TextEditingController(text: '${cfg['largeAmountYuan'] ?? 1000}');
    final hoursCtl = TextEditingController(text: '${cfg['duplicateWindowHours'] ?? 48}');
    final dupMinCtl = TextEditingController(text: '${cfg['duplicateMinYuan'] ?? 20}');
    final periodicCtl = TextEditingController(text: '${cfg['periodicIncreasePct'] ?? 20}');
    final catCtl = TextEditingController(text: '${cfg['categoryIncreasePct'] ?? 50}');

    await showFinSheet<void>(context, title: '检测阈值', builder: (ctx) {
      Widget field(String label, TextEditingController ctl, String hint) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              finFormLabel(label),
              finTextField(ctl,
                  hint: hint,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true)),
            ],
          );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          finNote('阈值保存在本地设置中，修改后立即对下一次检测生效。金额单位为元，涨幅单位为 %。'),
          field('大额消费阈值（元）', largeCtl, '1000'),
          field('重复消费时间窗口（小时）', hoursCtl, '48'),
          field('参与查重的最小金额（元）', dupMinCtl, '20'),
          field('周期支出涨幅阈值（%）', periodicCtl, '20'),
          field('分类支出环比涨幅阈值（%）', catCtl, '50'),
          finSheetActions(ctx, okText: '保存阈值', onOk: () {
            final large = inputDouble(largeCtl.text);
            final hours = inputDouble(hoursCtl.text);
            final dupMin = inputDouble(dupMinCtl.text);
            final periodic = inputDouble(periodicCtl.text);
            final cat = inputDouble(catCtl.text);
            if (large <= 0 || hours <= 0 || dupMin < 0 || periodic <= 0 || cat <= 0) {
              showAppToast(context, '请输入有效的正数阈值');
              return;
            }
            store
              ..setAnomalyConfig('largeAmountYuan', large)
              ..setAnomalyConfig('duplicateWindowHours', hours.round())
              ..setAnomalyConfig('duplicateMinYuan', dupMin)
              ..setAnomalyConfig('periodicIncreasePct', periodic)
              ..setAnomalyConfig('categoryIncreasePct', cat);
            widget.controller.commit();
            setState(() {});
            Navigator.pop(ctx);
            showAppToast(context, '阈值已保存');
          }),
        ],
      );
    });
    largeCtl.dispose();
    hoursCtl.dispose();
    dupMinCtl.dispose();
    periodicCtl.dispose();
    catCtl.dispose();
  }
}