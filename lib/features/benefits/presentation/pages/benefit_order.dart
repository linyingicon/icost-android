part of 'benefit_pages.dart';

// ─────────────────────────── 代充进度（分阶段确认） ───────────────────────────

/// 代充单的阶段确认页：按「预存 → 部分退款 → 对方收款」逐步确认，每步可撤销，
/// 也可整单撤销；撤销即时回滚余额与流水。
class BenefitSaleOrderPage extends StatefulWidget {
  final AppController controller;
  final String orderId;
  const BenefitSaleOrderPage(
      {super.key, required this.controller, required this.orderId});

  @override
  State<BenefitSaleOrderPage> createState() => _BenefitSaleOrderPageState();
}

class _BenefitSaleOrderPageState extends State<BenefitSaleOrderPage> {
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

  void _tip(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  void _confirm(String stage) {
    try {
      store.confirmBenefitSaleStage(widget.orderId, stage);
      widget.controller.commit();
      _tip(stage == 'deposit'
          ? '已确认预存，账户余额已扣减'
          : stage == 'refund'
              ? '已确认退款并登记充电自付'
              : '已确认回款，账户余额已增加');
    } on StateError catch (e) {
      _tip(e.message);
    }
  }

  Future<void> _confirmCollect(BenefitSaleOrder order) async {
    // 新流程：先登记电先充，后续回款 = 券卖出价 + 超出满减门槛部分；旧单已带 sale 时直接确认。
    if (order.hasSale) {
      _confirm('collect');
      return;
    }
    final excess = store.benefitSaleExcess(order);
    final threshold = order.couponThreshold > 0
        ? order.couponThreshold
        : (order.pkgId.isNotEmpty
            ? (store.benefit(order.pkgId)?.charge ?? 0)
            : 0);
    final v = await appAskNumber(
      context,
      title: '券卖出价（回款另加超出满减门槛部分）',
      initial: order.salePrice > 0 ? order.salePrice.toDouble() : 0,
    );
    if (v == null || !mounted) return;
    try {
      store.confirmBenefitSaleStage(widget.orderId, 'collect', salePrice: v);
      widget.controller.commit();
      final total = v + excess;
      _tip(excess > 0
          ? '已登记回款 ¥${fmtMoney(total)}（券卖出价 ¥${fmtMoney(v)} + 超出满 ¥${fmtMoney(threshold)} 部分 ¥${fmtMoney(excess)}）'
          : '已登记回款 ¥${fmtMoney(total)}，账户余额已增加');
    } on StateError catch (e) {
      _tip(e.message);
    }
  }

  Future<void> _confirmRefund(BenefitSaleOrder order) async {
    final v = await appAskNumber(
      context,
      title: '实际退回金额（预存 ¥${fmtMoney(order.deposit)}）',
      initial: order.refund.toDouble(),
    );
    if (v == null || !mounted) return;
    try {
      store.confirmBenefitSaleStage(widget.orderId, 'refund', refund: v);
      widget.controller.commit();
      _tip('已确认退款并登记充电自付');
    } on StateError catch (e) {
      _tip(e.message);
    }
  }

  void _revoke(String stage) {
    try {
      store.revokeBenefitSaleStage(widget.orderId, stage);
      widget.controller.commit();
      _tip('已撤销该阶段，余额与流水已恢复');
    } on StateError catch (e) {
      _tip(e.message);
    }
  }

  Future<void> _voidOrder() async {
    final ok = await appConfirm(
      context,
      '撤销整张代充单？',
      '将按顺序撤销所有已确认阶段，删除对应流水并恢复账户余额。',
      okText: '撤销整单',
      cancelText: '取消',
    );
    if (ok != true || !mounted) return;
    store.voidBenefitSaleOrder(widget.orderId);
    widget.controller.commit();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final order = store.benefitSaleOrder(widget.orderId);
    final pkg = order == null || order.pkgId.isEmpty
        ? null
        : store.benefit(order.pkgId);
    final pkgMissing = order != null && order.pkgId.isNotEmpty && pkg == null;
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: AppBar(
        backgroundColor: pal.bg,
        elevation: 0,
        centerTitle: true,
        title: Text(tr('代充进度'),
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
      ),
      body: order == null || pkgMissing
          ? Center(
              child: Text(tr('代充单已撤销或券包已不存在'),
                  style: TextStyle(fontSize: 13, color: pal.secondary)),
            )
          : SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                children: [
                  _summaryCard(order, pkg),
                  const SizedBox(height: 12),
                  _stagesCard(order, pkg),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: pal.surfaceAlt,
                      borderRadius: BorderRadius.circular(kRadiusCard),
                    ),
                    child: Text(
                      tr('预存与退款只是周转，不计收支；真正成本是充电自付（预存 − 退款），真正收入是对方收款。撤销需按「收款 → 退款 → 预存」倒序进行。'),
                      style: TextStyle(
                          fontSize: 11.5, color: pal.secondary, height: 1.5),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Center(
                    child: TextButton(
                      onPressed: _voidOrder,
                      child: Text(tr('撤销整单'), style: TextStyle(color: pal.red)),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _summaryCard(BenefitSaleOrder order, BenefitPkg? pkg) {
    final done = store.isBenefitSaleOrderDone(order.id);
    final count = store.benefitSaleConfirmedCount(order.id);
    final acc = order.accountId == null ? null : store.account(order.accountId);
    final net = order.sale - order.selfPay;
    final excess = store.benefitSaleExcess(order);
    final threshold =
        order.couponThreshold > 0 ? order.couponThreshold : (pkg?.charge ?? 0);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: pal.surface, borderRadius: BorderRadius.circular(kRadiusCard)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (pkg != null) ...[
                icoGlyph(pkg.icon, size: 32),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(pkg?.name ?? '独立充电转卖',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: pal.label)),
                    Text(
                        '${pkg == null ? '未关联券包 · ' : '用券 1 张 · '}${order.date.length >= 10 ? order.date.substring(0, 10) : order.date}',
                        style: TextStyle(fontSize: 11, color: pal.secondary)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: (done ? pal.posGreen : pal.orange)
                      .withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(done ? '已完成' : '进行中 $count/3',
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: done ? pal.green : pal.orange)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _info('充电原价', '¥${fmtMoney(order.charge)}'),
          _info(
              order.hasCoupon
                  ? '满减券抵扣（满 ¥${fmtMoney(order.couponThreshold)}）'
                  : '用券抵扣',
              '¥${fmtMoney(order.cut)}'),
          _info('预存押金', '¥${fmtMoney(order.deposit)}'),
          _info('实际退款', '¥${fmtMoney(order.refund)}'),
          _info('充电自付（成本）', '¥${fmtMoney(order.selfPay)}'),
          _info(
              '对方收款（收入）', order.hasSale ? '¥${fmtMoney(order.sale)}' : '待登记回款'),
          if (order.hasSale && order.salePrice > 0)
            _info('其中：券卖出价', '¥${fmtMoney(order.salePrice)}'),
          if (order.hasSale && order.salePrice > 0 && excess > 0)
            _info('其中：超出${threshold > 0 ? '满 ¥${fmtMoney(threshold)} ' : ''}部分',
                '¥${fmtMoney(excess)}'),
          _info(
              '本单净回报',
              order.hasSale
                  ? '${net >= 0 ? '+' : '-'}¥${fmtMoney(net.abs())}'
                  : '待回款',
              color: order.hasSale
                  ? (net >= 0 ? pal.green : pal.red)
                  : pal.secondary),
          _info('收款账户', acc?.name ?? '未指定'),
        ],
      ),
    );
  }

  Widget _info(String k, String v, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(k, style: TextStyle(fontSize: 12.5, color: pal.secondary)),
            Text(v,
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: color ?? pal.label)),
          ],
        ),
      );

  Widget _stagesCard(BenefitSaleOrder order, BenefitPkg? pkg) {
    final excess = store.benefitSaleExcess(order);
    final threshold =
        order.couponThreshold > 0 ? order.couponThreshold : (pkg?.charge ?? 0);
    final depositDone = store.isBenefitSaleStageConfirmed(order.id, 'deposit');
    final refundDone = store.isBenefitSaleStageConfirmed(order.id, 'refund');
    final collectDone = store.isBenefitSaleStageConfirmed(order.id, 'collect');
    Widget stage({
      required int index,
      required String key,
      required String title,
      required String desc,
      required String amount,
      required bool done,
      required VoidCallback onConfirm,
      required bool refundStage,
    }) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: done ? pal.tint : pal.surfaceAlt,
                shape: BoxShape.circle,
              ),
              child: done
                  ? const Icon(Icons.check, size: 15, color: Colors.white)
                  : Text('$index',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: pal.secondary)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                          child: Text(title,
                              style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: pal.label))),
                      Text(amount,
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: pal.label)),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(desc,
                      style: TextStyle(
                          fontSize: 11.5, color: pal.secondary, height: 1.4)),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(done ? '已确认' : '待确认',
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: done ? pal.green : pal.orange)),
                      const Spacer(),
                      if (done)
                        TextButton(
                          onPressed: () => _revoke(key),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 30),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: Text(tr('撤销'),
                              style: TextStyle(
                                  fontSize: 12.5, color: pal.secondary)),
                        )
                      else
                        TextButton(
                          onPressed: refundStage
                              ? () => _confirmRefund(order)
                              : onConfirm,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 30),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: Text(
                              refundStage
                                  ? '确认部分退款'
                                  : (key == 'deposit'
                                      ? '确认预存'
                                      : (order.hasSale ? '确认收款' : '登记回款')),
                              style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: pal.tint)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      decoration: BoxDecoration(
          color: pal.surface, borderRadius: BorderRadius.circular(kRadiusCard)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(tr('分阶段确认'),
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: pal.label)),
          ),
          stage(
            index: 1,
            key: 'deposit',
            title: '预存押金',
            desc: '从收款账户预存到平台，可退（周转）',
            amount: '−¥${fmtMoney(order.deposit)}',
            done: depositDone,
            onConfirm: () => _confirm('deposit'),
            refundStage: false,
          ),
          Divider(height: 1, color: pal.separator),
          stage(
            index: 2,
            key: 'refund',
            title: '部分退款（充电）',
            desc:
                '退回 ¥${fmtMoney(order.refund)}，差额 ¥${fmtMoney(order.selfPay)} 为充电自付；退款金额可在确认时修改',
            amount: '+¥${fmtMoney(order.refund)}',
            done: refundDone,
            onConfirm: () {},
            refundStage: true,
          ),
          Divider(height: 1, color: pal.separator),
          stage(
            index: 3,
            key: 'collect',
            title: '回款（对方收款）',
            desc: order.hasSale
                ? (order.salePrice > 0
                    ? '券卖出价 ¥${fmtMoney(order.salePrice)}${excess > 0 ? ' + 超出满 ¥${fmtMoney(threshold)} 部分 ¥${fmtMoney(excess)}' : ''} = 回款 ¥${fmtMoney(order.sale)}（计入收支）'
                    : '对方收款（回款）¥${fmtMoney(order.sale)}（计入收支）')
                : (excess > 0
                    ? '回款 = 券卖出价 + 超出满 ¥${fmtMoney(threshold)} 的部分 ¥${fmtMoney(excess)}；收到回款后点「登记回款」'
                    : '电先充已完成；收到回款后点「登记回款」填写券卖出价'),
            amount: order.hasSale ? '+¥${fmtMoney(order.sale)}' : '待登记',
            done: collectDone,
            onConfirm: () => _confirmCollect(order),
            refundStage: false,
          ),
          if (depositDone && refundDone && collectDone)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 6),
              child: Row(
                children: [
                  Icon(Icons.check_circle, size: 16, color: pal.green),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                        pkg == null
                            ? '三个阶段已全部确认，流水已计入日常账本。'
                            : '三个阶段已全部确认，可返回券包详情查看回本汇总。',
                        style: TextStyle(fontSize: 11.5, color: pal.green)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
