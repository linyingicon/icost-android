import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/widgets/account_picker.dart';
import 'package:youshu_app/features/automation/presentation/pages/claim_setup.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/features/records/presentation/pages/record_detail_page.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 已停用：独立「延迟到账」页已从 UI 移除。
/// 退款 / 报销 / 转账在途 / 收支待入账已并入 RecordDetailPage，
/// RC 积分已并入汇丰 Reward+ 账户明细。此文件仅保留供历史测试引用。
class TrackingPage extends StatefulWidget {
  final AppController controller;

  /// 'all' 合并视图 / 'refund' / 'claim' / 'transfer' / 'rc'
  final String kind;
  const TrackingPage({super.key, required this.controller, this.kind = 'all'});

  @override
  State<TrackingPage> createState() => _TrackingPageState();
}

/// 一条待到账事项
class _Pending {
  final String kind; // refund / claim / transfer / rc
  final Record rec;
  final String due; // 排序与展示的预计日期

  const _Pending(this.kind, this.rec, this.due);

  String get id => rec.id;
}

class _TrackingPageState extends State<TrackingPage> {
  AppController get c => widget.controller;
  Store get store => c.store!;

  bool get isRefundOnly => widget.kind == 'refund';
  bool get isClaimOnly => widget.kind == 'claim';
  bool get isTransferOnly => widget.kind == 'transfer';
  bool get isRcOnly => widget.kind == 'rc';
  bool get isAll =>
      !isRefundOnly && !isClaimOnly && !isTransferOnly && !isRcOnly;

  /// 合并视图下的分段：'pending' 待到账 / 'done' 已到账（可查看、可修改）
  String _segment = 'pending';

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

  List<_Pending> _pending() {
    final out = <_Pending>[];
    if (isAll || isRefundOnly) {
      for (final r in store.pendingTrackings()) {
        if (r.raw['refundStatus'] == 'pending') {
          out.add(_Pending('refund', r, '${r.raw['refundExpectedAt'] ?? ''}'));
        }
      }
    }
    if (isAll || isClaimOnly) {
      for (final r in store.pendingTrackings()) {
        if (r.raw['claimStatus'] == 'pending') {
          out.add(_Pending('claim', r, '${r.raw['claimExpectedAt'] ?? ''}'));
        }
      }
    }
    if (isAll || isTransferOnly) {
      for (final r in store.pendingTransfers()) {
        out.add(_Pending('transfer', r, r.transferExpectedAt));
      }
    }
    if (isAll) {
      for (final r in store.pendingSettlements()) {
        out.add(_Pending('settlement', r, r.settlementExpectedAt));
      }
    }
    if (isAll || isRcOnly) {
      for (final r in store.pendingRcPoints()) {
        out.add(_Pending('rc', r, r.rcPostDate));
      }
    }
    out.sort((a, b) {
      final ka = a.due.isEmpty ? a.rec.date : a.due;
      final kb = b.due.isEmpty ? b.rec.date : b.due;
      return ka.compareTo(kb);
    });
    return out;
  }

  double _total(_Pending it) {
    switch (it.kind) {
      case 'transfer':
        return (it.rec.toAmount ?? it.rec.amount).toDouble();
      case 'rc':
        return it.rec.rcPostPoints.toDouble();
      default:
        return it.rec.amount.toDouble();
    }
  }

  double _arrived(_Pending it) {
    switch (it.kind) {
      case 'transfer':
        return it.rec.transferArrivedAmount.toDouble();
      case 'rc':
        return it.rec.rcArrivedPoints.toDouble();
      case 'refund':
        return it.rec.refundArrivedAmount.toDouble();
      case 'settlement':
        return (num.tryParse('${it.rec.raw['settlementArrivedAmount'] ?? 0}') ??
                0)
            .toDouble();
      default:
        return it.rec.claimArrivedAmount.toDouble();
    }
  }

  double _remain(_Pending it) {
    final v = _total(it) - _arrived(it);
    return v < 0 ? 0 : v;
  }

  String _symbolOf(_Pending it) {
    if (it.kind == 'rc') return '';
    if (it.kind == 'transfer') {
      return symbolOf(it.rec.toCurrency ?? it.rec.currency);
    }
    return symbolOf(it.rec.currency);
  }

  String get _pageTitle {
    if (isRefundOnly) return '退款追踪';
    if (isClaimOnly) return '报销追踪';
    if (isTransferOnly) return '转账在途';
    if (isRcOnly) return 'RC 待到账';
    return '延时到账';
  }

