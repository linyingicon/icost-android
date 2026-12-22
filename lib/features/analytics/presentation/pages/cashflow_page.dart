import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/domain/cashflow_forecast.dart';
import 'package:youshu_app/features/finance_center/presentation/widgets/fin_common.dart';
import 'package:youshu_app/shared/widgets/charts/charts.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 未来现金流预测（升级版）：7 / 30 / 60 / 90 天余额预测。
///
/// 纳入周期性收支、分期付款、信用卡还款、贷款还款、已确认待结算账单，
/// 并单独标出「预测性」的订阅续费；逐日展示预计余额，余额可能为负时给出提醒。
class CashflowPage extends StatefulWidget {
  final AppController controller;
  const CashflowPage({super.key, required this.controller});

  @override
  State<CashflowPage> createState() => _CashflowPageState();
}

class _CashflowPageState extends State<CashflowPage> {
  int _days = 30;
  bool _showDays = false;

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

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const Scaffold(body: SizedBox.shrink());
    final f = CashflowForecastService.build(store, days: _days);

    return IcosPage(
      title: '现金流预测',
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Align(
            alignment: Alignment.centerLeft,
            child: icosSegmented(
              const [('7', '7 天'), ('30', '30 天'), ('60', '60 天'), ('90', '90 天')],
              '$_days',
              (v) => setState(() => _days = int.parse(v)),
            ),
          ),
        ),
        if (f.hasGapWarning) _gapBanner(store, f),
        finCard(
          title: '未来 $_days 天资金概览',
          subtitle: '期初余额 = 当前可用流动资金（不含信用卡 / 应收应付）',
          trailing: TextButton(
            onPressed: () {
              store.recordCashflowForecast(CashflowForecastService.snapshotOf(f));
              widget.controller.commit();
              showAppToast(context, '已保存本次预测快照');
            },
            child: Text(tr('保存预测'), style: const TextStyle(fontSize: 12)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              finMetrics([
                ('期初可用余额', finAmt(store, f.startBalance), null),
                (
                  '期末预计余额',
                  finAmt(store, f.endBalance),
                  f.endBalance < 0 ? pal.red : pal.label
                ),
                (
                  '期间最低余额',
                  finAmt(store, f.minBalance),
                  f.minBalance < 0 ? pal.red : pal.label
                ),
              ]),
              const SizedBox(height: 10),
              Container(height: 0.5, color: pal.separator),
              const SizedBox(height: 10),
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  _kv('确定性流入', finAmt(store, f.confirmedIn), pal.green),
                  _kv('确定性流出', finAmt(store, f.confirmedOut), pal.red),
                  if (f.predictedOut > 0.004)
                    _kv('预测性流出（订阅）', finAmt(store, f.predictedOut), pal.orange),
                ],
              ),
              if (f.minDate != null) ...[
                const SizedBox(height: 8),
                Text(
                  '余额最低点：${dateKey(f.minDate!)}（${finAmt(store, f.minBalance)}）',
                  style: TextStyle(fontSize: 11.5, color: pal.secondary),
                ),
              ],
            ],
          ),
        ),
        finCard(
          title: '预计余额走势',
          subtitle: '实线 = 计入全部事件（含预测性订阅续费）',
          child: _balanceChart(store, f),
        ),
        finCard(
          title: '账单明细（${f.events.length} 项）',
          subtitle: '确定性 = 合同 / 账单 / 周期规则已确定；预测性 = 订阅续费尚未实际扣款',
          child: f.events.isEmpty
              ? emptyState(
                  icon: Icons.event_available_outlined,
                  title: '未来 $_days 天没有计划账单',
                  text: '周期账单、分期、信用卡还款、贷款还款与待结算账单会出现在这里',
                  pad: 22,
                )
              : Column(
                  children: [
                    for (final e in f.events) _eventRow(store, e),
                  ],
                ),
        ),
        finCard(
          title: '逐日预计余额',
          trailing: TextButton(
            onPressed: () => setState(() => _showDays = !_showDays),
            child: Text(tr(_showDays ? '收起' : '展开'),
                style: const TextStyle(fontSize: 12)),
          ),
          child: _showDays
              ? Column(
                  children: [
                    for (final d in f.dayList)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 86,
                              child: Text(
                                '${d.date.month.toString().padLeft(2, '0')}-${d.date.day.toString().padLeft(2, '0')}'
                                ' ${_weekday(d.date)}',
                                style: TextStyle(
                                    fontSize: 12, color: pal.secondary),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                d.events.isEmpty
                                    ? '—'
                                    : d.events
                                        .map((e) => e.title)
                                        .take(2)
                                        .join('、'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 12, color: pal.label),
                              ),
                            ),
                            Text(
                              finAmt(store, d.balanceAfter),
                              style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: d.balanceAfter < 0
                                      ? pal.red
                                      : pal.label),
                            ),
                          ],
                        ),
                      ),
                  ],
                )
              : Text(
                  '点击右上角「展开」查看未来 $_days 天每一天的预计余额（默认收起，避免页面过长）。',
                  style: TextStyle(fontSize: 12, color: pal.secondary),
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 30),
          child: Text(
            tr('预测只基于已登记的计划与已确认账单，不代表实际发生额；预测性订阅不会自动记账，'
                '只有在订阅管理里开启「到期自动记账」或手动点「立即扣款」才会生成真实流水。'),
            style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6),
          ),
        ),
      ],
    );
  }

  String _weekday(DateTime d) =>
      const ['一', '二', '三', '四', '五', '六', '日'][d.weekday - 1];

  Widget _kv(String k, String v, Color c) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text('$k ', style: TextStyle(fontSize: 11.5, color: pal.secondary)),
          Text(v,
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w600, color: c)),
        ],
      );

  Widget _gapBanner(store, CashflowForecast f) {
    final confirmed = f.hasConfirmedGap;
    final date = confirmed ? f.firstConfirmedGapDate! : f.firstGapDate!;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: pal.red.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, size: 18, color: pal.red),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              confirmed
                  ? '资金缺口提醒：仅按确定性账单，${dateKey(date)} 预计余额将变为 '
                      '${finAmt(store, f.minBalance)}，最大缺口 ${finAmt(store, f.gapAmount)}。'
                      '请提前准备资金或调整支出。'
                  : '余额提醒：计入预测性订阅续费后，${dateKey(date)} 预计余额可能变为负数'
                      '（最低 ${finAmt(store, f.minBalance)}）。若届时取消或推迟部分订阅可避免；'
                      '仅按确定性账单暂时不会缺口。',
              style: TextStyle(fontSize: 12, color: pal.red, height: 1.55),
            ),
          ),
        ],
      ),
    );
  }

  Widget _balanceChart(store, CashflowForecast f) {
    final dayList = f.dayList;
    if (dayList.length < 2) {
      return emptyState(
          icon: Icons.show_chart, title: '天数太少', text: '至少选择 7 天', pad: 16);
    }
    final values = [for (final d in dayList) d.balanceAfter];
    final step = (dayList.length / 5).round().clamp(1, 999);
    final labels = <String>[
      for (var i = 0; i < dayList.length; i++)
        i % step == 0 || i == dayList.length - 1
            ? '${dayList[i].date.month}/${dayList[i].date.day}'
            : ''
    ];
    return SizedBox(
      height: 170,
      child: TrendChart(
          values: values,
          labels: labels,
          area: true,
          height: 160,
          color: pal.tint),
    );
  }

  Widget _eventRow(store, CashflowEvent e) {
    final confirmed = e.certainty == CashflowCertainty.confirmed;
    final kindLabel = CashflowForecastService.kindLabels[e.kind] ?? e.kind;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 52,
            child: Text(
              '${e.date.month.toString().padLeft(2, '0')}-${e.date.day.toString().padLeft(2, '0')}',
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: pal.label),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.title,
                    style: TextStyle(fontSize: 13, color: pal.label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    finBadge(kindLabel, color: pal.tint),
                    finBadge(confirmed ? '确定性' : '预测性',
                        color: confirmed ? pal.green : pal.orange),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            finAmt(store, e.amount, signed: true),
            style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: e.isIncome ? pal.green : pal.red),
          ),
        ],
      ),
    );
  }
}