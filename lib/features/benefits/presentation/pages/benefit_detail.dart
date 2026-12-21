part of 'benefit_pages.dart';

// ─────────────────────────── 券包详情 ───────────────────────────

class BenefitDetailPage extends StatefulWidget {
  final AppController controller;
  final String pkgId;
  const BenefitDetailPage(
      {super.key, required this.controller, required this.pkgId});

  @override
  State<BenefitDetailPage> createState() => _BenefitDetailPageState();
}

class _BenefitDetailPageState extends State<BenefitDetailPage> {
  Store get store => widget.controller.store!;

  /// 当前选中的券格子索引（点格子看该张券的发券/到期日期）；null 表示未选。
  int? _selectedCoupon;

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

  void _openForm() async {
    final deleted = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) =>
          BenefitFormPage(controller: widget.controller, editId: widget.pkgId),
    ));
    if (deleted == true && mounted) Navigator.of(context).pop();
  }

  void _goOrder(String orderId) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => BenefitSaleOrderPage(
        controller: widget.controller,
        orderId: orderId,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final p = store.benefit(widget.pkgId);
    if (p == null) {
      return Scaffold(
        backgroundColor: pal.bg,
        appBar: AppBar(title: Text(tr('权益详情')), backgroundColor: pal.bg),
        body: Center(child: Text(tr('券包已不存在'))),
      );
    }
    final used = store.benefitUsedCount(p.id);
    final states = store.benefitCouponStates(p);
    final selectedDate = _selectedCoupon == null
        ? null
        : store.benefitCouponDateAt(p, _selectedCoupon!);
    final net = store.benefitNet(p.id);
    final pct =
        p.cost > 0 ? (net / p.cost * 100).clamp(0, 100).toDouble() : 0.0;
    final flows = store.benefitFlows(p.id);
    final soldSum = store.benefitSoldSum(p.id);
    final selfPaySum = store.benefitSelfPaySum(p.id);
    final selfSaving = store.benefitSelfSavingSum(p.id);
    final saleOrders =
        store.benefitSaleOrders.where((o) => o.pkgId == p.id).toList();
    final expiryText = benefitExpiryStatusText(store, p);
    final expiryState = store.benefitExpiryState(p);
    final expiryColor = benefitExpiryColor(store, p);
    final purchaseUnlinked =
        p.purchaseUnlinked && !store.hasBenefitPurchase(p.id);

    return IcosPage(
      title: p.name,
      actions: [
        pageAction(icon: Icons.edit_outlined, onTap: _openForm),
      ],
      children: [
        if ((expiryState == 'expired' || expiryState == 'expiring') &&
            expiryText != null) ...[
          GestureDetector(
            onTap: _openForm,
            behavior: HitTestBehavior.opaque,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: expiryColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(kRadiusCard),
              ),
              child: Row(
                children: [
                  Icon(
                      expiryState == 'expired'
                          ? Icons.error_outline
                          : Icons.schedule,
                      size: 18,
                      color: expiryColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '到期提醒：$expiryText · 本期到期 ${store.benefitExpiryYmd(p) ?? ''}',
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: expiryColor),
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 16, color: expiryColor),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        // 回本进度卡
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
              color: pal.surface,
              borderRadius: BorderRadius.circular(kRadiusCard)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  icoGlyph(p.icon, size: 36),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.name,
                            style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: pal.label)),
                        Text(
                            p.source.isEmpty
                                ? purposeName(p.purpose)
                                : p.source,
                            style:
                                TextStyle(fontSize: 11, color: pal.secondary)),
                      ],
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                        color: net >= p.cost
                            ? pal.posGreen.withValues(alpha: 0.13)
                            : pal.orange.withValues(alpha: 0.13),
                        borderRadius: BorderRadius.circular(8)),
                    child: Text(net >= p.cost ? '已回本' : '进行中',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: net >= p.cost ? pal.green : pal.orange)),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  _statCard2('买券成本', '¥${fmtMoney(p.cost)}', pal.label),
                  _statCard2('累计净赚', '¥${fmtMoney(net)}',
                      net >= 0 ? pal.green : pal.red),
                  _statCard2(
                      '距离回本',
                      net >= p.cost
                          ? '已回本'
                          : '¥${fmtMoney((p.cost - net) > 0 ? p.cost - net : 0)}',
                      pal.tint),
                ],
              ),
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: pct / 100,
                  minHeight: 8,
                  backgroundColor: pal.surfaceAlt,
                  color: pal.tint,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(tr('回本进度'),
                      style: TextStyle(fontSize: 11, color: pal.secondary)),
                  Text('${pct.round()}%',
                      style: TextStyle(
                          fontSize: 11,
                          color: pal.tint,
                          fontWeight: FontWeight.w600)),
                ],
              ),
            ],
          ),
        ),
        if (purchaseUnlinked) ...[
          const SizedBox(height: 12),
          GestureDetector(
            onTap: _openForm,
            behavior: HitTestBehavior.opaque,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: pal.orange.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(kRadiusCard),
              ),
              child: Row(
                children: [
                  Icon(Icons.link_off, size: 18, color: pal.orange),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('购买账单已从账单页删除，已解除购买登记；买券成本与付款账户已解锁，可在编辑页重新登记。'),
                      style: TextStyle(
                          fontSize: 12, color: pal.secondary, height: 1.45),
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 16, color: pal.tertiary),
                ],
              ),
            ),
          ),
        ],
        // 券使用进度
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
              color: pal.surface,
              borderRadius: BorderRadius.circular(kRadiusCard)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(tr('券使用进度'),
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: pal.label)),
                  Text('已用 $used / ${fmtMoney(p.total, decimals: 0)} 张',
                      style: TextStyle(fontSize: 12, color: pal.secondary)),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < p.total && i < 60; i++)
                    GestureDetector(
                      // 再点同一张收起日期行，点别的切换。
                      onTap: () => setState(() =>
                          _selectedCoupon = _selectedCoupon == i ? null : i),
                      behavior: HitTestBehavior.opaque,
                      child: _couponCell(p, i, states[i],
                          selected: _selectedCoupon == i),
                    ),
                ],
              ),
              if (selectedDate != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                      color: pal.surfaceAlt,
                      borderRadius: BorderRadius.circular(10)),
                  child: Text(
                    '第 ${_selectedCoupon! + 1} 张 · ${_couponStateLabel(states[_selectedCoupon!])}　｜　'
                    '${selectedDate.issueOn} 发券 → ${selectedDate.expiryOn} 到期（第 ${selectedDate.period} 期，当月有效）',
                    style:
                        TextStyle(fontSize: 12, color: pal.label, height: 1.4),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  _couponLegend(_couponColor('active'), '生效'),
                  _couponLegend(_couponColor('used'), '已用'),
                  _couponLegend(_couponColor('expired'), '过期'),
                  _couponLegend(_couponColor('pending'), '未发券'),
                ],
              ),
            ],
          ),
        ),
        if (saleOrders.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: pal.surface,
                borderRadius: BorderRadius.circular(kRadiusCard)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.pending_actions_outlined,
                        size: 17, color: pal.tint),
                    const SizedBox(width: 8),
                    Text(tr('代充进度'),
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: pal.label)),
                    const Spacer(),
                    Text('${saleOrders.length} 单',
                        style: TextStyle(fontSize: 11, color: pal.secondary)),
                  ],
                ),
                const SizedBox(height: 4),
                for (final o in saleOrders)
                  Builder(builder: (context) {
                    final done = store.isBenefitSaleOrderDone(o.id);
                    final count = store.benefitSaleConfirmedCount(o.id);
                    return InkWell(
                      onTap: () => _goOrder(o.id),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '预存 ¥${fmtMoney(o.deposit)} · 退款 ¥${fmtMoney(o.refund)} · 收款 ¥${fmtMoney(o.sale)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: pal.label),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${done ? '已完成' : '已确认 $count/3 阶段'} · ${o.date.length >= 10 ? o.date.substring(0, 10) : o.date}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: done ? pal.green : pal.orange,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(done ? '查看 / 撤销' : '继续确认',
                                style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: pal.tint)),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
        ],
        // 回本分析：只统计本券包关联账单的真实收益，不显示单张理论推算
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
              color: pal.surface,
              borderRadius: BorderRadius.circular(kRadiusCard)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('回本分析'),
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: pal.label)),
              const SizedBox(height: 4),
              Text(tr('以下数字均来自本券包关联账单'),
                  style: TextStyle(fontSize: 11, color: pal.secondary)),
              const SizedBox(height: 10),
              _infoRow('已用', '$used / ${fmtMoney(p.total, decimals: 0)} 张'),
              _infoRow('卖券收入', '¥${fmtMoney(soldSum)}', green: soldSum > 0),
              _infoRow('自用省下', '¥${fmtMoney(selfSaving)}',
                  green: selfSaving > 0),
              _infoRow('充电自付', '¥${fmtMoney(selfPaySum)}'),
              const SizedBox(height: 2),
              _infoRow('累计净赚', '¥${fmtMoney(net)}', green: net > 0),
            ],
          ),
        ),
        // 关联账单（购买、自用、代充流水都在这里）
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(tr('关联账单'),
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: pal.label)),
            Text('${flows.length} 条流水',
                style: TextStyle(fontSize: 11, color: pal.secondary)),
          ],
        ),
        const SizedBox(height: 8),
        if (flows.isEmpty)
          emptyState(
              icon: Icons.receipt_long_outlined,
              title: '还没有关联账单',
              text: '暂无该券包的购买、自用或代充流水')
        else
          Material(
            color: pal.surface,
            borderRadius: BorderRadius.circular(kRadiusCard),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < flows.length; i++) ...[
                  if (i > 0)
                    Divider(height: 1, indent: 16, color: pal.separator),
                  _flowRow(flows[i]),
                ],
              ],
            ),
          ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _statCard2(String label, String value, Color color) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 11, color: pal.secondary)),
            const SizedBox(height: 4),
            Text(value,
                style: TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w700, color: color)),
          ],
        ),
      );

  /// 淡彩徽章配色：淡色底 + 同色图标 + 细描边，和整体 iOS 灰底白卡风格统一。
  /// active 生效=淡蓝 / used 已用=淡绿对勾 / expired 过期=淡红叉 / pending 未发券=淡灰空心。
  Color _couponColor(String state) => switch (state) {
        'used' => pal.posGreen,
        'expired' => pal.red,
        'pending' => pal.tertiary,
        _ => pal.tint,
      };

  String _couponStateLabel(String state) => switch (state) {
        'used' => '已用',
        'expired' => '已过期',
        'pending' => '未发券',
        _ => '生效中',
      };

  /// 单张券格子：淡底描边徽章，点选时加主题色描边高亮。
  Widget _couponCell(BenefitPkg p, int index, String state,
      {bool selected = false}) {
    final color = _couponColor(state);
    final icon = switch (state) {
      'used' => Icons.check,
      'expired' => Icons.close,
      'pending' => Icons.local_offer_outlined,
      _ => Icons.local_offer_outlined,
    };
    return Tooltip(
      message: '第 ${index + 1} 张 · ${_couponStateLabel(state)}',
      child: Container(
        width: 26,
        height: 32,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: selected ? pal.tint : color.withValues(alpha: 0.35),
            width: selected ? 2 : 0.7,
          ),
        ),
        child: Icon(icon, size: 14, color: color),
      ),
    );
  }

  Widget _couponLegend(Color color, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                  color: color, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 11, color: pal.secondary)),
        ],
      );

  Widget _infoRow(String k, String v, {bool green = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(k, style: TextStyle(fontSize: 12.5, color: pal.secondary)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(v,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: green ? pal.green : pal.label)),
            ),
          ],
        ),
      );

  Widget _flowRow(Record r) {
    final role = r.benefitLabel.isNotEmpty ? r.benefitLabel : r.note;
    final isIncome = r.type == 'income';
    final noStats = r.excludeFromStats;
    return ListTile(
      dense: true,
      leading: Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
            color: noStats
                ? pal.surfaceAlt
                : (isIncome
                    ? pal.posGreen.withValues(alpha: 0.12)
                    : pal.redSoft),
            borderRadius: BorderRadius.circular(10)),
        child: Icon(
            noStats
                ? Icons.swap_horiz
                : (isIncome ? Icons.south_west : Icons.north_east),
            size: 17,
            color:
                noStats ? pal.secondary : (isIncome ? pal.posGreen : pal.red)),
      ),
      title: Text('$role${noStats ? '（周转）' : ''}',
          style: TextStyle(fontSize: 13, color: pal.label)),
      subtitle: Text(r.note,
          style: TextStyle(fontSize: 10.5, color: pal.secondary),
          maxLines: 1,
          overflow: TextOverflow.ellipsis),
      trailing: Text('${isIncome ? '+' : '-'}¥${fmtMoney(r.amount)}',
          style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: isIncome ? pal.green : pal.label)),
    );
  }
}