  @override
  Widget build(BuildContext context) {
    final items = _pending();
    final symbol = symbolOf(store.baseCurrency());
    final showDone = isAll && _segment == 'done';

    double sumOf(String kind) => items
        .where((e) => e.kind == kind)
        .fold<double>(0.0, (t, e) => t + store.baseOf(e.rec));
    final refundTotal = sumOf('refund');
    final claimTotal = sumOf('claim');
    final transferTotal = sumOf('transfer');
    final settlementTotal = sumOf('settlement');
    // 口径须与账户页「预计到账」格子及逐条明细一致：只统计尚未入账的剩余积分，
    // 不能把已登记到账的部分重复计入（否则部分到账时顶部数字会虚高）。
    final rcTotal = items
        .where((e) => e.kind == 'rc')
        .fold<double>(0.0, (t, e) => t + _remain(e));

    return IcosPage(
      title: _pageTitle,
      subtitle: '按实际到账金额登记',
      actions: [
        if (!isTransferOnly && !isRcOnly)
          pageAction(icon: Icons.add, onTap: _pickRecord),
      ],
      children: [
        const SizedBox(height: 4),
        // 合并视图：待到账 / 已到账 分段
        if (isAll)
          Center(
            child: icosSegmented(
              const [('pending', '待到账'), ('done', '已到账')],
              _segment,
              (v) => setState(() => _segment = v),
            ),
          ),
        if (isAll) const SizedBox(height: 12),
        if (!showDone) ...[
          // 退款功能开关：只在合并视图与退款维度显示
          if (isAll || isRefundOnly)
            card([
              optionRow(
                icon: Icons.receipt_outlined,
                title: '退款功能',
                right: icosSwitch(store.state.settings.refundEnabled, (v) {
                  store.state.settings.raw['refundEnabled'] = v;
                  c.commit();
                  _refresh();
                  showAppToast(context, v ? '已开启退款，账单左滑可退款' : '已关闭退款');
                }),
              ),
            ]),
          // 待入账汇总
          Container(
            padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
            decoration: BoxDecoration(
                color: pal.surface, borderRadius: BorderRadius.circular(18)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(tr('待到账'),
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: pal.label)),
                    const Spacer(),
                    Text(items.isEmpty ? '暂无' : '${items.length} 笔',
                        style: TextStyle(fontSize: 11.5, color: pal.secondary)),
                  ],
                ),
                const SizedBox(height: 10),
                Container(height: 0.5, color: pal.separator),
                const SizedBox(height: 10),
                if (isAll) ...[
                  Row(children: [
                    Expanded(child: _sumCell('待退款', symbol, refundTotal)),
                    const SizedBox(width: 12),
                    Expanded(child: _sumCell('待报销', symbol, claimTotal)),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: _sumCell('转账在途', symbol, transferTotal)),
                    const SizedBox(width: 12),
                    Expanded(child: _sumCell('积分待到账', '', rcTotal, unit: ' 分')),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: _sumCell('收支待入账', symbol, settlementTotal)),
                    const SizedBox(width: 12),
                    const Expanded(child: SizedBox.shrink()),
                  ]),
                ] else
                  Row(children: [
                    if (isRefundOnly)
                      Expanded(child: _sumCell('待退款', symbol, refundTotal)),
                    if (isClaimOnly)
                      Expanded(child: _sumCell('待报销', symbol, claimTotal)),
                    if (isTransferOnly)
                      Expanded(child: _sumCell('在途金额', symbol, transferTotal)),
                    if (isRcOnly)
                      Expanded(
                          child: _sumCell('待入账积分', '', rcTotal, unit: ' 分')),
                  ]),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, size: 12, color: pal.tertiary),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(tr('按实际金额登记；已到账立即入账，剩余继续待到账，全部到账后自动结束。'),
                          style: TextStyle(
                              fontSize: 10.5,
                              color: pal.tertiary,
                              height: 1.5)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 60),
              child: Column(
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: pal.blueSoft,
                        borderRadius: BorderRadius.circular(18)),
                    child: Icon(Icons.schedule_outlined,
                        size: 30, color: pal.tint),
                  ),
                  const SizedBox(height: 14),
                  Text(
                      isRefundOnly
                          ? '没有待退款'
                          : isClaimOnly
                              ? '没有待报销'
                              : isTransferOnly
                                  ? '没有在途转账'
                                  : isRcOnly
                                      ? '没有待入账积分'
                                      : '没有待到账',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: pal.label)),
                  const SizedBox(height: 6),
                  Text(
                      isTransferOnly
                          ? '记账时选择转账，并在工具行设置「预计到账」日期'
                          : isRcOnly
                              ? '汇丰信用卡消费产生的积分到期后会自动入账'
                              : '在右上角「+」选择一笔支出，标记预计到账时间',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11.5, color: pal.secondary)),
                ],
              ),
            )
          else ...[
            groupTitle('待到账明细'),
            for (final it in items) _tile(it),
          ],
        ], // if (!showDone)
        if (showDone) ..._completedView(),
      ],
    );
  }

  /// 已到账分段：列出已完成的历史，点击进入账单详情可查看 / 修改。
  List<Widget> _completedView() {
    final done = store.completedArrivals();
    if (done.isEmpty) {
      return [
        emptyState(
            icon: Icons.check_circle_outline,
            title: '还没有已到账记录',
            text: '退款 / 报销 / 转账 / 收支 / 积分到账完成后，会留在这里',
            pad: 60),
      ];
    }
    return [
      Row(
        children: [
          Text(tr('已到账'),
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600, color: pal.label)),
          const Spacer(),
          Text('${done.length} 笔',
              style: TextStyle(fontSize: 11.5, color: pal.secondary)),
        ],
      ),
      const SizedBox(height: 4),
      Text(tr('点击查看或修改到账详情'),
          style: TextStyle(fontSize: 10.5, color: pal.tertiary)),
      const SizedBox(height: 8),
      for (final r in done) _completedTile(r),
    ];
  }

  Widget _completedTile(Record r) {
    final raw = r.raw;
    final kind = _doneKind(r);
    final badge = _badge(kind);
    final isRc = kind == 'rc';
    final num arrived = isRc
        ? ((num.tryParse('${raw['rcArrivedPoints'] ?? 0}') ?? 0) > 0
            ? (num.tryParse('${raw['rcArrivedPoints'] ?? 0}') ?? 0)
            : r.rcPostPoints)
        : _doneArrived(r, kind);
    final String sym = isRc ? '' : symbolOf(r.currency);
    final String unit = isRc ? ' 分' : '';
    final String at = _doneTime(r);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: pal.surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _onDoneTap(r, isRc),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                      color: badge.color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(5)),
                  child: Text(badge.label,
                      style: TextStyle(fontSize: 10, color: badge.color)),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_recordTitle(r),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: pal.label)),
                      const SizedBox(height: 2),
                      Text(at.isEmpty ? r.date : at,
                          style:
                              TextStyle(fontSize: 10.5, color: pal.secondary)),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('$sym${fmtMoney(arrived.toDouble())}$unit',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: pal.green)),
                    const SizedBox(height: 2),
                    Text(tr('已到账'),
                        style: TextStyle(fontSize: 10, color: pal.tertiary)),
                  ],
                ),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right, size: 16, color: pal.tertiary),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _toast(String msg, {bool? ok}) {
    if (!mounted) return;
    showAppToast(context, msg, ok: ok);
  }

  /// 已到账条目点击：弹出操作菜单（撤销到账 / RC 改积分 / 看详情）。
  /// 到账后可以撤销、改回待到账，用于「点到账了但钱其实没到」的更正。
  Future<void> _onDoneTap(Record r, bool isRc) async {
    final kind = _doneKind(r);
    final action = await showOptionDialog<String>(
        context: context,
        bare: true,
        builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      children: [
                        _sheetAction(ctx, Icons.undo, '撤销到账',
                            '点到账了但钱其实没到？改回待到账并回退余额', 'undo',
                            danger: true),
                        if (isRc) const SizedBox(height: 6),
                        if (isRc)
                          _sheetAction(ctx, Icons.tune, '修改已到账积分',
                              '核对平台实际到账后修改分数，订单金额不变', 'edit'),
                        const SizedBox(height: 6),
                        _sheetAction(ctx, Icons.receipt_long_outlined, '查看账单详情',
                            '查看这笔记录的完整信息', 'detail'),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
                    child: SheetCancelButton(
                        solid: true, onTap: () => Navigator.pop(ctx)),
                  ),
                ],
              ),
            ));
    if (!mounted || action == null) return;
    if (action == 'detail') {
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => RecordDetailPage(controller: c, recordId: r.id),
      ));
      if (mounted) _refresh();
    } else if (action == 'edit') {
      await _editRcArrivedPoints(r);
    } else if (action == 'undo') {
      await _undoDone(r, kind);
    }
  }

  /// 撤销到账：确认后改回待到账，回退已入账的余额与关联账单。
  Future<void> _undoDone(Record r, String kind) async {
    final ok = await askConfirm(
      context,
      '撤销到账？',
      '这笔会改回「待到账」状态，已计入的余额会相应回退。'
          '如果钱其实没到账，可在这里改回并重新登记。',
      okText: '撤销到账',
    );
    if (ok != true || !mounted) return;
    final done = c.store!.undoArrival(r.id, kind);
    if (!done) {
      _toast('撤销失败，请重试', ok: false);
      return;
    }
    c.commit();
    if (!mounted) return;
    _refresh();
    _toast('已撤销到账，改回待到账');
  }

  Widget _sheetAction(BuildContext ctx, IconData icon, String title,
      String subtitle, String value,
      {bool danger = false}) {
    return SheetOptionCard(
      icon: icon,
      title: title,
      subtitle: subtitle,
      danger: danger,
      fullWidth: true,
      solid: true,
      onTap: () => Navigator.pop(ctx, value),
    );
  }

  /// 修改已到账积分数量：改少会自动退回待到账，改到全额则标记已入账
  Future<void> _editRcArrivedPoints(Record r) async {
    final raw = r.raw;
    final arrivedRaw = num.tryParse('${raw['rcArrivedPoints'] ?? 0}') ?? 0;
    final cur = arrivedRaw > 0
        ? arrivedRaw
        : (r.rcStatus == 'posted' ? r.rcPostPoints : 0);
    final v = await appAskNumber(
      context,
      title: '累计已到账积分（分）',
      initial: cur.toDouble(),
      prefix: '',
    );
    if (v == null || !mounted || v < 0) return;
    final ok = store.setRcArrivedPoints(r.id, v);
    if (!ok) {
      if (mounted) _toast('修改失败', ok: false);
      return;
    }
    c.commit();
    if (!mounted) return;
    _refresh();
    final remain = (r.rcPostPoints - v).clamp(0.0, double.infinity);
    if (remain > 0.005) {
      _toast('已改为 ${fmtMoney(v)} 分，剩余 ${fmtMoney(remain)} 分回到待到账');
    } else {
      _toast('已到账积分已改为 ${fmtMoney(v)} 分');
    }
  }

  /// 已完成记录的类型
  String _doneKind(Record r) {
    final raw = r.raw;
    if (r.type == 'expense' && raw['refunded'] == true) return 'refund';
    if (raw['claimStatus'] == 'done') return 'claim';
    if (r.type == 'transfer') return 'transfer';
    if ((r.type == 'expense' || r.type == 'income') &&
        '${raw['settlementArrivedAt'] ?? ''}'.isNotEmpty) {
      return 'settlement';
    }
    return 'rc';
  }

  num _doneArrived(Record r, String kind) {
    final raw = r.raw;
    switch (kind) {
      case 'refund':
        return (num.tryParse('${raw['refundArrivedAmount'] ?? 0}') ?? 0) > 0
            ? (num.tryParse('${raw['refundArrivedAmount'] ?? 0}') ?? 0)
            : r.amount;
      case 'claim':
        return (num.tryParse('${raw['claimArrivedAmount'] ?? 0}') ?? 0) > 0
            ? (num.tryParse('${raw['claimArrivedAmount'] ?? 0}') ?? 0)
            : r.amount;
      case 'transfer':
        return (num.tryParse('${raw['transferArrivedAmount'] ?? 0}') ?? 0);
      case 'settlement':
        return (num.tryParse('${raw['settlementArrivedAmount'] ?? 0}') ?? 0);
      default:
        return r.amount;
    }
  }

  String _doneTime(Record r) {
    final raw = r.raw;
    for (final k in [
      'settlementArrivedAt',
      'transferArrivedAt',
      'rcPostedAt',
      'refundedAt',
      'claimArrivedAt'
    ]) {
      final v = '${raw[k] ?? ''}';
      if (v.isNotEmpty) return v.replaceFirst('T', ' ');
    }
    final logs = raw['rcPostLogs'];
    if (logs is List && logs.isNotEmpty) {
      return '${(logs.last as Map)['at'] ?? ''}'.replaceFirst('T', ' ');
    }
    return '';
  }

  Widget _sumCell(String label, String symbol, double value,
      {String unit = ''}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11, color: pal.secondary)),
        const SizedBox(height: 3),
        Text('$symbol${fmtMoney(value)}$unit',
            style: TextStyle(
                fontSize: 15, fontWeight: FontWeight.w700, color: pal.label)),
      ],
    );
  }

  /// 右上角「+」：从最近的支出里挑一笔，标记待退款 / 待报销
  Future<void> _pickRecord() async {
    final recs = store
        .currentLedgerRecords()
        .where((r) => r.type == 'expense')
        .take(40)
        .toList();
    if (recs.isEmpty) return;
    await showAppSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                    child: Row(
                      children: [
                        Text(tr('选择一笔支出'),
                            style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: pal.label)),
                        const Spacer(),
                        closeButton(() => Navigator.pop(ctx)),
                      ],
                    ),
                  ),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: recs.length,
                      separatorBuilder: (_, __) => Padding(
                        padding: const EdgeInsets.only(left: 16),
                        child: Container(height: 0.5, color: pal.separator),
                      ),
                      itemBuilder: (_, i) {
                        final r = recs[i];
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(_recordTitle(r),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 13.5, color: pal.label)),
                                    const SizedBox(height: 2),
                                    Text(
                                        '${r.date.replaceFirst('T', ' ')} · ${symbolOf(r.currency)}${fmtMoney(r.amount)}',
                                        style: TextStyle(
                                            fontSize: 10.5,
                                            color: pal.secondary)),
                                  ],
                                ),
                              ),
                              // 支出选单：退款 / 报销合并为一个「报销入账」入口
                              _pickChip('报销入账', () async {
                                final ok = await showArrivalSetup(
                                  context,
                                  store: store,
                                  record: r,
                                );
                                if (!ok) return;
                                c.commit();
                                if (ctx.mounted) Navigator.pop(ctx);
                              }),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ));
  }

  Widget _pickChip(String label, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
              color: pal.blueSoft, borderRadius: BorderRadius.circular(12)),
          child: Text(label, style: TextStyle(fontSize: 11.5, color: pal.tint)),
        ),
      );

  /// 账单没有备注时，用分类名兜底；转账没有分类时用「转账」
  String _recordTitle(Record r) {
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

  String _subtitle(_Pending it) {
    final r = it.rec;
    final expected = it.due.isEmpty
        ? (it.kind == 'rc' ? ' · 待手动点到账' : '')
        : (it.kind == 'rc' ? ' · 预计 ${it.due} 入账' : ' · 预计 ${it.due} 到账');
    switch (it.kind) {
      case 'refund':
        final acc = store.account(r.accountId);
        return '${r.date}${acc == null ? '' : ' · ${acc.name}'}$expected';
      case 'claim':
        final pay = store.account(r.accountId);
        final to = store.account('${r.raw['claimAccountId']}');
        return '${r.date}${pay == null ? '' : ' · ${pay.name}'}'
            '${to == null ? '' : ' · 到账 ${to.name}'}$expected';
      case 'transfer':
        final from = store.account(r.accountId);
        final to = store.account(r.toAccountId);
        return '${r.date} · ${from?.name ?? ''} → ${to?.name ?? ''}$expected';
      case 'settlement':
        final acc =
            store.account('${r.raw['settlementAccountId'] ?? r.accountId}');
        final kindLabel = r.type == 'income' ? '收入' : '支出';
        return '$kindLabel · ${r.date}${acc == null ? '' : ' · ${acc.name}'}$expected';
      default:
        final acc = store.account('${r.raw['rcAccountId']}');
        return '${acc?.name ?? 'Reward+'}$expected';
    }
  }

  Widget _tile(_Pending it) {
    final r = it.rec;
    final badge = _badge(it.kind);
    final symbol = _symbolOf(it);
    final total = _total(it);
    final arrived = _arrived(it);
    final remain = _remain(it);
    final partial = arrived > 0 && remain > 0;
    final unit = it.kind == 'rc' ? ' 分' : '';

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: badge.color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(badge.label,
                    style: TextStyle(fontSize: 10, color: badge.color)),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: it.kind == 'rc'
                    ? GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _openSourceRecord(r),
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                _recordTitle(r),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, color: pal.tint),
                              ),
                            ),
                            const SizedBox(width: 3),
                            Icon(Icons.chevron_right,
                                size: 14, color: pal.tertiary),
                          ],
                        ),
                      )
                    : Text(
                        _recordTitle(r),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: pal.label),
                      ),
              ),
              Text('$symbol${fmtMoney(remain)}$unit',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: pal.label)),
            ],
          ),
          const SizedBox(height: 5),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: it.kind == 'claim'
                ? () async {
                    final res = await showClaimSetup(
                      context,
                      store: store,
                      initialAccountId: '${r.raw['claimAccountId'] ?? ''}',
                      initialCurrency:
                          '${r.raw['claimCurrency'] ?? r.currency}',
                      sourceCurrency: r.currency,
                      initialDate: it.due,
                    );
                    if (res == null) return;
                    store.setClaimTracking(
                      r.id,
                      expectedAt: res.date,
                      accountId: res.accountId,
                      currency: res.currency,
                      target: store.account(res.accountId)?.name ?? '',
                    );
                    c.commit();
                  }
                : null,
            child: Text(
              '${_subtitle(it)}${it.kind == 'claim' ? ' · 点击修改' : ''}',
              style: TextStyle(fontSize: 11, color: pal.secondary),
            ),
          ),
          if (partial) ...[
            const SizedBox(height: 4),
            Text(
              '已到 $symbol${fmtMoney(arrived)}$unit / 共 $symbol${fmtMoney(total)}$unit',
              style: TextStyle(fontSize: 10.5, color: badge.color, height: 1.4),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _settle(it),
                  icon: const Icon(Icons.check, size: 14),
                  label: Text(it.kind == 'rc' ? '登记入账' : '登记到账'),
                ),
              ),
              if (it.kind == 'refund' ||
                  it.kind == 'claim' ||
                  it.kind == 'settlement') ...[
                const SizedBox(width: 8),
                Expanded(
                  child: TextButton.icon(
                    onPressed: () => _cancelPending(it),
                    icon: const Icon(Icons.close, size: 14),
                    label: Text(tr('取消待到账')),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  /// 取消待到账：确认后撤销标记（已到账部分与原账单保留）
  Future<void> _cancelPending(_Pending it) async {
    final ok = await askConfirm(
      context,
      '取消待到账？',
      it.kind == 'settlement'
          ? '已到账部分会保留为账单，未到账部分作废。'
          : '仅取消待到账标记，已到账部分和原账单都会保留。',
      okText: '取消待到账',
    );
    if (ok != true || !mounted) return;
    if (it.kind == 'settlement') {
      store.cancelSettlement(it.rec.id);
    } else {
      store.cancelTracking(it.rec.id, it.kind);
    }
    c.commit();
  }

  /// RC 待到账条目点标题：打开这条积分对应的源消费账单详情。
  /// 待到账列表里的 it.rec 就是源消费账单本身（带 rcAccountId / rcPostPoints），
  /// 直接按 id 打开即可；返回后刷新本页。
  Future<void> _openSourceRecord(Record r) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => RecordDetailPage(
        controller: widget.controller,
        recordId: r.id,
      ),
    ));
    if (mounted) setState(() {});
  }

  /// 登记一笔到账金额（可只登记部分），默认填入剩余金额
  Future<void> _settle(_Pending it) async {
    final remain = _remain(it);
    if (remain <= 0) return;
    num take;
    String? accountId;
    String? currency;
    bool full = false;
    if (it.kind == 'claim' ||
        it.kind == 'refund' ||
        it.kind == 'transfer' ||
        it.kind == 'settlement') {
      final res = await _askArrival(it, remain);
      if (res == null || !mounted) return;
      take = res.amount;
      accountId = res.accountId;
      currency = res.currency;
      full = res.full;
    } else {
      final v = await appAskNumber(
        context,
        title: it.kind == 'rc' ? '登记入账积分' : '登记到账金额',
        initial: remain,
        prefix: it.kind == 'rc' ? '' : _symbolOf(it),
      );
      if (v == null || !mounted) return;
      if (v <= 0) return;
      take = v > remain ? remain : v;
    }
    bool ok = false;
    switch (it.kind) {
      case 'refund':
        ok = store.settleRefund(it.id, amount: take, accountId: accountId) !=
            null;
        break;
      case 'claim':
        ok = store.settleClaim(it.id,
            amount: take,
            accountId: accountId,
            currency: currency,
            full: full);
        break;
      case 'transfer':
        ok = store.confirmTransferArrival(it.id,
            amount: take, accountId: accountId);
        break;
      case 'settlement':
        ok = store.confirmSettlementArrival(it.id,
            amount: take,
            accountId: accountId,
            currency: currency,
            full: full);
        break;
      case 'rc':
        ok = store.postRcPointsNow(it.id, points: take);
        break;
    }
    if (!ok) {
      showAppToast(context, '登记失败，请重试');
      return;
    }
    c.commit();
    if (!mounted) return;
    showAppToast(context,
        '已登记 ${it.kind == 'rc' ? '${fmtMoney(take)} 分' : '${_symbolOf(it)}${fmtMoney(take)}'}');
  }

  /// 退款 / 报销 / 转账在途登记到账：金额 + 到账账户，可分批登记到不同账户
  Future<
      ({
        num amount,
        String accountId,
        String currency,
        bool full
      })?> _askArrival(_Pending it, double remain) async {
    final kind = it.kind;
    final accounts = store.state.accounts
        .where((a) =>
            !a.hidden &&
            a.type != 'rc' &&
            a.type != 'receivable' &&
            a.type != 'payable')
        .toList();
    // 默认到账账户：优先上一批用的卡；无历史时报销用上次选的卡、
    // 转账用预设转入账户、退款用原支出账户。无效则回退到原账户再回退第一个。
    final batches = it.rec.arrivalBatches;
    final lastAccountId = store.lastArrivalAccountId(it.id);
    var accountId = lastAccountId.isNotEmpty
        ? lastAccountId
        : switch (it.kind) {
            'claim' => '${it.rec.raw['claimAccountId'] ?? ''}',
            'transfer' => '${it.rec.raw['toAccountId'] ?? ''}',
            'settlement' =>
              '${it.rec.raw['settlementAccountId'] ?? it.rec.accountId}',
            _ => it.rec.accountId,
          };
    if (store.account(accountId) == null) {
      accountId = switch (it.kind) {
        'transfer' => '${it.rec.raw['toAccountId'] ?? ''}',
        _ => it.rec.accountId,
      };
    }
    if (store.account(accountId) == null && accounts.isNotEmpty) {
      accountId = accounts.first.id;
    }
    final total = _total(it);
    final arrived = total - remain;
    final sourceCur = kind == 'transfer'
        ? (it.rec.toCurrency ?? it.rec.currency)
        : it.rec.currency;
    // 仅报销 / 收支延迟到账支持跨币种实际到账；退款、转账仍按原币种登记
    final fxSupported = kind == 'claim' || kind == 'settlement';
    // 跨币种时默认本次为全额结清：实际与折算的差额计汇兑损益，不留剩余应收。
    var fullSettle = true;
    // 到账币种：默认沿用原账单币种；多币种卡可切换到实际入账子币种（如人民币）
    var currency = sourceCur;
    List<String> currenciesOf(String accId) {
      if (!fxSupported) return [sourceCur];
      final a = store.account(accId);
      if (a == null) return [sourceCur];
      final codes = store.accSubs(a).map((s) => s.code).toList();
      if (codes.isEmpty) return [a.currency];
      if (!codes.contains(currency)) {
        currency = codes.contains(sourceCur) ? sourceCur : codes.first;
      }
      return codes;
    }

    // 根据默认到账卡确定初始币种（多币种卡且不含原币种时落到首个子币种）
    currenciesOf(accountId);
    final ctl = TextEditingController(
        text: fmtMoney(kind == 'transfer'
            ? remain
            : (currency == sourceCur
                ? remain
                : store.convert(remain, sourceCur, currency))));
    final res = await showAppSheet<
        ({
          num amount,
          String accountId,
          String currency,
          bool full
        })>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(
              builder: (ctx, setSheet) {
                final accCurrencies = currenciesOf(accountId);
                final crossCur =
                    fxSupported && currency != sourceCur;
                final srcSymbol = symbolOf(sourceCur);
                final curSymbol = symbolOf(currency);
                return SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      16, 10, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(tr('登记到账'),
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: pal.label)),
                      const SizedBox(height: 4),
                      Text(
                          '${tr('应到账')} $srcSymbol${fmtMoney(total)}'
                          ' · ${tr('已到账')} $srcSymbol${fmtMoney(arrived)}'
                          ' · ${tr('剩余')} $srcSymbol${fmtMoney(remain)}',
                          style:
                              TextStyle(fontSize: 11.5, color: pal.secondary)),
                      if (crossCur) ...[
                        const SizedBox(height: 4),
                        Text(
                            '按汇率折算约 $curSymbol${fmtMoney(store.convert(remain, sourceCur, currency))}，可修改为实际到账金额',
                            style: TextStyle(
                                fontSize: 11, color: pal.tint)),
                      ],
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(Icons.info_outline, size: 13, color: pal.tint),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(tr('可分批到账到不同卡'),
                                style:
                                    TextStyle(fontSize: 11.5, color: pal.tint)),
                          ),
                        ],
                      ),
                      if (batches.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(tr('已到账明细'),
                            style: TextStyle(
                                fontSize: 11.5, color: pal.secondary)),
                        const SizedBox(height: 6),
                        ...batches.asMap().entries.map((e) {
                          final b = e.value;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                      '${tr('第')} ${e.key + 1} ${tr('批')} · ${store.account('${b['accountId'] ?? ''}')?.displayName ?? ''}',
                                      style: TextStyle(
                                          fontSize: 12, color: pal.label)),
                                ),
                                Text(
                                    '${_symbolOf(it)}${fmtMoney((num.tryParse('${b['amount'] ?? 0}') ?? 0).toDouble())}',
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: pal.label)),
                              ],
                            ),
                          );
                        }),
                      ],
                      const SizedBox(height: 12),
                      card([
                        appNumberField(ctx,
                            label: '到账金额（$currency）',
                            ctl: ctl,
                            hint: fmtMoney(crossCur
                                ? store.convert(remain, sourceCur, currency)
                                : remain),
                            onChanged: () => setSheet(() {})),
                        settingRow(
                          icon: Icons.account_balance_wallet_outlined,
                          label: '到账账户',
                          value:
                              store.account(accountId)?.displayName ?? '请选择',
                          onTap: () async {
                            final id = await showAccountPicker(
                              ctx,
                              title: '选择到账账户',
                              accounts: accounts,
                              selectedId: accountId,
                            );
                            if (id != null && id.isNotEmpty) {
                              setSheet(() {
                                accountId = id;
                                currenciesOf(id);
                                final converted = currency == sourceCur
                                    ? remain
                                    : store.convert(
                                        remain, sourceCur, currency);
                                ctl.text = fmtMoney(converted);
                              });
                            }
                          },
                        ),
                        if (fxSupported && accCurrencies.length > 1)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
                            child: Wrap(
                              spacing: 8,
                              children: accCurrencies.map((c) {
                                final selected = c == currency;
                                return ChoiceChip(
                                  label: Text(c),
                                  selected: selected,
                                  onSelected: (_) {
                                    setSheet(() {
                                      final old = currency;
                                      currency = c;
                                      final v =
                                          num.tryParse(ctl.text.trim());
                                      if (v != null && v > 0) {
                                        // 按原到账币种折算到新币种，保留用户已填比例
                                        ctl.text = fmtMoney(store.convert(
                                            v, old, currency));
                                      }
                                    });
                                  },
                                );
                              }).toList(),
                            ),
                          ),
                      ]),
                      if (crossCur) ...[
                        const SizedBox(height: 6),
                        SwitchListTile(
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 4),
                          dense: true,
                          value: fullSettle,
                          onChanged: (v) =>
                              setSheet(() => fullSettle = v),
                          title: Text('本次全额结清',
                              style: TextStyle(
                                  fontSize: 12.5, color: pal.label)),
                          subtitle: Text(
                              fullSettle
                                  ? '实际到账与应收的差额计入汇兑损益，不留剩余待收。'
                                  : '按部分到账登记，剩余金额仍待到账。',
                              style: TextStyle(
                                  fontSize: 10.5, color: pal.tertiary)),
                        ),
                        if (fullSettle)
                          Builder(builder: (_) {
                            final input =
                                num.tryParse(ctl.text.trim()) ?? 0;
                            final isIncome = kind == 'claim' ||
                                it.rec.type == 'income';
                            final srcBase = store.convert(remain,
                                sourceCur, store.baseCurrency());
                            final arriveBase = store.convert(
                                input, currency, store.baseCurrency());
                            final fx = isIncome
                                ? arriveBase - srcBase
                                : srcBase - arriveBase;
                            if (input <= 0 || fx.abs() < 0.01) {
                              return const SizedBox.shrink();
                            }
                            final loss = fx < 0;
                            return Container(
                              margin: const EdgeInsets.only(top: 4),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 9),
                              decoration: BoxDecoration(
                                color: (loss ? pal.red : pal.green)
                                    .withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                loss
                                    ? '预计汇兑损失 ${symbolOf(store.baseCurrency())}${fmtMoney(fx.abs())}，计入汇兑损益（不重复扣款）'
                                    : '预计汇兑收益 ${symbolOf(store.baseCurrency())}${fmtMoney(fx)}，计入汇兑损益',
                                style: TextStyle(
                                    fontSize: 11.5,
                                    color:
                                        loss ? pal.red : pal.green),
                              ),
                            );
                          }),
                      ],
                      const SizedBox(height: 16),
                      primaryButton('确定', () {
                        final v = num.tryParse(ctl.text.trim()) ?? 0;
                        final arrival = v <= 0
                            ? (crossCur
                                ? store.convert(
                                    remain, sourceCur, currency)
                                : remain)
                            : v;
                        Navigator.pop(ctx, (
                          amount: arrival,
                          accountId: accountId,
                          currency: currency,
                          full: crossCur && fullSettle
                        ));
                      }),
                    ],
                  ),
                ),
              );
              },
            ));
    // 弹层退场动画结束前仍会引用控制器，延迟释放避免 use-after-dispose
    Future<void>.delayed(const Duration(milliseconds: 400), ctl.dispose);
    return res;
  }
}
