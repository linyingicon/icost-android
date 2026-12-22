part of 'benefit_pages.dart';

// ─────────────────────────── 充电转卖录入 ───────────────────────────

/// 两步式流程的第一步「电先充」：录入充电原价、预存押金并选择券包与扣费账户，
/// 保存后立即确认预存与退款（生成押金充值 / 押金退回 / 充电自付流水）。
/// 回款（卖券收款）属于后续步骤，在「代充进度」里收到款项后再登记。
class BenefitSellPage extends StatefulWidget {
  final AppController controller;
  final String? presetPkgId;

  const BenefitSellPage({
    super.key,
    required this.controller,
    this.presetPkgId,
  });

  @override
  State<BenefitSellPage> createState() => _BenefitSellPageState();
}

class _BenefitSellPageState extends State<BenefitSellPage> {
  Store get store => widget.controller.store!;
  String _expr = '';
  String? _pkgId;
  String? _accountId;
  num _deposit = 50;
  // 不关联券包时可使用未登记券包的满减券（满 _couponThreshold 减 _couponCut）。
  num _couponThreshold = 0;
  num _couponCut = 0;

  @override
  void initState() {
    super.initState();
    // 默认「不关联券包」：用了一半的券包成本难分摊，独立记账更清楚。
    _pkgId = widget.presetPkgId == null || widget.presetPkgId!.isEmpty
        ? null
        : widget.presetPkgId;
    final accs = store.state.accounts
        .where((a) =>
            a.selectable &&
            !a.hidden &&
            a.type != 'benefit' &&
            store.accountInLedger(a, store.state.ledger))
        .toList();
    if (accs.isNotEmpty) _accountId = accs.first.id;
    final p = store.benefit(_pkgId);
    _expr = _numText(p != null && p.charge > 0 ? p.charge : 31);
  }

  static String _numText(num v) =>
      v == v.roundToDouble() ? '${v.toInt()}' : '$v';

  /// 本次充电原价（主输入，第一步「电先充」）。
  double get _charge {
    final v = Keypad.evaluate(_expr.trim().isEmpty ? '0' : _expr.trim());
    return v ?? 0;
  }

  BenefitPkg? get _pkg => store.benefit(_pkgId);

  /// 本次可抵扣金额：已关联券包用券面抵扣；未关联券包时用满减券抵扣。
  /// 满减券未达门槛时不抵扣（保存时也会提示拦截）。
  double get _couponAppliedCut {
    if (_pkg != null) return _pkg!.cut.toDouble();
    if (_couponCut <= 0) return 0;
    if (_charge < _couponThreshold) return 0;
    return _couponCut > _charge ? _charge.toDouble() : _couponCut.toDouble();
  }

  double get _selfPay {
    final v = _charge - _couponAppliedCut;
    return v > 0 ? v.toDouble() : 0;
  }

  double get _refund {
    final v = _deposit - _selfPay;
    return v > 0 ? v.toDouble() : 0;
  }

