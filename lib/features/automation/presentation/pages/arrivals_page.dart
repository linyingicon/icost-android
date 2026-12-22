import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/features/records/presentation/pages/record_detail_page.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 待到账汇总页：把散落在账单明细小字里的在途资金聚合成一处，
/// 一眼看到「共几笔、合计多少、哪天到、哪笔已到期」。
///
/// 数据全部来自现有账单（store 的 pendingXxx 系列），不改动记账 / 到账逻辑；
/// 「检查到账」复用 store.runAutoArrivals，补上手动触发入口。
class ArrivalsPage extends StatefulWidget {
  final AppController controller;
  const ArrivalsPage({super.key, required this.controller});

  @override
  State<ArrivalsPage> createState() => _ArrivalsPageState();
}

/// 一条在途资金项。
class ArrivalItem {
  final String kind; // refund / claim / transfer / settlement / rc
  final Record rec;
  final String due; // 预计到账日 YYYY-MM-DD，可能为空
  final double total; // 应到账总额（rc 为积分）
  final double arrived; // 已到账额
  final String symbol;

  ArrivalItem({
    required this.kind,
    required this.rec,
    required this.due,
    required this.total,
    required this.arrived,
    required this.symbol,
  });

  double get remain => (total - arrived) > 0 ? (total - arrived) : 0;
  bool get isRc => kind == 'rc';
  bool get partial => arrived > 0 && remain > 0;
}

/// 到账紧急程度：已到期 / 临近 / 未来 / 无日期（手动）。
enum ArrivalUrgency { overdue, soon, future, anytime }

/// 按预计到账日判定紧急程度。
/// due 为空或不合法视为 anytime；due <= today 视为 overdue（已到期）；
/// 未来 3 天内（含）视为 soon，其余为 future。
ArrivalUrgency arrivalUrgencyOf(String due, DateTime today) {
  final d = _parseYmd(due);
  if (d == null) return ArrivalUrgency.anytime;
  final t0 = DateTime(today.year, today.month, today.day);
  final diff = d.difference(t0).inDays;
  if (diff <= 0) return ArrivalUrgency.overdue;
  if (diff <= 3) return ArrivalUrgency.soon;
  return ArrivalUrgency.future;
}

DateTime? _parseYmd(String s) {
  if (s.length < 10) return null;
  final y = int.tryParse(s.substring(0, 4));
  final m = int.tryParse(s.substring(5, 7));
  final d = int.tryParse(s.substring(8, 10));
  if (y == null || m == null || d == null) return null;
  try {
    return DateTime(y, m, d);
  } catch (_) {
    return null;
  }
}

/// 到期文案：已到期 / 今天到 / 还有 N 天 / N 天后 / 待手动到账。
String arrivalDueTextOf(String due, DateTime today) {
  final d = _parseYmd(due);
  if (d == null) return '待手动到账';
  final diff =
      d.difference(DateTime(today.year, today.month, today.day)).inDays;
  if (diff < 0) return '已过期 ${-diff} 天';
  if (diff == 0) return '今天到账';
  if (diff == 1) return '明天到账';
  return '还有 $diff 天';
}

/// 从 store 的现有待到账方法构造汇总项，按预计到账日升序排序（无日期排最后）。
List<ArrivalItem> buildArrivalItems(Store store) {
  final out = <ArrivalItem>[];
  for (final r in store.pendingTrackings()) {
    if (r.raw['refundStatus'] == 'pending') {
      out.add(ArrivalItem(
        kind: 'refund',
        rec: r,
        due: '${r.raw['refundExpectedAt'] ?? ''}',
        total: r.amount.toDouble(),
        arrived: (r.refundArrivedAmount).toDouble(),
        symbol: symbolOf(r.currency),
      ));
    }
    if (r.raw['claimStatus'] == 'pending') {
      out.add(ArrivalItem(
        kind: 'claim',
        rec: r,
        due: '${r.raw['claimExpectedAt'] ?? ''}',
        total: r.amount.toDouble(),
        arrived: r.claimArrivedAmount.toDouble(),
        symbol: symbolOf(r.currency),
      ));
    }
  }
  for (final r in store.pendingTransfers()) {
    out.add(ArrivalItem(
      kind: 'transfer',
      rec: r,
      due: r.transferExpectedAt,
      total: (r.toAmount ?? r.amount).toDouble(),
      arrived: r.transferArrivedAmount.toDouble(),
      symbol: symbolOf(r.toCurrency ?? r.currency),
    ));
  }
  for (final r in store.pendingSettlements()) {
    out.add(ArrivalItem(
      kind: 'settlement',
      rec: r,
      due: r.settlementExpectedAt,
      total: r.amount.toDouble(),
      arrived: (num.tryParse('${r.raw['settlementArrivedAmount'] ?? 0}') ?? 0)
          .toDouble(),
      symbol: symbolOf(r.currency),
    ));
  }
  for (final r in store.pendingRcPoints()) {
    final arrived =
        (num.tryParse('${r.raw['rcArrivedPoints'] ?? 0}') ?? 0).toDouble();
    out.add(ArrivalItem(
      kind: 'rc',
      rec: r,
      due: r.rcPostDate,
      total: r.rcPostPoints.toDouble(),
      arrived: arrived,
      symbol: '',
    ));
  }
  out.sort((a, b) {
    final ka = a.due.isEmpty ? '9999' : a.due;
    final kb = b.due.isEmpty ? '9999' : b.due;
    return ka.compareTo(kb);
  });
  return out;
}

