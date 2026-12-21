import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/features/records/presentation/pages/record_detail_page.dart';
import 'package:youshu_app/features/records/presentation/widgets/record_face.dart';
import 'package:youshu_app/features/credit_cards/domain/entities/rc_rewards.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 从 Reward+「积分总览」某一档进入：看这一档今年对应的消费与 RC。
/// tierKey: base / choice / mainland / dining
class RcRewardBreakdownPage extends StatefulWidget {
  const RcRewardBreakdownPage({
    super.key,
    required this.controller,
    required this.accountId,
    required this.tierKey,
    required this.title,
    required this.color,
  });

  final AppController controller;
  final String accountId;
  final String tierKey;
  final String title;
  final Color color;

  @override
  State<RcRewardBreakdownPage> createState() => _RcRewardBreakdownPageState();
}

/// 与账户页年度汇总完全同口径的档位筛选结果。
class RcRewardTierData {
  const RcRewardTierData({
    required this.records,
    required this.spend,
    required this.points,
    required this.eligible,
  });

  final List<Record> records;
  final num spend;
  final num points;
  final num eligible;
}

String _pointsField(String key) {
  switch (key) {
    case 'choice':
      return 'rcChoicePoints';
    case 'mainland':
      return 'rcMainlandPoints';
    case 'dining':
      return 'rcDiningPoints';
    default:
      return 'rcBasePoints';
  }
}

num _pv(Record r, String k) => num.tryParse('${r.raw[k] ?? 0}') ?? 0;

/// 筛出某一档在 [year] 年对应的消费。
/// base：该积分账户下所有当年消费；其余档：只有产生该档积分的消费。
RcRewardTierData rcRewardTierData({
  required Store store,
  required String accountId,
  required String key,
  required int year,
}) {
  final now = DateTime.now();
  final half = now.month <= 6 ? 'H1' : 'H2';
  final currentMonth = now.toString().substring(0, 7);
  final is2027 = year >= 2027;
  final field = _pointsField(key);
  final out = <Record>[];
  num spend = 0, points = 0, eligible = 0;

  for (final r in store.records) {
    if ('${r.raw['rcAccountId'] ?? ''}' != accountId) continue;
    if (!r.date.startsWith('$year')) continue;
    final pts = _pv(r, field);
    if (key != 'base' && pts <= 0) {
      // 2027 内地特别奖赏：达标前的合资格签账积分为 0，也属于门槛累计消费
      final beforeThreshold =
          key == 'mainland' && is2027 && _pv(r, 'rcMainlandEligible') > 0;
      if (!beforeThreshold) continue;
    }
    final hkd = (r.currency == 'HKD' || r.currency == 'CNY')
        ? r.amount
        : store.convert(r.amount, r.currency, 'HKD');
    out.add(r);
    spend += hkd;
    points += pts;
    if (key == 'choice') eligible += _pv(r, 'rcChoiceEligible');
    if (key == 'mainland') {
      if (is2027) {
        // 2027 特别奖赏按历月重置门槛与月上限，这里只汇总当前月合资格签账
        if (r.date.startsWith(currentMonth)) {
          eligible += _pv(r, 'rcMainlandEligible');
        }
      } else {
        final mm =
            int.tryParse(r.date.length >= 7 ? r.date.substring(5, 7) : '') ?? 0;
        if ((mm <= 6 ? 'H1' : 'H2') == half) {
          eligible += _pv(r, 'rcMainlandEligible');
        }
      }
    }
  }
  out.sort((a, b) => b.date.compareTo(a.date));
  return RcRewardTierData(
      records: out, spend: spend, points: points, eligible: eligible);
}

class _RcRewardBreakdownPageState extends State<RcRewardBreakdownPage> {
  AppController get controller => widget.controller;
  Store get store => controller.store!;

  @override
  void initState() {
    super.initState();
    controller.addListener(_refresh);
  }