  void _choosePkg() async {
    // 多选权益包按「候选权益」手动记录，不走充电转卖；这里只展示有券面数量的普通券包。
    final pkgs =
        store.benefitPackages.where((p) => p.total > 0 && p.cut > 0).toList();
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _PkgPickerSheet(pkgs: pkgs, selectedId: _pkgId),
    );
    if (picked != null && mounted) {
      setState(() {
        _pkgId = picked.isEmpty ? null : picked;
        final p = store.benefit(picked);
        if (p != null && p.charge > 0) {
          _expr = _numText(p.charge);
        }
        // 关联已登记券包时不再使用独立满减券；切回「不关联」时保持原输入。
        if (p != null) {
          _couponThreshold = 0;
          _couponCut = 0;
        }
      });
    }
  }

  Future<void> _editCoupon() async {
    final th = await appAskNumber(
      context,
      title: '满减券门槛（满多少可用）',
      initial: _couponThreshold > 0 ? _couponThreshold.toDouble() : _charge,
    );
    if (th == null || !mounted) return;
    if (th <= 0) {
      setState(() {
        _couponThreshold = 0;
        _couponCut = 0;
      });
      return;
    }
    final cut = await appAskNumber(
      context,
      title: '满减券抵扣金额（减多少）',
      initial: _couponCut > 0 ? _couponCut.toDouble() : 0,
    );
    if (cut == null || !mounted) return;
    if (cut <= 0) {
      setState(() {
        _couponThreshold = 0;
        _couponCut = 0;
      });
      return;
    }
    if (cut > th) {
      _toast('满减券抵扣金额不能大于门槛', ok: false);
      return;
    }
    setState(() {
      _couponThreshold = th;
      _couponCut = cut;
    });
  }

  void _chooseAccount() async {
    final accs = store.state.accounts
        .where((a) =>
            a.selectable &&
            !a.hidden &&
            a.type != 'benefit' &&
            store.accountInLedger(a, store.state.ledger))
        .toList();
    final id = await showAccountPicker(
      context,
      title: '资金账户（押金与收款）',
      accounts: accs,
      selectedId: _accountId,
      allowNone: true,
    );
    if (id != null && mounted)
      setState(() => _accountId = id.isEmpty ? null : id);
  }

  void _editDeposit() async {
    final v = await appAskNumber(context,
        title: '平台充值押金（可退）', initial: _deposit.toDouble());
    if (v != null && mounted) setState(() => _deposit = v);
  }

  void _editCharge() async {
    final v = await appAskNumber(context, title: '本次充电原价', initial: _charge);
    if (v != null && mounted) setState(() => _expr = _numText(v));
  }

  void _toast(String msg, {bool ok = true}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  void _save() {
    final pkg = _pkg;
    if (_charge <= 0) {
      _toast('请填写充电金额', ok: false);
      return;
    }
    if (pkg != null && store.benefitUsedCount(pkg.id) >= pkg.total) {
      _toast('这个券包的券已用完', ok: false);
      return;
    }
    if (pkg == null && _couponCut > 0) {
      if (_couponThreshold <= 0) {
        _toast('请填写满减券门槛', ok: false);
        return;
      }
      if (_couponCut > _couponThreshold) {
        _toast('满减券抵扣金额不能大于门槛', ok: false);
        return;
      }
      if (_charge < _couponThreshold) {
        _toast('充电金额未满 ¥${fmtMoney(_couponThreshold)}，无法使用该满减券', ok: false);
        return;
      }
    }
    final now = DateTime.now();
    final date =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}'
        'T${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    try {
      // 第一步「电先充」：先建代充单（回款 sale 暂不登记），立即确认预存与退款，
      // 生成押金充值 / 押金退回 / 充电自付流水；回款在「代充进度」里后续补录。
      final order = store.createBenefitSaleOrder(
        packageId: pkg?.id,
        deposit: _deposit,
        charge: _charge,
        sale: 0,
        couponThreshold: pkg == null ? _couponThreshold : 0,
        couponCut: pkg == null ? _couponCut : 0,
        date: date,
        accountId: _accountId,
        ledger: store.state.ledger,
      );
      store.confirmBenefitSaleStage(order.id, 'deposit');
      store.confirmBenefitSaleStage(order.id, 'refund');
      widget.controller.commit();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => BenefitSaleOrderPage(
          controller: widget.controller,
          orderId: order.id,
        ),
      ));
    } on StateError catch (e) {
      _toast(e.message, ok: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _pkg;
    return Scaffold(
      backgroundColor: pal.bg,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: Column(
          children: [
            // 顶部：关闭 + 标题 + 账本
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: pal.surfaceAlt,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(Icons.close, size: 18, color: pal.secondary),
                    ),
                  ),
                  const Spacer(),
                  Text(tr('充电转卖'),
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: pal.label)),
                  const Spacer(),
                  const SizedBox(width: 32),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 金额大卡
                    Container(
                      padding: const EdgeInsets.symmetric(
                          vertical: 20, horizontal: 20),
                      decoration: BoxDecoration(
                        color: pal.surface,
                        borderRadius: BorderRadius.circular(kRadiusCard),
                        boxShadow: [
                          BoxShadow(
                              color: pal.shadow,
                              blurRadius: 8,
                              offset: const Offset(0, 2))
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text('¥',
                                  style: TextStyle(
                                      fontSize: 36,
                                      fontWeight: FontWeight.w600,
                                      color: pal.tint)),
                              const SizedBox(width: 6),
                              Text(_expr.isEmpty ? '0.00' : _expr,
                                  style: TextStyle(
                                      fontSize: 44,
                                      fontWeight: FontWeight.w600,
                                      color: _expr.isEmpty
                                          ? pal.tertiary
                                          : pal.label,
                                      letterSpacing: -1)),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                      color: pal.orange,
                                      borderRadius: BorderRadius.circular(4))),
                              const SizedBox(width: 6),
                              Text(tr('充电原价（电先充）'),
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: pal.secondary,
                                      fontWeight: FontWeight.w600)),
                              const Spacer(),
                              Text('自付 ¥${fmtMoney(_selfPay)}',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: pal.orange,
                                      fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    // 资金流预览
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                            child: _calcChip(
                                '预存', '¥${fmtMoney(_deposit)}', pal.tint)),
                        const SizedBox(width: 6),
                        Expanded(
                            child: _calcChip(
                                '退押', '¥${fmtMoney(_refund)}', pal.green)),
                        const SizedBox(width: 6),
                        Expanded(
                            child: _calcChip(
                                '自付', '¥${fmtMoney(_selfPay)}', pal.orange)),
                      ],
                    ),
                    // 券包
                    const SizedBox(height: 14),
                    Text(tr('券包（可不选）'),
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: pal.secondary)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: _choosePkg,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  vertical: 10, horizontal: 12),
                              decoration: BoxDecoration(
                                color: pal.surface,
                                borderRadius:
                                    BorderRadius.circular(kRadiusTile),
                                border: Border.all(
                                    color: pal.tint.withValues(alpha: 0.5)),
                              ),
                              child: Row(
                                children: [
                                  if (p != null) icoGlyph(p.icon, size: 26),
                                  if (p != null) const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(p?.name ?? '不关联券包',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 13,
                                            color: pal.label,
                                            fontWeight: FontWeight.w500)),
                                  ),
                                  Icon(Icons.chevron_right,
                                      size: 16, color: pal.tertiary),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (p == null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            vertical: 4, horizontal: 4),
                        decoration: BoxDecoration(
                          color: pal.surface,
                          borderRadius: BorderRadius.circular(kRadiusTile),
                          border: Border.all(
                              color: _couponCut > 0
                                  ? pal.tint.withValues(alpha: 0.5)
                                  : pal.separator),
                        ),
                        child: Row(
                          children: [
                            const SizedBox(width: 8),
                            Icon(Icons.confirmation_number_outlined,
                                size: 18, color: pal.tint),
                            const SizedBox(width: 8),
                            Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: _editCoupon,
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          _couponCut > 0
                                              ? '满减券：满 ¥${fmtMoney(_couponThreshold)} 减 ¥${fmtMoney(_couponCut)}'
                                              : '满减券（未登记券包可用）',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                              fontSize: 13,
                                              color: pal.label,
                                              fontWeight: FontWeight.w500),
                                        ),
                                      ),
                                      Icon(Icons.chevron_right,
                                          size: 16, color: pal.tertiary),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (_couponCut > 0)
                              TextButton(
                                onPressed: () => setState(() {
                                  _couponThreshold = 0;
                                  _couponCut = 0;
                                }),
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(0, 32),
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 8),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: Text(tr('清除'),
                                    style: TextStyle(
                                        fontSize: 12, color: pal.secondary)),
                              ),
                          ],
                        ),
                      ),
                    ],
                    Padding(
                      padding: const EdgeInsets.only(top: 6, left: 2),
                      child: Text(
                        p != null
                            ? '充电原价 ¥${fmtMoney(p.charge)} · 每券抵扣 ¥${fmtMoney(p.cut)} · 已用 ${store.benefitUsedCount(p.id)}/${fmtMoney(p.total, decimals: 0)} 张${_charge > p.charge ? ' · 超出满¥${fmtMoney(p.charge)}部分 ¥${fmtMoney(_charge - p.charge)} 后续回款另收' : ''}'
                            : (_couponCut > 0 && _charge < _couponThreshold
                                ? '当前充电金额 ¥${fmtMoney(_charge)} 未满 ¥${fmtMoney(_couponThreshold)}，暂不可使用该满减券'
                                : (_couponCut > 0
                                    ? '充电原价 ¥${fmtMoney(_charge)} · 满减券抵扣 ¥${fmtMoney(_couponAppliedCut)} · 自付 ¥${fmtMoney(_selfPay)}${_charge > _couponThreshold ? ' · 超出满¥${fmtMoney(_couponThreshold)}部分 ¥${fmtMoney(_charge - _couponThreshold)} 后续回款另收' : ''}（不占用已登记券包）'
                                    : '充电全额 ¥${fmtMoney(_charge)} 计为自付成本，不占券、不摊到任何券包')),
                        style: TextStyle(fontSize: 11, color: pal.secondary),
                      ),
                    ),
                    // 工具行
                    const SizedBox(height: 12),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _toolChip(Icons.credit_card,
                              '押金 ¥${fmtMoney(_deposit)}', _editDeposit),
                          const SizedBox(width: 6),
                          _toolChip(Icons.bolt, '充电 ¥${fmtMoney(_charge)}',
                              _editCharge),
                          const SizedBox(width: 6),
                          _toolChip(
                              Icons.account_balance_wallet_outlined,
                              _accountId == null
                                  ? '账户'
                                  : (store.account(_accountId)?.displayName ?? '账户'),
                              _chooseAccount),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      tr('分两步：先记录电先充（预存押金 + 充电自付，退款立即到账）；后续回款 = 券卖出价 + 超出满减门槛部分，收到钱后在「代充进度」里登记。'),
                      style: TextStyle(
                          fontSize: 11.5, color: pal.secondary, height: 1.5),
                    ),
                  ],
                ),
              ),
            ),
            // 键盘
            Keypad(
              expression: _expr,
              onChanged: (v) => setState(() => _expr = v),
              onDone: _save,
            ),
          ],
        ),
      ),
    );
  }

  Widget _calcChip(String label, String value, Color color) => Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: pal.surface,
          borderRadius: BorderRadius.circular(kRadiusTile),
        ),
        child: Row(
          children: [
            Text(label, style: TextStyle(fontSize: 11, color: pal.secondary)),
            const Spacer(),
            Flexible(
              child: Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w700, color: color)),
            ),
          ],
        ),
      );

  Widget _toolChip(IconData icon, String label, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 11),
          decoration: BoxDecoration(
            color: pal.surfaceAlt,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            children: [
              Icon(icon, size: 15, color: pal.tint),
              const SizedBox(width: 5),
              Text(label, style: TextStyle(fontSize: 12.5, color: pal.label)),
            ],
          ),
        ),
      );
}