/// 一条在途项按本币折算的「剩余」金额。转账用转入币种，其余用原币种。
double arrivalRemainBase(Store store, ArrivalItem it) {
  final cur = it.kind == 'transfer'
      ? (it.rec.toCurrency ?? it.rec.currency)
      : it.rec.currency;
  return store.toBase(it.remain, cur.isEmpty ? store.baseCurrency() : cur);
}

/// 按本币折算的在途金额合计（不含 RC 积分，RC 单独显示分数）。
double arrivalTotalBase(Store store, List<ArrivalItem> items) {
  var sum = 0.0;
  for (final it in items) {
    if (it.isRc) continue;
    sum += arrivalRemainBase(store, it);
  }
  return sum;
}

class _ArrivalsPageState extends State<ArrivalsPage> {
  AppController get c => widget.controller;
  Store get store => c.store!;

  @override
  void initState() {
    super.initState();
    c.addListener(_refresh);
  }

  @override
  void dispose() {
    c.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _toast(String msg, {bool? ok}) {
    if (!mounted) return;
    showAppToast(context, msg, ok: ok);
  }

  String _title(Record r) {
    if (r.note.isNotEmpty) return r.note;
    if (r.type == 'transfer') return '转账';
    final cat = store.category(r.catId)?.name ?? '';
    return cat.isEmpty ? '未命名账单' : cat;
  }

  ({String label, Color color}) _badge(String kind) {
    switch (kind) {
      case 'refund':
        return (label: '退款', color: pal.orange);
      case 'claim':
        return (label: '报销', color: pal.tint);
      case 'transfer':
        return (label: '转账', color: pal.green);
      case 'settlement':
        return (label: '待入账', color: pal.orange);
      default:
        return (label: '积分', color: const Color(0xFFAF52DE));
    }
  }

  Color _urgencyColor(ArrivalUrgency u) {
    switch (u) {
      case ArrivalUrgency.overdue:
        return pal.red;
      case ArrivalUrgency.soon:
        return pal.orange;
      case ArrivalUrgency.future:
        return pal.tint;
      case ArrivalUrgency.anytime:
        return pal.secondary;
    }
  }

  /// 手动触发一次到期到账，补上「到期没自动变」的动作入口。
  Future<void> _checkArrivals() async {
    final n = store.runAutoArrivals();
    c.commit();
    if (!mounted) return;
    _toast(n > 0 ? '已到账 $n 笔' : '没有已到期的款项', ok: n > 0);
  }

  @override
  Widget build(BuildContext context) {
    final items = buildArrivalItems(store);
    final today = DateTime.now();
    final baseSymbol = symbolOf(store.baseCurrency());
    final moneyItems = items.where((e) => !e.isRc).toList();
    final rcItems = items.where((e) => e.isRc).toList();
    final total = arrivalTotalBase(store, items);
    final rcRemaining = rcItems.fold<double>(0.0, (t, e) => t + e.remain);
    final overdueCount = items
        .where((e) => arrivalUrgencyOf(e.due, today) == ArrivalUrgency.overdue)
        .length;
    final soonest =
        items.isEmpty ? '' : (items.first.due.isEmpty ? '' : items.first.due);

    double sumKind(String kind) => moneyItems
        .where((e) => e.kind == kind)
        .fold<double>(0.0, (t, e) => t + arrivalRemainBase(store, e));

    return IcosPage(
      title: '待到账',
      subtitle: '所有在途资金汇总',
      actions: [
        pageAction(icon: Icons.refresh, onTap: _checkArrivals),
      ],
      children: [
        const SizedBox(height: 4),
        _summaryCard(baseSymbol, total, items.length, soonest, overdueCount,
            rcRemaining),
        if (items.isNotEmpty) ...[
          const SizedBox(height: 14),
          _kindGrid(baseSymbol, sumKind, rcRemaining),
          groupTitle('按到账日排序'),
          for (final it in items) _tile(it, today),
        ] else
          Padding(
            padding: const EdgeInsets.only(top: 70),
            child: emptyState(
              icon: Icons.schedule_outlined,
              title: '没有待到账',
              text: '记账时设置「预计到账」的退款 / 报销 / 转账 / 收支会显示在这里',
              pad: 20,
            ),
          ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            tr('数据来自现有账单，仅作汇总展示；点右上角可手动检查到期款项并入账。'),
            style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.5),
          ),
        ),
      ],
    );
  }

  Widget _summaryCard(String symbol, double total, int count, String soonest,
      int overdueCount, double rcRemaining) {
    final parts = <String>[];
    if (soonest.isNotEmpty) parts.add('最近 $soonest 到账');
    if (overdueCount > 0) parts.add('$overdueCount 笔已到期待确认');
    if (rcRemaining > 0) parts.add('积分 ${fmtMoney(rcRemaining)} 分待入账');
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(tr('在途资金合计'),
                  style: TextStyle(fontSize: 13, color: pal.secondary)),
              const Spacer(),
              Text(count == 0 ? '暂无' : '$count 笔',
                  style: TextStyle(fontSize: 12, color: pal.tertiary)),
            ],
          ),
          const SizedBox(height: 8),
          Text('$symbol${fmtMoney(total)}',
              key: const Key('arrivals-total'),
              style: TextStyle(
                  fontSize: 28, fontWeight: FontWeight.w700, color: pal.label)),
          if (parts.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(parts.join(' · '),
                style: TextStyle(fontSize: 11.5, color: pal.secondary)),
          ],
        ],
      ),
    );
  }

  Widget _kindGrid(
      String symbol, double Function(String) sumKind, double rcRemaining) {
    final cells = <Widget>[
      _kindCell('退款', symbol, sumKind('refund')),
      _kindCell('报销', symbol, sumKind('claim')),
      _kindCell('转账', symbol, sumKind('transfer')),
    ];
    return Row(
      children: [
        for (var i = 0; i < cells.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: cells[i]),
        ],
      ],
    );
  }

  Widget _kindCell(String label, String symbol, double value) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: pal.secondary)),
          const SizedBox(height: 5),
          Text('$symbol${fmtMoney(value)}',
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w600, color: pal.label)),
        ],
      ),
    );
  }

  Widget _tile(ArrivalItem it, DateTime today) {
    final r = it.rec;
    final badge = _badge(it.kind);
    final u = arrivalUrgencyOf(it.due, today);
    final uColor = _urgencyColor(u);
    final dueText = arrivalDueTextOf(it.due, today);

    return Container(
      key: Key('arrival-${it.kind}-${r.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: pal.surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () async {
            await Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => RecordDetailPage(controller: c, recordId: r.id),
            ));
            _refresh();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: badge.color.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(badge.label,
                          style: TextStyle(fontSize: 10, color: badge.color)),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(_title(r),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13.5, color: pal.label)),
                    ),
                    Text(
                        '${it.symbol}${fmtMoney(it.remain)}${it.isRc ? ' 分' : ''}',
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: pal.label)),
                    const SizedBox(width: 2),
                    Icon(Icons.chevron_right, size: 16, color: pal.tertiary),
                  ],
                ),
                const SizedBox(height: 7),
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                          color: uColor,
                          borderRadius: BorderRadius.circular(3)),
                    ),
                    const SizedBox(width: 6),
                    // 账户名拼接可能很长（转账：转出卡 → 转入卡），必须留
                    // Expanded + 省略号，否则会冲出卡片右侧；到账提示固定右侧不压缩。
                    Expanded(
                      child: Text(_subtitle(it),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              TextStyle(fontSize: 11.5, color: pal.secondary)),
                    ),
                    const SizedBox(width: 6),
                    Text(dueText,
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: uColor)),
                  ],
                ),
                if (it.partial) ...[
                  const SizedBox(height: 5),
                  Text(
                    '已到 ${it.symbol}${fmtMoney(it.arrived)}${it.isRc ? ' 分' : ''} / 共 ${it.symbol}${fmtMoney(it.total)}${it.isRc ? ' 分' : ''}',
                    style: TextStyle(fontSize: 10.5, color: badge.color),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _subtitle(ArrivalItem it) {
    final r = it.rec;
    switch (it.kind) {
      case 'refund':
        final acc = store.account(r.accountId);
        return '${r.date}${acc == null ? '' : ' · ${acc.name}'}';
      case 'claim':
        final to = store.account('${r.raw['claimAccountId'] ?? ''}');
        return '${r.date}${to == null ? '' : ' · 到账 ${to.name}'}';
      case 'transfer':
        final from = store.account(r.accountId);
        final to = store.account(r.toAccountId);
        return '${r.date} · ${from?.name ?? ''} → ${to?.name ?? ''}';
      case 'settlement':
        final kindLabel = r.type == 'income' ? '收入' : '支出';
        return '$kindLabel · ${r.date}';
      default:
        final acc = store.account('${r.raw['rcAccountId']}');
        return '${acc?.name ?? 'Reward+'} · ${r.date}';
    }
  }
}