  @override
  void dispose() {
    controller.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  String money(num v, bool hide) => hide ? '****' : 'HK\$${fmtMoney(v)}';

  String _hint(RcRewardTierData data, bool hide) {
    final acc = store.account(widget.accountId);
    num capOf(String key, num fallback) =>
        num.tryParse('${acc?.raw[key] ?? fallback}') ?? fallback;
    switch (widget.tierKey) {
      case 'choice':
        return '今年签账 ${money(data.eligible, hide)} / 上限 '
            '${money(capOf('rcChoiceCapSpend', 100000), hide)}';
      case 'mainland':
        final now = DateTime.now();
        if (now.year >= 2027) {
          final month = now.toString().substring(0, 7);
          final reg = '${acc?.raw['rcMainland2027RegDate'] ?? ''}'.trim();
          num monthPts = 0;
          for (final r in data.records) {
            if (r.date.startsWith(month))
              monthPts += _pv(r, 'rcMainlandPoints');
          }
          return '2027 特别奖赏${reg.isEmpty ? ' · 未登记 Reward+' : ''}：'
              '本月合资格签账 ${money(data.eligible, hide)} / 门槛 ¥${hide ? '****' : fmtMoney(kRcMainland2027MonthlyThreshold)}'
              ' · 本月积分 ${hide ? '****' : '${fmtMoney(monthPts)}/${fmtMoney(kRcMainland2027MonthlyCapPoints)}'} 分';
        }
        return '本半年签账 ${money(data.eligible, hide)} / 上限 '
            '${money(capOf('rcMainlandCapSpend', 80000), hide)}';
      case 'dining':
        return '本月积分 ${hide ? '****' : fmtMoney(data.points)} / 上限 '
            '${fmtMoney(capOf('rcDiningCap', 80))} 分';
      default:
        return '今年该账户全部消费的基础回赠';
    }
  }

  @override
  Widget build(BuildContext context) {
    final year = DateTime.now().year;
    final data = rcRewardTierData(
        store: store,
        accountId: widget.accountId,
        key: widget.tierKey,
        year: year);
    final hide = store.state.hideAmounts;
    final months = <String, List<Record>>{};
    for (final r in data.records) {
      final key = r.date.length >= 7 ? r.date.substring(0, 7) : r.date;
      (months[key] ??= []).add(r);
    }

    return IcosPage(
      title: widget.title,
      subtitle: '$year 年 · 对应消费与 RC',
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(18)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.stars_outlined, size: 16, color: widget.color),
                  const SizedBox(width: 6),
                  Text('$year 年汇总',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: pal.label)),
                  const Spacer(),
                  Text(
                      tr(widget.tierKey == 'mainland' && year >= 2027
                          ? '含达标前合资格签账'
                          : '仅含产生该档积分的消费'),
                      style: TextStyle(fontSize: 10, color: pal.tertiary)),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                      child: _cell('签账金额', money(data.spend, hide), pal.label)),
                  Expanded(
                      child: _cell(
                          'RC 积分',
                          hide
                              ? '****'
                              : '${fmtMoney(data.points, decimals: 0)} 分',
                          widget.color)),
                  Expanded(
                      child:
                          _cell('笔数', '${data.records.length} 笔', pal.label)),
                ],
              ),
              const SizedBox(height: 9),
              Text(_hint(data, hide),
                  style: TextStyle(fontSize: 10.5, color: pal.tertiary)),
            ],
          ),
        ),
        if (data.records.isEmpty)
          emptyState(
            icon: Icons.receipt_long_outlined,
            title: '今年还没有该档积分的消费',
            text: '产生积分后，对应消费会显示在这里',
            pad: 60,
          )
        else
          for (final entry in months.entries) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
              child: Row(
                children: [
                  Text(_monthLabel(entry.key),
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: pal.label)),
                  const Spacer(),
                  Text('${entry.value.length} 笔',
                      style: TextStyle(fontSize: 10.5, color: pal.tertiary)),
                ],
              ),
            ),
            Container(
              decoration: BoxDecoration(
                  color: pal.surface, borderRadius: BorderRadius.circular(16)),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (var i = 0; i < entry.value.length; i++) ...[
                    if (i > 0)
                      Divider(height: 1, thickness: 0.5, color: pal.separator),
                    _row(entry.value[i]),
                  ],
                ],
              ),
            ),
          ],
      ],
    );
  }

  String _monthLabel(String key) {
    final parts = key.split('-');
    if (parts.length == 2)
      return '${parts[0]} 年 ${int.tryParse(parts[1]) ?? parts[1]} 月';
    return key;
  }

  Widget _cell(String label, String value, Color color) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 10.5, color: pal.secondary)),
          const SizedBox(height: 3),
          Text(value,
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: color,
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      );

  Widget _row(Record r) {
    final hide = store.state.hideAmounts;
    final face = recordFace(store, r);
    final field = _pointsField(widget.tierKey);
    final pts = _pv(r, field);
    final hkd = (r.currency == 'HKD' || r.currency == 'CNY')
        ? r.amount
        : store.convert(r.amount, r.currency, 'HKD');
    final time = r.date.length > 10 ? r.date.substring(11, 16) : '';
    final sub = <String>[
      if (time.isNotEmpty) time,
      if (r.note.isNotEmpty) r.note
    ];

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () async {
          await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) =>
                RecordDetailPage(controller: controller, recordId: r.id),
          ));
          if (mounted) _refresh();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            children: [
              iconTile(
                  icon: face.icon,
                  fallback: face.name.isEmpty ? '记' : face.name.substring(0, 1),
                  color: face.color,
                  size: 32,
                  radius: 10,
                  glyphScale: 0.56),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(face.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: pal.label)),
                    if (sub.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(sub.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              TextStyle(fontSize: 10.5, color: pal.tertiary)),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(money(hkd, hide),
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: pal.label,
                          fontFeatures: const [FontFeature.tabularFigures()])),
                  const SizedBox(height: 2),
                  Text('RC +${hide ? '****' : fmtMoney(pts, decimals: 0)} 分',
                      style: TextStyle(fontSize: 10.5, color: widget.color)),
                ],
              ),
              const SizedBox(width: 2),
              Icon(Icons.chevron_right, size: 15, color: pal.tertiary),
            ],
          ),
        ),
      ),
    );
  }
}
