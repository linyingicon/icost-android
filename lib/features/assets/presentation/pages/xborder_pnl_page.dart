import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/features/records/presentation/pages/record_detail_page.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 换汇盈亏总账：汇总所有「香港→内地」回程的人民币投入、到账与累计盈亏。
/// 复用 Store.crossBorderPnlLedger 的口径，和单笔详情页的往返损益保持一致。
class XborderPnlPage extends StatelessWidget {
  final AppController controller;
  const XborderPnlPage({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final store = controller.store;
    if (store == null) {
      return Scaffold(
          body: Center(
              child: appStateView(
                  state: AppViewState.loading, message: '正在载入账本…')));
    }
    final ledger = store.crossBorderPnlLedger();
    final hide = store.state.hideAmounts;
    String money(double v) => hide ? '****' : fmtMoney(v);
    final flat = ledger.diff.abs() < 0.005;
    final win = ledger.diff > 0;
    final tone = flat ? pal.secondary : (win ? pal.red : pal.green);

    return IcosPage(
      title: '换汇盈亏总账',
      subtitle: '港币往返 · 人民币口径',
      children: [
        const SizedBox(height: 6),
        // 总览卡：累计投入 / 到账 / 盈亏
        card([
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('累计盈亏'),
                    style: TextStyle(fontSize: 12, color: pal.secondary)),
                const SizedBox(height: 4),
                Text(
                  ledger.isEmpty
                      ? '—'
                      : flat
                          ? '¥0.00'
                          : '${win ? '+' : '-'}¥${money(ledger.diff.abs())}'
                              '（${win ? '+' : '-'}${ledger.diffPct.abs().toStringAsFixed(2)}%）',
                  style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                      color: ledger.isEmpty ? pal.tertiary : tone),
                ),
              ],
            ),
          ),
          _kv(
              '累计去程投入',
              Text('¥ ${money(ledger.spentCny)}',
                  style: TextStyle(fontSize: 14, color: pal.label))),
          _kv(
              '累计转回港币',
              Text('HK\$ ${money(ledger.usedHkd)}',
                  style: TextStyle(fontSize: 14, color: pal.label))),
          _kv(
              '累计到账人民币',
              Text('¥ ${money(ledger.receivedCny)}',
                  style: TextStyle(fontSize: 14, color: pal.label))),
        ]),
        const SizedBox(height: 18),
        if (ledger.isEmpty)
          emptyState(icon: Icons.swap_horiz, title: '还没有香港转回内地的回程账单', pad: 48)
        else ...[
          groupTitle('每笔往返（${ledger.trips.length}）'),
          for (final trip in ledger.trips)
            _tripRow(context, store, trip, money),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text(
              tr('投入按去程实际汇率加权折算；部分转回按占比计入。'
                  '红=汇率上赚，绿=汇率损失。'),
              style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.5),
            ),
          ),
        ],
      ],
    );
  }

  Widget _tripRow(BuildContext context, Store store, CrossBorderRoundTrip trip,
      String Function(double) money) {
    final flat = trip.diff.abs() < 0.005;
    final win = trip.diff > 0;
    final tone = flat ? pal.secondary : (win ? pal.red : pal.green);
    final date = trip.inbound.date.length >= 10
        ? trip.inbound.date.substring(0, 10)
        : trip.inbound.date;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => RecordDetailPage(
              controller: controller, recordId: trip.inbound.id))),
      child: card([
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Row(children: [
            Icon(Icons.swap_horiz, size: 15, color: pal.tint),
            const SizedBox(width: 6),
            Text(date, style: TextStyle(fontSize: 12.5, color: pal.secondary)),
            if (trip.multi)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                      color: pal.tint.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6)),
                  child: Text('${trip.outbounds.length} 笔去程',
                      style: TextStyle(fontSize: 10, color: pal.tint)),
                ),
              ),
            const Spacer(),
            Text(
              flat ? '¥0.00' : '${win ? '+' : '-'}¥${money(trip.diff.abs())}',
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w700, color: tone),
            ),
          ]),
        ),
        _kv(
            '投入 / 到账',
            Text('¥${money(trip.spentCny)} → ¥${money(trip.receivedCny)}',
                style: TextStyle(fontSize: 12.5, color: pal.secondary))),
      ]),
    );
  }

  Widget _kv(String label, Widget value, {VoidCallback? onTap}) {
    return GestureDetector(
      behavior:
          onTap == null ? HitTestBehavior.deferToChild : HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        child: Row(children: [
          Text(label, style: TextStyle(fontSize: 12.5, color: pal.secondary)),
          const Spacer(),
          value,
        ]),
      ),
    );
  }
}