/// 券包选择弹层（充电转卖页内）
class _PkgPickerSheet extends StatelessWidget {
  final List<BenefitPkg> pkgs;
  final String? selectedId;
  const _PkgPickerSheet({required this.pkgs, this.selectedId});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 6),
              decoration: BoxDecoration(
                  color: pal.separator, borderRadius: BorderRadius.circular(2)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(tr('选择券包'),
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: pal.label)),
            ),
            Material(
              type: MaterialType.transparency,
              child: ListTile(
                leading: Icon(Icons.remove_shopping_cart_outlined,
                    size: 26, color: pal.tint),
                title: Text(tr('不关联券包'),
                    style: TextStyle(fontSize: 14, color: pal.label)),
                subtitle: Text(tr('独立记账 · 不占用券包，可另填满减券'),
                    style: TextStyle(fontSize: 11, color: pal.secondary)),
                trailing: (selectedId == null || selectedId!.isEmpty)
                    ? Icon(Icons.check_circle, color: pal.tint, size: 22)
                    : null,
                onTap: () => Navigator.of(context).pop(''),
              ),
            ),
            if (pkgs.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
                child: Text(tr('或关联一个券包'),
                    style: TextStyle(fontSize: 11.5, color: pal.secondary)),
              ),
            ...pkgs.map((p) => Material(
                  type: MaterialType.transparency,
                  child: ListTile(
                    leading: icoGlyph(p.icon, size: 30),
                    title: Text(p.name,
                        style: TextStyle(fontSize: 14, color: pal.label)),
                    subtitle: Text(
                        '满${fmtMoney(p.charge, decimals: 0)}减${fmtMoney(p.cut, decimals: 0)} · 抵扣 ¥${fmtMoney(p.cut)}',
                        style: TextStyle(fontSize: 11, color: pal.secondary)),
                    trailing: p.id == selectedId
                        ? Icon(Icons.check_circle, color: pal.tint, size: 22)
                        : null,
                    onTap: () => Navigator.of(context).pop(p.id),
                  ),
                )),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

/// 到期状态短标签：已过期 / X 天后到期 / 今天到期 / 某日到期；未设置返回 null。
String? benefitExpiryStatusText(Store store, BenefitPkg p, {DateTime? today}) {
  final state = store.benefitExpiryState(p, today: today);
  final left = store.benefitExpiryDaysLeft(p, today: today);
  if (state == 'none' || left == null) return null;
  if (state == 'expired') return '已过期 ${-left} 天';
  if (left == 0) return '今天到期';
  if (state == 'expiring') return '$left 天后到期';
  return '${store.benefitExpiryYmd(p)} 到期';
}

/// 到期提示颜色：已过期红色、即将到期橙色、正常次要文字色。
Color benefitExpiryColor(Store store, BenefitPkg p, {DateTime? today}) {
  final state = store.benefitExpiryState(p, today: today);
  if (state == 'expired') return pal.red;
  if (state == 'expiring') return pal.orange;
  return pal.secondary;
}
