part of 'benefit_pages.dart';

// ─────────────────────────── 代充进度总览 ───────────────────────────

/// 全部代充单（关联券包的 + 不关联券包的独立单）合并列表，统一续确认与撤销入口。
class BenefitSaleOrdersPage extends StatefulWidget {
  final AppController controller;
  const BenefitSaleOrdersPage({super.key, required this.controller});

  @override
  State<BenefitSaleOrdersPage> createState() => _BenefitSaleOrdersPageState();
}

class _BenefitSaleOrdersPageState extends State<BenefitSaleOrdersPage> {
  Store get store => widget.controller.store!;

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

  void _openOrder(String id) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) =>
          BenefitSaleOrderPage(controller: widget.controller, orderId: id),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final list = store.allBenefitSaleOrdersSorted();
    final pending =
        list.where((o) => !store.isBenefitSaleOrderDone(o.id)).length;
    return IcosPage(
      title: '代充进度',
      children: [
        Text(tr('关联券包和不关联券包的充电转卖都在这里，可继续确认或撤销。流水已计入日常账本。'),
            style:
                TextStyle(fontSize: 11.5, color: pal.secondary, height: 1.5)),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
                child: _ordersStat('全部代充单', '${list.length} 单', pal.label)),
            const SizedBox(width: 8),
            Expanded(child: _ordersStat('进行中', '$pending 单', pal.orange)),
          ],
        ),
        const SizedBox(height: 12),
        if (list.isEmpty)
          emptyState(
              icon: Icons.pending_actions_outlined,
              title: '还没有代充单',
              text: '在「记一笔 → 权益用券 → 充电转卖」里录入')
        else
          Material(
            color: pal.surface,
            borderRadius: BorderRadius.circular(kRadiusCard),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < list.length; i++) ...[
                  if (i > 0)
                    Divider(height: 1, indent: 16, color: pal.separator),
                  _orderRow(list[i]),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _ordersStat(String label, String value, Color color) => Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
        decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: BorderRadius.circular(kRadiusCard)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 11, color: pal.secondary)),
            const SizedBox(height: 6),
            Text(value,
                style: TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w700, color: color)),
          ],
        ),
      );

  Widget _orderRow(BenefitSaleOrder o) {
    final done = store.isBenefitSaleOrderDone(o.id);
    final count = store.benefitSaleConfirmedCount(o.id);
    final pkg = store.benefit(o.pkgId);
    final date = o.date.length >= 10 ? o.date.substring(0, 10) : o.date;
    return Material(
      color: pal.surface,
      type: MaterialType.transparency,
      child: ListTile(
        leading:
            Icon(Icons.pending_actions_outlined, size: 24, color: pal.tint),
        title: Text(
            '${pkg?.name ?? '独立充电转卖'} · ${o.hasSale ? '收款 ¥${fmtMoney(o.sale)}' : '回款待登记'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 13.5, color: pal.label, fontWeight: FontWeight.w500)),
        subtitle: Text(
            '预存 ¥${fmtMoney(o.deposit)} · 退款 ¥${fmtMoney(o.refund)} · 自付 ¥${fmtMoney(o.selfPay)} · $date',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: pal.secondary)),
        trailing: Text(done ? '已完成' : '$count/3',
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: done ? pal.green : pal.orange)),
        onTap: () => _openOrder(o.id),
      ),
    );
  }
}
