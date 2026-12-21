part of 'benefit_pages.dart';

// ─────────────────────────── 券包列表 ───────────────────────────

class BenefitListPage extends StatefulWidget {
  final AppController controller;
  const BenefitListPage({super.key, required this.controller});

  @override
  State<BenefitListPage> createState() => _BenefitListPageState();
}

class _BenefitListPageState extends State<BenefitListPage> {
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

  void _openForm([String? id]) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) =>
          BenefitFormPage(controller: widget.controller, editId: id),
    ));
  }

  void _openDetail(String id) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) =>
          BenefitDetailPage(controller: widget.controller, pkgId: id),
    ));
  }

  void _openArchived() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ArchivedBenefitsPage(controller: widget.controller),
    ));
  }

  void _openOrders() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => BenefitSaleOrdersPage(controller: widget.controller),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final pkgs = store.activeBenefitPackages;
    final archivedCount = store.archivedBenefitPackages.length;
    num cost = 0, net = 0;
    int done = 0;
    for (final p in pkgs) {
      cost += store.benefitRemainingCost(p);
      final n = store.benefitNet(p.id);
      net += n;
      if (p.cost > 0 && n >= p.cost) done++;
    }

    final alerts = store.benefitExpiryReminders();
    final saleOrders = store.benefitSaleOrders;
    final pendingOrders =
        saleOrders.where((o) => !store.isBenefitSaleOrderDone(o.id)).length;
    return IcosPage(
      title: '权益使用',
      actions: [pageAction(icon: Icons.add, onTap: () => _openForm())],
      children: [
        if (alerts.isNotEmpty) ...[
          _expiryAlertCard(alerts),
          const SizedBox(height: 12),
        ],
        chartCard(
          title: '回本总览',
          right: '${pkgs.length} 个券包',
          note: '净赚 = 卖券收款 − 充电自付 + 自用节省；押金进出为周转，不计收支。',
          noteIcon: Icons.card_giftcard,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
                child: _statCard('剩余权益成本', '¥${fmtMoney(cost)}', pal.label)),
            const SizedBox(width: 8),
            Expanded(
                child: _statCard('累计净赚', '¥${fmtMoney(net)}',
                    net >= 0 ? pal.green : pal.red)),
            const SizedBox(width: 8),
            Expanded(child: _statCard('已回本', '$done 个', pal.tint)),
          ],
        ),
        const SizedBox(height: 16),
        if (pkgs.isEmpty)
          emptyState(
              icon: Icons.card_giftcard_outlined,
              title: '还没有权益券包',
              text: '点右上角 + 添加，例如「128 元买 12 张满30减20充电券」')
        else
          Material(
            color: pal.surface,
            borderRadius: BorderRadius.circular(kRadiusCard),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < pkgs.length; i++) ...[
                  if (i > 0)
                    Divider(height: 1, indent: 16, color: pal.separator),
                  _pkgRow(pkgs[i]),
                ],
              ],
            ),
          ),
        const SizedBox(height: 12),
        Material(
          color: pal.surface,
          borderRadius: BorderRadius.circular(kRadiusCard),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading:
                Icon(Icons.pending_actions_outlined, size: 22, color: pal.tint),
            title: Text(tr('代充进度'),
                style: TextStyle(fontSize: 14, color: pal.label)),
            subtitle: Text(tr('含不关联券包的独立充电转卖，可续确认或撤销'),
                style: TextStyle(fontSize: 11, color: pal.secondary)),
            trailing: pendingOrders > 0
                ? Text('$pendingOrders 单进行中',
                    style: TextStyle(fontSize: 12, color: pal.orange))
                : Text('${saleOrders.length} 单',
                    style: TextStyle(fontSize: 12, color: pal.tertiary)),
            onTap: _openOrders,
          ),
        ),
        if (archivedCount > 0) ...[
          const SizedBox(height: 12),
          Material(
            color: pal.surface,
            borderRadius: BorderRadius.circular(kRadiusCard),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading:
                  Icon(Icons.archive_outlined, size: 22, color: pal.secondary),
              title: Text(tr('已归档券包'),
                  style: TextStyle(fontSize: 14, color: pal.label)),
              subtitle: Text(tr('全部用完的券包收在这里，可查看或恢复'),
                  style: TextStyle(fontSize: 11, color: pal.secondary)),
              trailing: Text('$archivedCount 个',
                  style: TextStyle(fontSize: 12, color: pal.tertiary)),
              onTap: _openArchived,
            ),
          ),
        ],
        const SizedBox(height: 12),
        Text(tr('买保险 / 刷卡赠送的券，记在这里追踪多久回本；充电后转卖的收款会融入日常账本。'),
            style:
                TextStyle(fontSize: 11.5, color: pal.secondary, height: 1.5)),
      ],
    );
  }

  Widget _statCard(String label, String value, Color color) => Container(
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

  Widget _expiryAlertCard(List<BenefitPkg> alerts) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: pal.orange.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(kRadiusCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.notifications_active_outlined,
                  size: 17, color: pal.orange),
              const SizedBox(width: 8),
              Text(tr('到期提醒'),
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: pal.label)),
              const Spacer(),
              Text('${alerts.length} 个券包',
                  style: TextStyle(fontSize: 11, color: pal.secondary)),
            ],
          ),
          const SizedBox(height: 6),
          for (final p in alerts.take(3))
            GestureDetector(
              onTap: () => _openDetail(p.id),
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(p.shortName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: pal.label)),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      benefitExpiryStatusText(store, p) ?? '',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: benefitExpiryColor(store, p),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (alerts.length > 3)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('另有 ${alerts.length - 3} 个券包即将到期或已过期',
                  style: TextStyle(fontSize: 11, color: pal.secondary)),
            ),
        ],
      ),
    );
  }

  Widget _pkgRow(BenefitPkg p) {
    final used = store.benefitUsedCount(p.id);
    final net = store.benefitNet(p.id);
    final expiry = benefitExpiryStatusText(store, p);
    final expiryColor = benefitExpiryColor(store, p);
    final subtitle = TextSpan(children: [
      TextSpan(
        text:
            '${purposeName(p.purpose)} · 已用 $used/${fmtMoney(p.total, decimals: 0)} 张 · 单张净赚 ¥${fmtMoney(store.benefitUnitNet(p))}',
        style: TextStyle(fontSize: 11, color: pal.secondary),
      ),
      if (expiry != null)
        TextSpan(
          text: ' · $expiry',
          style: TextStyle(
            fontSize: 11,
            fontWeight: (store.benefitExpiryState(p) == 'expired' ||
                    store.benefitExpiryState(p) == 'expiring')
                ? FontWeight.w600
                : FontWeight.normal,
            color: expiryColor,
          ),
        ),
    ]);
    return ListTile(
      leading: icoGlyph(p.icon, size: 34),
      title: Text(p.name,
          style: TextStyle(
              fontSize: 14, fontWeight: FontWeight.w600, color: pal.label)),
      subtitle: Text.rich(subtitle),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text('¥${fmtMoney(net)}',
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: net >= 0 ? pal.green : pal.red)),
          const SizedBox(height: 2),
          Text(tr('净赚'), style: TextStyle(fontSize: 10, color: pal.tertiary)),
        ],
      ),
      onTap: () => _openDetail(p.id),
    );
  }
}

String purposeName(String k) {
  switch (k) {
    case 'charge':
      return '充电';
    case 'chargefee':
      return '充电费';
    case 'fuel':
      return '充油费';
    default:
      return '通用';
  }
}
