part of 'benefit_pages.dart';

// ─────────────────────────── 自用核销 ───────────────────────────

/// 自用一张券：只记录实际支付的消费（原价 − 券抵扣），计入收支并扣付款账户；
/// 买券成本不重复记录，自用抵扣节省只进回本分析。
class BenefitSelfUsePage extends StatefulWidget {
  final AppController controller;

  /// 从券包详情进入时预选；从记一笔「权益用券」进入时为空，页面内自选。
  final String? presetPkgId;
  const BenefitSelfUsePage({
    super.key,
    required this.controller,
    this.presetPkgId,
  });

  @override
  State<BenefitSelfUsePage> createState() => _BenefitSelfUsePageState();
}

class _BenefitSelfUsePageState extends State<BenefitSelfUsePage> {
  Store get store => widget.controller.store!;
  final _charge = TextEditingController();
  String? _pkgId;
  String? _accountId;
  String _error = '';
  bool _saving = false;

  /// 券包以外的独立满减券（与转卖「不关联券包」同口径）：满 X 减 Y，
  /// 不占用任何已登记券包张数，也不进券包回本统计。
  num _couponThreshold = 0;
  num _couponCut = 0;

  /// 可自用的普通券包（有券面数量、有抵扣、还有剩余）。
  List<BenefitPkg> get _usablePkgs => store.activeBenefitPackages
      .where((p) =>
          !store.isChoiceBenefit(p) &&
          p.total > 0 &&
          p.cut > 0 &&
          p.charge > 0 &&
          store.benefitUsedCount(p.id) < p.total)
      .toList();

  @override
  void initState() {
    super.initState();
    final usable = _usablePkgs;
    final preset = widget.presetPkgId;
    _pkgId = (preset != null && preset.isNotEmpty)
        ? preset
        : (usable.isNotEmpty ? usable.first.id : null);
    final p = store.benefit(_pkgId);
    _charge.text = fmtNumSimple(p != null && p.charge > 0 ? p.charge : 0);
    _charge.addListener(_onInput);
    final accs = _fundAccounts;
    if (accs.isNotEmpty) _accountId = accs.first.id;
  }

  /// 页面内切换券包（或选择「不关联券包」用满减券）：重填消费原价并清掉上次错误。
  Future<void> _choosePkg() async {
    final pkgs = _usablePkgs;
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _PkgPickerSheet(pkgs: pkgs, selectedId: _pkgId),
    );
    if (picked != null && mounted) {
      setState(() {
        _pkgId = picked.isEmpty ? null : picked;
        _error = '';
        if (_pkgId != null) {
          final p = store.benefit(_pkgId);
          if (p != null && p.charge > 0) _charge.text = fmtNumSimple(p.charge);
          // 关联已登记券包时不再使用独立满减券；切回「不关联」时保持原输入。
          _couponThreshold = 0;
          _couponCut = 0;
        }
      });
    }
  }

  /// 填写 / 修改券包以外的满减券（满 X 减 Y）。
  Future<void> _editCoupon() async {
    final th = await appAskNumber(
      context,
      title: '满减券门槛（满多少可用）',
      initial: _couponThreshold > 0
          ? _couponThreshold.toDouble()
          : _chargeValue.toDouble(),
    );
    if (th == null || !mounted) return;
    if (th <= 0) {
      setState(() {
        _couponThreshold = 0;
        _couponCut = 0;
        _error = '';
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
        _error = '';
      });
      return;
    }
    if (cut > th) {
      setState(() => _error = '满减券抵扣金额不能大于门槛');
      return;
    }
    setState(() {
      _couponThreshold = th;
      _couponCut = cut;
      _error = '';
    });
  }

  @override
  void dispose() {
    _charge.removeListener(_onInput);
    _charge.dispose();
    super.dispose();
  }

  void _onInput() {
    if (mounted) setState(() {});
  }

  List<Account> get _fundAccounts => store.state.accounts
      .where((a) =>
          a.selectable &&
          !a.hidden &&
          a.type != 'benefit' &&
          store.accountInLedger(a, store.state.ledger))
      .toList();

  num get _chargeValue {
    final v = num.tryParse(_charge.text.trim());
    return (v == null || !v.isFinite || v < 0) ? 0 : v;
  }

  /// 本次可抵扣金额：已关联券包用券面抵扣；未关联券包时用独立满减券抵扣。
  /// 满减券未达门槛时不抵扣（保存时也会提示拦截）。
  num _cutFor(BenefitPkg? p) {
    if (p != null) return p.cut > _chargeValue ? _chargeValue : p.cut;
    if (_couponCut <= 0 || _couponThreshold <= 0) return 0;
    if (_chargeValue < _couponThreshold) return 0;
    return _couponCut > _chargeValue ? _chargeValue : _couponCut;
  }

  num _payFor(BenefitPkg? p) {
    final v = _chargeValue - _cutFor(p);
    return v < 0 ? 0 : v;
  }

  Future<void> _chooseAccount() async {
    final accs = _fundAccounts;
    final id = await showAccountPicker(
      context,
      title: '实际付款账户',
      accounts: accs,
      selectedId: _accountId,
      allowNone: true,
      noneLabel: '不指定',
      emptyText: '还没有可用资金账户',
    );
    if (id != null && mounted)
      setState(() => _accountId = id.isEmpty ? null : id);
  }

  void _save(BenefitPkg? p) {
    if (_chargeValue <= 0) {
      setState(() => _error = '请填写大于零的消费原价');
      return;
    }
    if (p == null) {
      if (_couponCut <= 0) {
        setState(() => _error = '请先选择券包，或填写券包以外的满减券');
        return;
      }
      if (_couponThreshold <= 0) {
        setState(() => _error = '请填写满减券门槛');
        return;
      }
      if (_couponCut > _couponThreshold) {
        setState(() => _error = '满减券抵扣金额不能大于门槛');
        return;
      }
      if (_chargeValue < _couponThreshold) {
        setState(
            () => _error = '消费金额未满 ¥${fmtMoney(_couponThreshold)}，无法使用该满减券');
        return;
      }
    }
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = '';
    });
    final now = DateTime.now();
    p2(int v) => v.toString().padLeft(2, '0');
    final date =
        '${now.year}-${p2(now.month)}-${p2(now.day)}T${p2(now.hour)}:${p2(now.minute)}';
    try {
      store.recordBenefitSelfUse(
        packageId: p?.id,
        charge: _chargeValue,
        accountId: _accountId,
        date: date,
        ledger: store.state.ledger,
        couponThreshold: p == null ? _couponThreshold : 0,
        couponCut: p == null ? _couponCut : 0,
      );
      widget.controller.commit();
      if (mounted) Navigator.of(context).pop();
    } on StateError catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = store.benefit(_pkgId);
    final appBar = AppBar(
      backgroundColor: pal.bg,
      elevation: 0,
      centerTitle: true,
      title: Text(tr('自用核销'),
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
    );
    final used = p == null ? 0 : store.benefitUsedCount(p.id);
    final left = p == null ? 0 : (p.total - used).clamp(0, p.total);
    final cut = _cutFor(p);
    final pay = _payFor(p);
    final acc = _accountId == null ? null : store.account(_accountId);
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: appBar,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            GestureDetector(
              onTap: _choosePkg,
              behavior: HitTestBehavior.opaque,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                    color: pal.surface,
                    borderRadius: BorderRadius.circular(kRadiusCard)),
                child: Row(
                  children: [
                    if (p != null)
                      icoGlyph(p.icon, size: 34)
                    else
                      Icon(Icons.confirmation_number_outlined,
                          size: 32, color: pal.tint),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p?.name ?? tr('不关联券包（满减券）'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: pal.label)),
                          const SizedBox(height: 2),
                          Text(
                              p != null
                                  ? '满 ${fmtMoney(p.charge)} 减 ${fmtMoney(p.cut)} · 剩余 $left 张'
                                  : (_couponCut > 0
                                      ? '满 ${fmtMoney(_couponThreshold)} 减 ${fmtMoney(_couponCut)} · 不占用已登记券包'
                                      : '券包以外可用 · 点此填写满减券'),
                              style: TextStyle(
                                  fontSize: 11.5, color: pal.secondary)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(Icons.chevron_right, size: 18, color: pal.tertiary),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 2),
              child: Text(tr('点上方可切换券包，或选「不关联券包」使用满减券'),
                  style: TextStyle(fontSize: 11, color: pal.tertiary)),
            ),
            if (p == null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
                decoration: BoxDecoration(
                  color: pal.surface,
                  borderRadius: BorderRadius.circular(kRadiusCard),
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
                          padding: const EdgeInsets.symmetric(vertical: 10),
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
                          _error = '';
                        }),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(tr('清除'),
                            style:
                                TextStyle(fontSize: 12, color: pal.secondary)),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              decoration: BoxDecoration(
                  color: pal.surface,
                  borderRadius: BorderRadius.circular(kRadiusCard)),
              child: Row(
                children: [
                  Text(tr('消费原价'),
                      style: TextStyle(fontSize: 13, color: pal.label)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _charge,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      textAlign: TextAlign.right,
                      decoration: const InputDecoration(
                        filled: false,
                        border: InputBorder.none,
                        hintText: '本次充电 / 消费原价',
                        contentPadding: EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(tr('元'),
                      style: TextStyle(fontSize: 12, color: pal.secondary)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                  color: pal.surface,
                  borderRadius: BorderRadius.circular(kRadiusCard)),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(tr('用券抵扣'),
                          style:
                              TextStyle(fontSize: 12.5, color: pal.secondary)),
                      Text('−¥${fmtMoney(cut)}',
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: pal.green)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(tr('实际支付（记入支出）'),
                          style:
                              TextStyle(fontSize: 12.5, color: pal.secondary)),
                      Text('¥${fmtMoney(pay)}',
                          style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              color: pal.label)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: _chooseAccount,
              behavior: HitTestBehavior.opaque,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                    color: pal.surface,
                    borderRadius: BorderRadius.circular(kRadiusCard)),
                child: Row(
                  children: [
                    Icon(Icons.account_balance_wallet_outlined,
                        size: 18, color: pal.tint),
                    const SizedBox(width: 10),
                    Text(tr('付款账户'),
                        style: TextStyle(fontSize: 13, color: pal.label)),
                    const Spacer(),
                    Text(acc?.name ?? '不指定',
                        style: TextStyle(fontSize: 13, color: pal.secondary)),
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right, size: 16, color: pal.tertiary),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
                '只记录实际支付的部分，计入日常收支并扣减付款账户；买券成本不会重复计入。自用节省（¥${fmtMoney(cut)}）仅用于回本分析，不计收支。',
                style: TextStyle(
                    fontSize: 11.5, color: pal.secondary, height: 1.5)),
            if (_error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_error,
                    style: TextStyle(fontSize: 12, color: pal.red)),
              ),
            const SizedBox(height: 18),
            SizedBox(
              height: 46,
              child: FilledButton(
                onPressed: _saving ? null : () => _save(p),
                style: FilledButton.styleFrom(
                  backgroundColor: pal.tint,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: Text(tr('确认自用'),
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
