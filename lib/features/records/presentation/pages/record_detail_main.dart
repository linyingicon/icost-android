part of 'record_detail_page.dart';

/// 账单详情（对齐 Web `App.openRecord`）
/// 结构：快捷操作（编辑 / 退款 / 存为模板 / 删除）→ 基本信息（可点就地改）
/// → 状态开关（报销 / 不计收支 / 不计预算）→ 照片。
class RecordDetailPage extends StatefulWidget {
  final AppController controller;
  final String recordId;

  /// 从列表点进来时带上原记录：历史脏数据可能缺 id 或未进索引，
  /// 此时仍应打开这条账单，而不是提示「账单不存在」。
  final Record? initialRecord;
  const RecordDetailPage(
      {super.key,
      required this.controller,
      required this.recordId,
      this.initialRecord});

  @override
  State<RecordDetailPage> createState() => _RecordDetailPageState();
}

class _RecordDetailPageState extends State<RecordDetailPage> with RouteAware {
  Store get store => widget.controller.store!;

  Route<dynamic>? _route;

  /// 打开本详情时，这笔账单是否已经存在于 store。
  /// 用于区分「历史脏数据未进索引」与「打开后被删除」：
  /// 前者允许用 initialRecord 兜底展示，后者必须判定为已删除并自动关闭详情，
  /// 否则从编辑页删除后返回时，旧的 initialRecord 会让详情一直留着不消失。
  late final bool _existedInStoreAtOpen;

  @override
  void initState() {
    super.initState();
    final id = widget.recordId;
    _existedInStoreAtOpen = store.index.byId.containsKey(id) ||
        store.state.records.any((r) => r.id == id);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _route) {
      if (_route != null) swipeRouteObserver.unsubscribe(this);
      _route = route;
      if (route != null) swipeRouteObserver.subscribe(this, route);
    }
  }

  /// 从本详情 push 出去的页面（如编辑页）删除账单后返回时，关闭本详情。
  @override
  void didPopNext() {
    if (!mounted || rec != null) return;
    // RouteObserver 通知发生在 Navigator._flushHistoryUpdates 期间，
    // 此时直接 pop 会触发 _debugLocked；延迟到下一帧再关闭。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    });
  }

  @override
  void dispose() {
    if (_route != null) swipeRouteObserver.unsubscribe(this);
    _route = null;
    super.dispose();
  }

  Record? get rec {
    final indexed = store.index.byId[widget.recordId];
    if (indexed != null) return indexed;
    // 索引与原始列表不一致时兜底扫描一次，避免「列表能看到、详情查不到」。
    for (final r in store.state.records) {
      if (r.id.isNotEmpty && r.id == widget.recordId) return r;
    }
    // 打开时存在、现在查不到 → 已被删除，不再回退 initialRecord。
    if (_existedInStoreAtOpen) return null;
    final initial = widget.initialRecord;
    if (initial != null && initial.id == widget.recordId) return initial;
    return null;
  }

  void _toast(String msg, {bool? ok}) => showAppToast(context, msg, ok: ok);

  /// 统一延迟到账入口：退款 / 报销只保留这一个按钮
  Future<void> _setupArrival(Record r) async {
    final ok = await showArrivalSetup(context, store: store, record: r);
    if (!ok) return;
    widget.controller.commit();
    if (mounted) setState(() {});
    _toast('已标记待到账');
  }

  /// 当前账单的待到账类型；null 表示不在待到账状态。
  String? _arrivalKind(Record r) {
    if (r.raw['refundStatus'] == 'pending') return 'refund';
    if (r.raw['claimStatus'] == 'pending') return 'claim';
    if (r.type == 'transfer' && r.pendingTransfer) return 'transfer';
    if ((r.type == 'expense' || r.type == 'income') && r.pendingSettlement) {
      return 'settlement';
    }
    return null;
  }

  /// 当前账单的「已到账」类型（完成态）；null 表示未走到账完成。
  /// 用于已到账后撤销、改回待到账（口径与 completedArrivals 一致）。
  String? _doneArrivalKind(Record r) {
    final raw = r.raw;
    if (r.type == 'expense' && raw['refunded'] == true) return 'refund';
    if (raw['claimStatus'] == 'done') return 'claim';
    if (r.type == 'transfer' &&
        raw['pendingTransfer'] != true &&
        (raw['transferArrivedAmount'] != null ||
            '${raw['transferExpectedAt'] ?? ''}'.isNotEmpty)) {
      return 'transfer';
    }
    if ((r.type == 'expense' || r.type == 'income') &&
        raw['pendingSettlement'] != true &&
        '${raw['settlementArrivedAt'] ?? ''}'.isNotEmpty) {
      return 'settlement';
    }
    if (raw['rcCreditRecord'] != true &&
        '${raw['rcStatus'] ?? ''}' == 'posted' &&
        (raw['rcPostLogs'] as List? ?? const []).isNotEmpty) {
      return 'rc';
    }
    return null;
  }

  /// 撤销到账：确认后改回待到账，回退已入账的余额与关联账单。
  Future<void> _undoDoneArrival(Record r, String kind) async {
    final ok = await askConfirm(
      context,
      '撤销到账？',
      '这笔会改回「待到账」状态，已计入的余额会相应回退。'
          '如果钱其实没到账，可在这里改回并重新登记。',
      okText: '撤销到账',
    );
    if (ok != true) return;
    final done = store.undoArrival(r.id, kind);
    if (!done) {
      _toast('撤销失败，请重试', ok: false);
      return;
    }
    widget.controller.commit();
    if (!mounted) return;
    setState(() {});
    _toast('已撤销到账，改回待到账');
  }

  double _arrivalTotal(Record r, String kind) =>
      (kind == 'transfer' ? (r.toAmount ?? r.amount) : r.amount).toDouble();

  double _arrivedAmount(Record r, String kind) {
    final key = switch (kind) {
      'refund' => 'refundArrivedAmount',
      'claim' => 'claimArrivedAmount',
      'transfer' => 'transferArrivedAmount',
      _ => 'settlementArrivedAmount',
    };
    return (num.tryParse('${r.raw[key] ?? 0}') ?? 0).toDouble();
  }

  /// 登记一笔到账（可部分金额 + 指定到账账户），替代原「延迟到账」页的同名操作。
  Future<void> _registerArrival(Record r, String kind) async {
    final remain = (_arrivalTotal(r, kind) - _arrivedAmount(r, kind))
        .clamp(0.0, double.infinity)
        .toDouble();
    if (remain <= 0) {
      _toast('该笔已全部到账');
      return;
    }
    final res = await _askArrival(r, kind, remain);
    if (res == null || !mounted) return;
    final take = res.amount;
    bool ok = false;
    switch (kind) {
      case 'refund':
        ok = store.settleRefund(r.id, amount: take, accountId: res.accountId) !=
            null;
        break;
      case 'claim':
        ok = store.settleClaim(r.id,
            amount: take,
            accountId: res.accountId,
            currency: res.currency,
            full: res.full);
        break;
      case 'transfer':
        ok = store.confirmTransferArrival(r.id,
            amount: take, accountId: res.accountId);
        break;
      case 'settlement':
        ok = store.confirmSettlementArrival(r.id,
            amount: take,
            accountId: res.accountId,
            currency: res.currency,
            full: res.full);
        break;
    }
    if (!ok) {
      _toast('登记失败，请重试', ok: false);
      return;
    }
    // 到账时一并登记的优惠记收入、手续费记支出，都进余额与统计
    final extras = store.addArrivalExtras(r.id,
        accountId: res.accountId, discount: res.discount, fee: res.fee);
    widget.controller.commit();
    if (!mounted) return;
    setState(() {});
    final cur = rec;
    final symbol = kind == 'transfer'
        ? symbolOf(cur?.toCurrency ?? r.toCurrency ?? r.currency)
        : symbolOf(r.currency);
    var msg = '已登记 $symbol${fmtMoney(take)}';
    if (extras > 0)
      msg += '，另记优惠 ${fmtMoney(res.discount)}、手续费 ${fmtMoney(res.fee)}';
    _toast(msg);
  }

  /// 取消待到账标记；已到账部分保留，未到账部分作废。
  Future<void> _cancelArrival(Record r, String kind) async {
    final isSettlement = kind == 'settlement';
    final ok = await askConfirm(
      context,
      '取消待到账？',
      isSettlement ? '已到账部分会保留为账单，未到账部分作废。' : '仅取消待到账标记，已到账部分和原账单都会保留。',
      okText: '取消待到账',
    );
    if (ok != true) return;
    final done = isSettlement
        ? store.cancelSettlement(r.id)
        : store.cancelTracking(r.id, kind);
    if (!done) {
      _toast('取消失败，请重试', ok: false);
      return;
    }
    widget.controller.commit();
    if (!mounted) return;
    setState(() {});
    _toast('已取消待到账');
  }

  /// 到账金额 + 到账账户 + 可选优惠 / 手续费弹层（从原「延迟到账」页迁入）。
  Future<
      ({
        num amount,
        String accountId,
        String currency,
        bool full,
        num discount,
        num fee
      })?> _askArrival(Record r, String kind, double remain) async {
    final accounts = store.state.accounts
        .where((a) =>
            !a.hidden &&
            a.type != 'rc' &&
            a.type != 'receivable' &&
            a.type != 'payable')
        .toList();
    // 分批到账：默认带出上一批用的卡；没有历史时用记账时的预设账户
    final batches = r.arrivalBatches;
    final lastAccountId = store.lastArrivalAccountId(r.id);
    var accountId = lastAccountId.isNotEmpty
        ? lastAccountId
        : switch (kind) {
            'claim' => '${r.raw['claimAccountId'] ?? ''}',
            'transfer' => '${r.raw['toAccountId'] ?? ''}',
            'settlement' => '${r.raw['settlementAccountId'] ?? r.accountId}',
            _ => r.accountId,
          };
    if (store.account(accountId) == null) {
      accountId = switch (kind) {
        'transfer' => '${r.raw['toAccountId'] ?? ''}',
        _ => r.accountId,
      };
    }
    if (store.account(accountId) == null && accounts.isNotEmpty) {
      accountId = accounts.first.id;
    }
    final total = _arrivalTotal(r, kind);
    final arrived = total - remain;
    final sourceCur = kind == 'transfer'
        ? (r.toCurrency ?? r.currency)
        : r.currency;
    final fxSupported = kind == 'claim' || kind == 'settlement';
    var fullSettle = true;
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

    currenciesOf(accountId);
    final ctl = TextEditingController(
        text: fmtMoney(currency == sourceCur
            ? remain
            : store.convert(remain, sourceCur, currency)));
    final discCtl = TextEditingController();
    final feeCtl = TextEditingController();
    final res = await showAppSheet<
            ({
          num amount,
          String accountId,
          String currency,
          bool full,
          num discount,
          num fee
        })>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(
              builder: (ctx, setSheet) {
                final accCurrencies = currenciesOf(accountId);
                final crossCur = fxSupported && currency != sourceCur;
                return SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      16, 10, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
                  child: SingleChildScrollView(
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
                            '${tr('应到账')} ${symbolOf(kind == 'transfer' ? r.toCurrency ?? r.currency : r.currency)}${fmtMoney(total)}'
                            ' · ${tr('已到账')} ${symbolOf(kind == 'transfer' ? r.toCurrency ?? r.currency : r.currency)}${fmtMoney(arrived)}'
                            ' · ${tr('剩余')} ${symbolOf(kind == 'transfer' ? r.toCurrency ?? r.currency : r.currency)}${fmtMoney(remain)}',
                            style: TextStyle(
                                fontSize: 11.5, color: pal.secondary)),
                        if (crossCur) ...[
                          const SizedBox(height: 4),
                          Text(
                              '按汇率折算约 ${symbolOf(currency)}${fmtMoney(store.convert(remain, sourceCur, currency))}，可修改为实际到账金额',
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
                                  style: TextStyle(
                                      fontSize: 11.5, color: pal.tint)),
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
                            final sym = symbolOf(kind == 'transfer'
                                ? r.toCurrency ?? r.currency
                                : r.currency);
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
                                      '$sym${fmtMoney((num.tryParse('${b['amount'] ?? 0}') ?? 0).toDouble())}',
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
                            value: store.account(accountId)?.displayName ??
                                '请选择',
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
                                  ctl.text = fmtMoney(currency == sourceCur
                                      ? remain
                                      : store.convert(
                                          remain, sourceCur, currency));
                                });
                              }
                            },
                          ),
                          if (fxSupported && accCurrencies.length > 1)
                            Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(14, 2, 14, 10),
                              child: Wrap(
                                spacing: 8,
                                children: accCurrencies.map((c) {
                                  return ChoiceChip(
                                    label: Text(c),
                                    selected: c == currency,
                                    onSelected: (_) {
                                      setSheet(() {
                                        final old = currency;
                                        currency = c;
                                        final v =
                                            num.tryParse(ctl.text.trim());
                                        if (v != null && v > 0) {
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
                                    fontSize: 10.5,
                                    color: pal.tertiary)),
                          ),
                          if (fullSettle)
                            Builder(builder: (_) {
                              final input =
                                  num.tryParse(ctl.text.trim()) ?? 0;
                              final isIncome = kind == 'claim' ||
                                  r.type == 'income';
                              final srcBase = store.convert(
                                  remain, sourceCur, store.baseCurrency());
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
                        const SizedBox(height: 12),
                        Text(tr('本次到账附带的优惠 / 手续费（选填，各自单独记一笔）'),
                            style: TextStyle(
                                fontSize: 11.5, color: pal.secondary)),
                        const SizedBox(height: 8),
                        card([
                          appNumberField(ctx,
                              label: '优惠（记收入）', ctl: discCtl, hint: '0'),
                          appNumberField(ctx,
                              label: '手续费（记支出）', ctl: feeCtl, hint: '0'),
                        ]),
                        const SizedBox(height: 16),
                        primaryButton('确定', () {
                          final v = num.tryParse(ctl.text.trim());
                          final sameCur = currency == sourceCur;
                          final fallback = sameCur
                              ? remain
                              : store.convert(remain, sourceCur, currency);
                          final take = v == null || v <= 0
                              ? fallback
                              : (sameCur && v > remain ? remain : v);
                          final disc = inputNumber(discCtl.text.trim());
                          final fee = inputNumber(feeCtl.text.trim());
                          Navigator.pop(ctx, (
                            amount: take,
                            accountId: accountId,
                            currency: currency,
                            full: crossCur && fullSettle,
                            discount: disc < 0 ? 0 : disc,
                            fee: fee < 0 ? 0 : fee
                          ));
                        }),
                      ],
                    ),
                  ),
                ),
              );
              },
            ));
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      ctl.dispose();
      discCtl.dispose();
      feeCtl.dispose();
    });
    return res;
  }

  /// RC 积分入账账单：改金额等同于直接改原消费账单的已到账积分。
  Future<void> _editRcCreditPoints(Record credit) async {
    final srcId = '${credit.raw['rcCreditOf'] ?? ''}';
    final src = store.records.where((x) => x.id == srcId).toList();
    if (src.isEmpty) {
      _toast('找不到对应的消费账单');
      return;
    }
    final source = src.first;
    final v = await appAskNumber(
      context,
      title: '实际到账积分（分）',
      initial: credit.amount.toDouble(),
      prefix: '',
    );
    if (v == null || !mounted || v < 0) return;
    if (!store.setRcArrivedPoints(source.id, v)) {
      _toast('修改失败');
      return;
    }
    widget.controller.commit();
    if (!mounted) return;
    if (v <= 0) {
      Navigator.of(context).pop();
      _toast('已改为 0 分，原消费恢复为未到账');
      return;
    }
    setState(() {});
    _toast('已改为 ${fmtMoney(v)} 分');
  }

  /// 换汇损益含费用明细：展示主单的手续费 / 优惠与含费用净损益。
  /// 仅作说明，不改变损益账单金额与收支统计口径（费用仍由独立账单计入）。
  Widget? _fxPnlBreakdownCard(Record r) {
    if (r.raw['fxPnl'] != true) return null;
    final fee = num.tryParse('${r.raw['fxFeeBase'] ?? 0}') ?? 0;
    final disc = num.tryParse('${r.raw['fxDiscountBase'] ?? 0}') ?? 0;
    if (fee <= 0 && disc <= 0) return null;
    final net = num.tryParse('${r.raw['fxNetPnl'] ?? 0}') ?? 0;
    final hide = store.state.hideAmounts;
    String money(num v) =>
        hide ? '****' : '${symbolOf(r.currency)}${fmtMoney(v)}';
    final parts = <String>[
      if (fee > 0) '手续费 ${money(fee)}',
      if (disc > 0) '优惠 ${money(disc)}',
    ];
    final netText = hide ? '****' : '${net >= 0 ? '+' : '-'}${money(net.abs())}';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: pal.blueSoft,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('含费用明细',
                style: TextStyle(fontSize: 12, color: pal.secondary)),
            const SizedBox(height: 4),
            Text(parts.join(' · '),
                style: TextStyle(fontSize: 12.5, color: pal.label)),
            const SizedBox(height: 2),
            Text('含费用净损益 $netText',
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: net >= 0 ? pal.posGreen : pal.red)),
          ],
        ),
      ),
    );
  }

  /// RC 积分入账账单：一列显示「总积分 / 已获得积分」，并可跳到原消费账单。
  /// 积分口径与外部流水、积分总览共用 rcSettledPoints / rcPostablePoints。
  Widget? _rcCreditSummaryCard(Record credit) {
    if (credit.raw['rcCreditRecord'] != true) return null;
    final srcId = '${credit.raw['rcCreditOf'] ?? ''}';
    Record? src;
    if (srcId.isNotEmpty) {
      for (final x in store.records) {
        if (x.id == srcId) {
          src = x;
          break;
        }
      }
    }
    final hide = store.state.hideAmounts;
    String pts(num v) => hide ? '****' : '${fmtMoney(v, decimals: 0)} 分';
    // 总积分 = 源单可入账整数分；已获得 = 源单当前已到账分。
    // 源单缺失时（异常数据）退回展示账单自身金额，保证仍有可读数字。
    final total = src != null ? src.rcPostPoints : credit.amount.toDouble();
    final arrived =
        src != null ? rcSettledPoints(src.raw) : credit.amount.toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        groupTitle('积分概览'),
        card([
          _kv(
            '总积分',
            Text(
              pts(total),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ),
          _kv(
            '已获得积分',
            Text(pts(arrived),
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: pal.green)),
          ),
          if (src != null)
            _kv(
                '关联消费',
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(src.note.isEmpty ? '查看原消费账单' : src.note,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: pal.tint)),
                  ],
                ), onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => RecordDetailPage(
                    controller: widget.controller, recordId: srcId),
              ));
              if (mounted) setState(() {});
            }),
        ]),
      ],
    );
  }

  /// 只改个别字段时补齐 updateRecord 需要的完整字段，避免把其它字段清空
  void _commit(Map<String, dynamic> changes, String msg) {
    final r = rec;
    if (r == null) return;
    final input = <String, dynamic>{
      'type': r.type,
      'amount': r.amount,
      'currency': r.currency,
      'catId': r.catId,
      'accountId': r.accountId,
      if (r.type == 'transfer') 'toAccountId': r.toAccountId ?? '',
      // 转账必须带上到账币种：否则 updateRecord 会回落到转入账户主币种，
      // 跨境/多币种转账的到账金额被按错误币种重新折算。
      if (r.type == 'transfer') 'toCurrency': r.toCurrency ?? '',
      // 仅手动填写过的到账金额才原样保留；自动折算的仍按汇率重算。
      if (r.type == 'transfer' && r.toAmountManual) 'toAmount': r.toAmount,
      'note': r.note,
      'date': r.date,
      'photo': r.photo,
      'fee': r.fee,
      'discount': r.discount,
      'tagIds': r.tagIds,
      'excludeFromStats': r.excludeFromStats,
      'excludeFromBudget': r.excludeFromBudget,
      'ledger': r.ledger.isEmpty ? store.state.ledger : r.ledger,
      ...changes,
    };
    store.updateRecord(r.id, input);
    widget.controller.commit();
    if (mounted) setState(() {});
    if (msg.isNotEmpty) _toast(msg);
  }

  /// 跨境支付通：点到账金额改成银行实际入账数，汇率按新金额重算。
  Future<void> _editCrossBorderArrival(Record r) async {
    final toCur = r.toCurrency ?? r.currency;
    final v = await appAskNumber(
      context,
      title: '实际到账金额（$toCur）',
      initial: (r.toAmount ?? r.amount).toDouble(),
      prefix: symbolOf(toCur),
    );
    if (v == null || !mounted || v < 0) return;
    _commit(<String, dynamic>{
      'toAmount': v,
      'extra': <String, dynamic>{'toAmountManual': true},
    }, '到账金额已更新，汇率已重算');
  }

  /// 跨境转账信息卡：渠道、转出 / 到账金额、实际汇率（可点到账金额改）。
  Widget _crossBorderCard(Record r) {
    final hide = store.state.hideAmounts;
    final toCur = r.toCurrency ?? r.currency;
    final valueStyle = TextStyle(fontSize: 14, color: pal.label);
    String money(double v) => hide ? '****' : fmtMoney(v);
    final rate = store.crossBorderRateOf(r);
    final savedRef = r.raw['xborderRefRate'];
    final refRate = savedRef is num && savedRef > 0
        ? savedRef.toDouble()
        : store.convert(1, r.currency, toCur);
    final actualText =
        rate > 0 ? '1 ${r.currency} = ${rate.toStringAsFixed(4)} $toCur' : '—';
    return card([
      _kv(
        '支付渠道',
        Text(tr('跨境支付通'), style: valueStyle),
      ),
      _kv(
        '转出金额',
        Text('${symbolOf(r.currency)} ${money(r.amount.toDouble())}',
            style: valueStyle),
      ),
      _kv(
        '到账金额',
        Text('${symbolOf(toCur)} ${money((r.toAmount ?? r.amount).toDouble())}',
            style: valueStyle),
        onTap: () => _editCrossBorderArrival(r),
      ),
      _kv(
          '实际汇率',
          Text(actualText,
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w600, color: pal.tint))),
      if (rate > 0 && (rate - refRate).abs() > 0.00005)
        _kv(
          '参考汇率',
          Text('1 ${r.currency} = ${refRate.toStringAsFixed(4)} $toCur',
              style: TextStyle(fontSize: 13, color: pal.tertiary)),
        ),
    ]);
  }

  /// 香港→内地回程：与去程配对的人民币往返损益（红赚绿亏）。
  Widget _roundTripCard(CrossBorderRoundTrip trip) {
    final hide = store.state.hideAmounts;
    String money(double v) => hide ? '****' : fmtMoney(v);
    final flat = trip.diff.abs() < 0.005;
    final win = trip.diff > 0;
    final tone = flat ? pal.secondary : (win ? pal.red : pal.green);
    final savedDate = trip.savedAt == null || '${trip.savedAt}'.length < 10
        ? ''
        : '${trip.savedAt}'.substring(0, 10);
    final diffText = flat
        ? '¥0.00'
        : '${win ? '+' : '-'}¥${money(trip.diff.abs())}'
            '（${win ? '+' : '-'}${trip.diffPct.abs().toStringAsFixed(2)}%）';
    return card([
      _kv(
        trip.fromSaved
            ? '去程投入（估算）'
            : trip.multi
                ? '去程投入（${trip.outbounds.length} 笔）'
                : '去程投入',
        Text('¥ ${money(trip.spentCny)}',
            style: TextStyle(fontSize: 14, color: pal.label)),
        onTap: trip.fromSaved
            ? null
            : () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => RecordDetailPage(
                    controller: widget.controller,
                    recordId: trip.outbound.id))),
      ),
      _kv(
        '去程港币',
        Text('HK\$ ${money(trip.outHkd)}',
            style: TextStyle(fontSize: 14, color: pal.label)),
      ),
      if (trip.multi || trip.fromSaved)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 12, 6),
          child: Text(
              trip.fromSaved
                  ? '沿用已保存的整体汇率：去程约 1 人民币 = ${trip.outRate.toStringAsFixed(4)} 港币'
                      ' · 回程 1 港币 = ${trip.backRate.toStringAsFixed(4)} 人民币'
                      '${savedDate.isEmpty ? '' : '（$savedDate 保存）'}'
                  : '多次换汇整体计算：去程约 1 人民币 = ${trip.outRate.toStringAsFixed(4)} 港币'
                      ' · 回程 1 港币 = ${trip.backRate.toStringAsFixed(4)} 人民币',
              style: TextStyle(fontSize: 10.5, color: pal.tertiary)),
        ),
      _kv(
        '本次到账',
        Text('¥ ${money(trip.receivedCny)}',
            style: TextStyle(fontSize: 14, color: pal.label)),
      ),
      _kv(
        '往返损益',
        Text(diffText,
            style: TextStyle(
                fontSize: 15, fontWeight: FontWeight.w700, color: tone)),
      ),
      if (trip.partial)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 12, 10),
          child: Text('本次仅转回 ${fmtMoney(trip.usedHkd)} 港币，去程投入按港币占比折算',
              style: TextStyle(fontSize: 10.5, color: pal.tertiary)),
        ),
    ]);
  }

  Color get _tone {
    final r = rec;
    if (r == null) return pal.label;
    if (r.isDiscount) return pal.green;
    if (r.type == 'income') return pal.green;
    if (r.type == 'transfer') return pal.label;
    return pal.red;
  }

  String _channelText(String c) {
    switch (c) {
      case 'applepay':
        return 'Apple Pay';
      case 'unionpay_qr':
        return '银联二维码';
      case 'wechat_alipay':
        return '微信 / 支付宝';
      case 'card':
        return '线下刷卡';
      default:
        return c;
    }
  }

  String _rateText(double rate) {
    final pct = rate * 100;
    return pct == pct.roundToDouble() ? '${pct.toInt()}%' : '$pct%';
  }

  String _typeLabel(String type, {bool isDiscount = false}) => isDiscount
      ? '优惠'
      : type == 'income'
          ? '收入'
          : type == 'transfer'
              ? '转账'
              : '支出';

  @override
  Widget build(BuildContext context) {
    final r = rec;
    if (r == null) {
      // 账单已被删除（例如从「编辑」页删除后返回，或底层详情仍开着）：
      // 自动关闭本详情层，避免停留在「账单不存在」页让用户误以为弹窗关不掉。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
      return IcosPage(
        title: '账单详情',
        children: [
          const SizedBox(height: 40),
          emptyState(
              icon: Icons.receipt_long_outlined,
              title: '账单不存在',
              text: '可能已被删除'),
        ],
      );
    }
    // 余额调整 / 账户创建：名称、图标、颜色与账单页、账户详情保持一致
    final face = recordFace(store, r);
    // 系统账单：类型就是名字本身，只能改金额和日期，其它字段一律只读
    final system = face.isSystem;
    // 股票当日盈亏 / RC 积分入账由系统自动生成，金额 / 日期也一并锁定
    final locked = r.raw['stockPnl'] == true ||
        r.extra['stockPnl'] == true ||
        r.raw['rcCreditRecord'] == true;
    final acc = store.account(r.accountId);
    final toAcc = r.type == 'transfer' ? store.account(r.toAccountId) : null;
    final hide = store.state.hideAmounts;
    final amountText = hide
        ? '****'
        : '${r.isDiscount ? '+' : r.type == 'expense' ? '-' : r.type == 'income' ? '+' : ''}'
            '${symbolOf(r.currency)}${fmtMoney(r.amount)}';
    final tagIds = r.tagIds.toSet();
    final tags = store.state.tags.where((t) => tagIds.contains(t.id)).toList();
    final ledger = r.ledger.isEmpty ? store.state.ledger : r.ledger;
    final claimAcc = store.account('${r.raw['claimAccountId']}');
    final claimAt = '${r.raw['claimExpectedAt'] ?? ''}';
    final refundAt = '${r.raw['refundExpectedAt'] ?? ''}';
    // 退款 / 报销合并为一个「延迟到账」状态
    final arrivalText = r.refundStatus == 'pending'
        ? '退款待到账${refundAt.isEmpty ? '' : ' · $refundAt'}'
        : r.claimStatus == 'pending'
            ? '报销待到账${claimAcc == null ? '' : ' · ${claimAcc.name}'}${claimAt.isEmpty ? '' : ' · $claimAt'}'
            : r.claimStatus == 'done'
                ? '已报销'
                : r.refunded
                    ? '已退款'
                    : '未设置';
    final arrivalPending =
        r.refundStatus == 'pending' || r.claimStatus == 'pending';
    final arrivalEditable = r.type == 'expense' &&
        !system &&
        !r.refunded &&
        r.claimStatus != 'done';
    final feeSide = '${r.raw['feeSide'] ?? 'to'}';
    final feeSideText = feeSide == 'from' ? '转出卡' : '转入卡';
    final feeSideAcc = feeSide == 'from' ? acc : toAcc;
    // 优惠归属：老数据没有 discountSide 时跟随手续费
    final rawDiscountSide = '${r.raw['discountSide'] ?? ''}';
    final discountSide = rawDiscountSide == 'from' || rawDiscountSide == 'to'
        ? rawDiscountSide
        : feeSide;
    final discountSideText = discountSide == 'from' ? '转出卡' : '转入卡';
    final discountSideAcc = discountSide == 'from' ? acc : toAcc;

    final aaBill = store.aaOf(r);
    final showAa = aaBill != null &&
        r.companionOf == null &&
        r.raw['aaTransfer'] != true &&
        r.raw['aaPay'] != true;

    return IcosPage(
      title: '账单详情',
      children: [
        if (showAa) ...[
          groupTitle('AA 分摊'),
          _aaCard(aaBill),
        ],
        groupTitle('快捷操作'),
        _quickCard(r, system),
        groupTitle('基本信息'),
        card([
          _kv(
              '金额',
              Text(amountText,
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: _tone,
                      fontFeatures: const [FontFeature.tabularFigures()])),
              onTap: r.raw['rcCreditRecord'] == true
                  ? () => _editRcCreditPoints(r)
                  : (locked ? null : () => _editAmount(r))),
          _kv(
            system ? '类型' : '分类',
            Row(mainAxisSize: MainAxisSize.min, children: [
              iconTile(
                icon: face.icon,
                fallback: face.name.isEmpty ? '其' : face.name.substring(0, 1),
                color: face.color,
                size: 24,
                radius: 7,
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(face.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: pal.label)),
              ),
              // 系统账单的类型就是名字本身，不再标「支出 / 收入」
              if (!system) ...[
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                      color: pal.surfaceAlt,
                      borderRadius: BorderRadius.circular(5)),
                  child: Text(_typeLabel(r.type, isDiscount: r.isDiscount),
                      style: TextStyle(fontSize: 10, color: pal.secondary)),
                ),
              ],
            ]),
            onTap: system ? null : () => _editCategory(r),
          ),
          _kv(
              '日期',
              Text(_dateText(r.date),
                  style: TextStyle(fontSize: 14, color: pal.label)),
              onTap: locked ? null : () => _editDate(r)),
          _kv(
            '账户',
            Text(
              r.type == 'transfer'
                  ? '${acc?.name ?? '无'} → ${toAcc?.name ?? '无'}'
                  : (acc?.name ?? '无'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: pal.label),
            ),
            onTap: system ? null : () => _editAccount(r),
          ),
          if (r.type == 'transfer' && r.pendingTransfer)
            _kv(
              '到账状态',
              Text(
                '待到账'
                '${r.transferArrivedAmount > 0 ? ' · 已到 ${symbolOf(r.toCurrency ?? r.currency)}${fmtMoney(r.transferArrivedAmount)}/${fmtMoney((r.toAmount ?? r.amount).toDouble())}' : ''}'
                '${r.transferExpectedAt.isEmpty ? '' : ' · 预计 ${r.transferExpectedAt}'}',
                style: TextStyle(fontSize: 14, color: pal.orange),
              ),
            ),
          if (r.type == 'transfer' &&
              !r.pendingTransfer &&
              '${r.raw['transferArrivedAt'] ?? ''}'.isNotEmpty)
            _kv(
              '到账状态',
              Text(tr('已到账'),
                  style: TextStyle(fontSize: 14, color: pal.secondary)),
            ),
          if ((r.type == 'expense' || r.type == 'income') &&
              r.pendingSettlement)
            _kv(
              '到账状态',
              Text(
                '待入账'
                '${r.raw['settlementArrivedAmount'] != null && (num.tryParse('${r.raw['settlementArrivedAmount']}') ?? 0) > 0 ? ' · 已入 ${symbolOf(r.currency)}${fmtMoney((num.tryParse('${r.raw['settlementArrivedAmount']}') ?? 0).toDouble())}/${fmtMoney(r.amount.toDouble())}' : ''}'
                '${r.settlementExpectedAt.isEmpty ? '' : ' · 预计 ${r.settlementExpectedAt}'}',
                style: TextStyle(fontSize: 14, color: pal.orange),
              ),
            ),
          if ((r.type == 'expense' || r.type == 'income') &&
              !r.pendingSettlement &&
              '${r.raw['settlementArrivedAt'] ?? ''}'.isNotEmpty)
            _kv(
              '到账状态',
              Text(tr('已到账 · 可撤销'),
                  style: TextStyle(fontSize: 14, color: pal.secondary)),
            ),
          if (r.channel.isNotEmpty)
            _kv(
                '支付渠道',
                Text(_channelText(r.channel),
                    style: TextStyle(fontSize: 14, color: pal.label))),
          if (r.cashbackAmount > 0)
            _kv(
                '预计返现',
                Text(
                    '+${symbolOf(r.currency)}${fmtMoney(r.cashbackAmount)}'
                    '（${r.cashbackBank == 'boc' ? '中银' : '汇丰'} ${_rateText(r.cashbackRate)}）',
                    style: TextStyle(fontSize: 14, color: pal.green))),
          _kv(
            '备注',
            Text(r.note.isEmpty ? '无' : r.note,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                    fontSize: 14,
                    color: r.note.isEmpty ? pal.tertiary : pal.label)),
            onTap: system ? null : () => _editNote(r),
          ),
          if (!system) ...[
            if (tags.isNotEmpty)
              _kv(
                '标签',
                Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  alignment: WrapAlignment.end,
                  children: [
                    for (final t in tags)
                      tagChip(t.name, t.color, fontSize: 11),
                  ],
                ),
                onTap: () => _editTags(r),
              )
            else
              _kv(
                  '标签',
                  Text(tr('无'),
                      style: TextStyle(fontSize: 14, color: pal.tertiary)),
                  onTap: () => _editTags(r)),
            _kv('账本',
                Text(ledger, style: TextStyle(fontSize: 14, color: pal.label)),
                onTap: () => _pickLedger(r)),
          ],
          if (r.fee > 0 && !store.records.any((x) => x.companionOf == r.id))
            _kv(
                '手续费',
                Text('${symbolOf(r.currency)}${fmtMoney(r.fee)}',
                    style: TextStyle(fontSize: 14, color: pal.label))),
          if (r.discount > 0 &&
              !store.records.any((x) => x.companionOf == r.id))
            _kv(
                '优惠',
                Text('-${symbolOf(r.currency)}${fmtMoney(r.discount)}',
                    style: TextStyle(fontSize: 14, color: pal.green))),
          // 转账的手续费 / 优惠分别记在哪张卡
          if (r.type == 'transfer' && r.fee > 0)
            _kv(
                '手续费记入',
                Text('$feeSideText · ${feeSideAcc?.name ?? '无'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: pal.label))),
          if (r.type == 'transfer' && r.discount > 0)
            _kv(
                '优惠记入',
                Text('$discountSideText · ${discountSideAcc?.name ?? '无'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: pal.label))),
          if (r.refunded)
            _kv(
                '退款',
                Text(tr('已退款'),
                    style: TextStyle(fontSize: 14, color: pal.secondary))),
          if (r.type == 'expense' && !system)
            _kv(
              r.type == 'expense' ? '报销入账' : '延时到账',
              Text(arrivalText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 14,
                      color: arrivalPending
                          ? pal.tint
                          : arrivalEditable
                              ? pal.secondary
                              : pal.secondary)),
              onTap: arrivalEditable ? () => _setupArrival(r) : null,
            ),
          if ('${r.raw['installment'] ?? ''}'.isNotEmpty)
            _kv(
                '分期',
                Text('${r.raw['installment']} 期',
                    style: TextStyle(fontSize: 14, color: pal.label))),
        ]),
        if (_fxPnlBreakdownCard(r) case final fxCard?) fxCard,
        if (_rcCreditSummaryCard(r) case final rcCard?) rcCard,
        if (r.type == 'transfer' &&
            (r.raw['xborder'] == true ||
                store.isCrossBorderTransfer(acc, toAcc) ||
                store.isReverseCrossBorderTransfer(acc, toAcc))) ...[
          groupTitle('跨境转账'),
          _crossBorderCard(r),
        ],
        if (r.type == 'transfer' && store.crossBorderRoundTrip(r) != null) ...[
          groupTitle('往返损益'),
          _roundTripCard(store.crossBorderRoundTrip(r)!),
        ],
        if (r.type == 'expense' && !system) ...[
          groupTitle('状态'),
          card([
            _switchRow(
                '不计收支',
                r.excludeFromStats ? '已开启' : '已关闭',
                r.excludeFromStats,
                (v) => _commit(
                    {'excludeFromStats': v}, v ? '已设为不计入收支统计' : '已恢复计入收支统计')),
            _switchRow(
                '不计预算',
                r.excludeFromBudget ? '已开启' : '已关闭',
                r.excludeFromBudget,
                (v) => _commit(
                    {'excludeFromBudget': v}, v ? '已设为不计入预算' : '已恢复计入预算')),
          ]),
        ],
        if (r.photo != null && r.photo!.isNotEmpty) ...[
          groupTitle('凭证照片'),
          Row(
            children: [
              RecordPhotoField(
                value: r.photo,
                compact: true,
                onChanged: (v) async {
                  final old = r.photo;
                  if (v == null) {
                    _commit({'photo': null}, '已移除凭证照片');
                  } else {
                    _commit({'photo': v}, '凭证照片已更新');
                  }
                  // 先让记录脱离旧路径，再判断是否还有别的账单引用
                  await discardRecordPhotoIfOrphan(store, old);
                },
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '点击照片可查看大图、替换或移除',
                  style: TextStyle(fontSize: 12, color: pal.tertiary),
                ),
              ),
            ],
          ),
        ] else ...[
          groupTitle('凭证照片'),
          RecordPhotoField(
            value: null,
            compact: true,
            onChanged: (v) {
              if (v == null) return;
              _commit({'photo': v}, '凭证照片已添加');
            },
          ),
        ],
        const SizedBox(height: 12),
      ],
    );
  }

  // ---------- 快捷操作 ----------

  Widget _quickCard(Record r, bool system) {
    final items = <(String, IconData, Color, VoidCallback)>[
      // 系统账单只允许改金额 / 日期，因此不提供整单编辑、退款、存模板
      if (!system) ('编辑', Icons.edit_outlined, pal.tint, () => _editFull(r)),
      // 退款 / 报销合并成一个「延迟到账」入口
      if (!system &&
          r.type == 'expense' &&
          _arrivalKind(r) == null &&
          (r.refunded || r.claimStatus != 'done'))
        (
          r.refunded ? '撤销退款' : '报销入账',
          r.refunded ? Icons.undo : Icons.schedule_outlined,
          pal.tint,
          () async {
            if (r.refunded) {
              store.cancelRefund(r.id);
              _commit({}, '已撤销退款');
            } else {
              await _setupArrival(r);
            }
          },
        ),
      if (!system)
        (
          '存为模板',
          Icons.bookmark_border,
          pal.tint,
          () {
            store.addTemplate({
              'id':
                  'tpl${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
              'name': (r.note.isEmpty
                  ? (store.category(r.catId)?.name ?? '模板')
                  : r.note),
              'amount': r.amount,
              'currency': r.currency,
              'type': r.type,
              'catId': r.catId,
              'accountId': r.accountId,
              'note': r.note,
              'tagIds': r.tagIds,
            });
            widget.controller.commit();
            _toast('已存为记账模板');
          }
        ),
      // 待到账统一入口：部分到账登记 / 取消，替代原「延迟到账」页
      if (!system && _arrivalKind(r) != null)
        (
          '登记到账',
          Icons.check_circle_outline,
          pal.green,
          () => _registerArrival(r, _arrivalKind(r)!),
        ),
      if (!system &&
          ['refund', 'claim', 'settlement'].contains(_arrivalKind(r)))
        (
          '取消待到账',
          Icons.cancel_outlined,
          pal.red,
          () => _cancelArrival(r, _arrivalKind(r)!),
        ),
      if (r.raw['rcCreditRecord'] == true)
        (
          '修改积分',
          Icons.tune,
          pal.tint,
          () => _editRcCreditPoints(r),
        ),
      // 已到账：撤销到账、改回待到账（退款走上面的「撤销退款」，避免重复）
      if (!system &&
          _arrivalKind(r) == null &&
          ['claim', 'transfer', 'settlement', 'rc']
              .contains(_doneArrivalKind(r)))
        (
          '撤销到账',
          Icons.undo,
          pal.orange,
          () => _undoDoneArrival(r, _doneArrivalKind(r)!),
        ),
      ('删除', Icons.delete_outline, pal.red, () => _delete(r)),
    ];

    return Container(
      decoration: BoxDecoration(
          color: pal.surface, borderRadius: BorderRadius.circular(kRadiusCard)),
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      child: Row(
        children: [
          for (final it in items)
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: it.$4,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    children: [
                      Icon(it.$2, size: 22, color: it.$3),
                      const SizedBox(height: 5),
                      Text(it.$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: it.$3)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ---------- 行 ----------

  Widget _kv(String label, Widget value, {VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 11, 12, 11),
        child: Row(
          children: [
            SizedBox(
              width: 62,
              child: Text(label,
                  style: TextStyle(fontSize: 13, color: pal.secondary)),
            ),
            Expanded(
              child: Align(alignment: Alignment.centerRight, child: value),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, size: 16, color: pal.chevron),
            ],
          ],
        ),
      ),
    );
  }

  Widget _switchRow(String label, String valueText, bool value,
      ValueChanged<bool> onChanged) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 12, 6),
      child: Row(
        children: [
          Text(label, style: TextStyle(fontSize: 13, color: pal.label)),
          const Spacer(),
          Text(valueText,
              style: TextStyle(fontSize: 11.5, color: pal.tertiary)),
          const SizedBox(width: 8),
          icosSwitch(value, onChanged),
        ],
      ),
    );
  }

  String _dateText(String d) {
    if (d.length < 16) return d;
    final day = d.substring(0, 10);
    final time = d.substring(11, 16);
    final week = ['一', '二', '三', '四', '五', '六', '日'];
    final dt = DateTime.tryParse(day);
    return dt == null ? '$day $time' : '$day 周${week[dt.weekday - 1]} $time';
  }

  // ---------- 编辑动作 ----------

  /// 原地改分类：一级网格 + 二级面板，对齐记账页，不跳完整编辑页
  Future<void> _editCategory(Record r) async {
    final pickedCat = await showAppSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) =>
            _CategorySheet(store: store, type: r.type, currentId: r.catId));
    if (pickedCat == null || pickedCat == r.catId) return;
    _commit({'catId': pickedCat}, '分类已更新');
  }

  /// 原地改日期：日期 + 时间，写回与记账页一致的 YYYY-MM-DDTHH:mm
  Future<void> _editDate(Record r) async {
    final dt = DateTime.tryParse(r.date) ?? DateTime.now();
    final day = await showAppDatePicker(
      context: context,
      initialDate: dt,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (day == null || !mounted) return;
    final time = await showAppTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: dt.hour, minute: dt.minute),
    );
    if (time == null) return;
    final date =
        '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}'
        'T${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    if (date == r.date) return;
    _commit({'date': date}, '日期已更新');
  }

  /// 原地改账户：普通账单单选，转账分别选出账/入账账户
  Future<void> _editAccount(Record r) async {
    final result = await showAppSheet<Map<String, String?>>(
      context: context,
      builder: (ctx) => _AccountSheet(
        store: store,
        type: r.type,
        accountId: r.accountId,
        toAccountId: r.toAccountId,
        ledger: r.ledger.isEmpty ? store.state.ledger : r.ledger,
      ),
    );
    if (result == null) return;
    final changes = <String, dynamic>{'accountId': result['accountId'] ?? ''};
    if (r.type == 'transfer')
      changes['toAccountId'] = result['toAccountId'] ?? '';
    _commit(changes, '账户已更新');
  }

  /// 原地改标签：多选后直接写回
  Future<void> _editTags(Record r) async {
    // 补齐渠道标签，保证可以直接在标签列表里设置支付渠道
    if (r.type == 'expense') {
      for (final c in Store.channelTagNames.keys) {
        store.ensureChannelTag(c);
      }
    }
    final picked = await showAppSheet<List<String>>(
      context: context,
      builder: (ctx) => _TagSheet(store: store, tagIds: r.tagIds),
    );
    if (picked == null) return;
    // 支付渠道并入标签：勾选渠道标签即视为设置渠道，并保证一笔账单只有一个
    final channel = store.channelFromTagIds(picked);
    final chIds = store.channelTagIds();
    final clean = picked.where((id) => !chIds.contains(id)).toList();
    if (channel.isNotEmpty) {
      final t = store.ensureChannelTag(channel);
      if (t != null) clean.add(t.id);
    }
    final before = r.tagIds.toList()..sort();
    final after = clean.toList()..sort();
    if (before.join(',') == after.join(',') && r.channel == channel) return;
    _commit({'tagIds': clean, 'channel': channel}, '标签已更新');
  }

  Future<void> _editFull(Record r) async {
    await Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => EditorPage(
        controller: widget.controller,
        defaultMonth: r.monthKey,
        record: r,
      ),
    ));
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _editNote(Record r) async {
    final ctl = TextEditingController(text: r.note);
    final text = await showAppDialog<String>(
      context: context,
      builder: (ctx) => AppDialog(
        backgroundColor: pal.surface,
        title: Text(tr('备注'), style: TextStyle(fontSize: 16, color: pal.label)),
        content: TextField(
          controller: ctl,
          maxLines: 3,
          minLines: 1,
          style: TextStyle(fontSize: 14, color: pal.label),
          decoration: const InputDecoration(hintText: '写点什么…'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: Text(tr('取消'))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, ctl.text.trim()),
              child: Text(tr('确定'))),
        ],
      ),
    );
    if (text == null) return;
    _commit({'note': text}, '备注已更新');
  }

  Widget _aaCard(Map bill) {
    final symbol = symbolOf('${bill['currency'] ?? store.baseCurrency()}');
    final myShare = num.tryParse('${bill['myShare'] ?? 0}') ?? 0;
    final unpaid = store.aaUnpaid(bill);
    final settled = '${bill['status'] ?? ''}' == 'settled';
    return GestureDetector(
      onTap: () async {
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => AaDetailPage(
              controller: widget.controller, aaId: '${bill['id']}'),
        ));
        if (mounted) setState(() {});
      },
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: BorderRadius.circular(kRadiusTile)),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${bill['people'] ?? 2} 人分摊',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: pal.label)),
                  const SizedBox(height: 4),
                  Text(
                      '我的份额 $symbol${fmtMoney(myShare)} · '
                      '${settled || unpaid <= 0 ? '已结清' : '待收 $symbol${fmtMoney(unpaid)}'}',
                      style: TextStyle(
                          fontSize: 12,
                          color: settled || unpaid <= 0
                              ? pal.posGreen
                              : pal.orange)),
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: pal.chevron),
          ],
        ),
      ),
    );
  }

  Future<void> _editAmount(Record r) async {
    if (r.raw['aaId'] != null &&
        r.raw['aaTransfer'] != true &&
        r.raw['aaPay'] != true) {
      _toast('AA 账单请用「编辑」修改整单金额');
      return;
    }
    var expr = r.amount == r.amount.roundToDouble()
        ? r.amount.toInt().toString()
        : '${r.amount}';
    final saved = await showAppSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Container(
          decoration: BoxDecoration(
            color: pal.bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
                  child: Row(
                    children: [
                      Text(tr('修改金额'),
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: pal.label)),
                      const Spacer(),
                      Text('${symbolOf(r.currency)}$expr',
                          style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: pal.label)),
                      const SizedBox(width: 10),
                      TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: Text(tr('取消'))),
                    ],
                  ),
                ),
                Keypad(
                  expression: expr,
                  editing: true,
                  onChanged: (v) => setSheet(() => expr = v),
                  onDone: () => Navigator.pop(ctx, true),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (saved != true) return;
    // 支持算式：没按「=」直接保存时也按算式求值（2 位小数）
    final evaluated = Keypad.evaluate(expr);
    final v = evaluated == null ? null : (evaluated * 100).round() / 100;
    if (v == null || v <= 0) {
      _toast('金额需大于 0');
      return;
    }
    _commit({'amount': v}, '金额已更新');
  }

  Future<void> _pickLedger(Record r) async {
    final cur = r.ledger.isEmpty ? store.state.ledger : r.ledger;
    // 封账账本只读：直接改 raw['ledger'] 会绕过 updateRecord 的封账校验，
    // 必须在这里先拦住，否则可以把账单移出/移入已封账账本。
    if (store.ledgerIsClosed(cur)) {
      _toast('「$cur」已封账，不能修改账单', ok: false);
      return;
    }
    final picked = await showAppSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(tr('选择账本'),
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: pal.label)),
                    ),
                  ),
                  for (final l in store.state.ledgers)
                    // 已封账账本不能作为目标账本
                    if (!l.closed)
                      pickRow(
                        title: l.name,
                        selected: l.name == cur,
                        onTap: () => Navigator.pop(ctx, l.name),
                      ),
                  const SizedBox(height: 6),
                ],
              ),
            ));
    if (picked == null || picked == cur) return;
    if (!mounted) return;
    if (store.ledgerIsClosed(picked)) {
      _toast('「$picked」已封账，不能移入', ok: false);
      return;
    }
    final raw = rec?.raw;
    if (raw == null) return;
    // 关联流水（退款/报销收入、手续费/优惠从属单）必须跟着换账本，
    // 否则会残留在原账本里成为孤立流水。
    for (final e in store.state.records) {
      final er = e.raw;
      if (er == raw) continue;
      if ('${er['linkId'] ?? ''}' == r.id ||
          '${er['companionOf'] ?? ''}' == r.id) {
        er['ledger'] = picked;
      }
    }
    raw['ledger'] = picked;
    store.markRecordsChanged();
    widget.controller.commit();
    setState(() {});
    _toast('账本已更新');
  }

  Future<void> _delete(Record r) async {
    if (r.raw['stockPnl'] == true || r.extra['stockPnl'] == true) {
      _toast('股票当日盈亏由系统自动生成，不能删除', ok: false);
      return;
    }
    // 封账账本只读：不允许删除其中账单
    final ledger = r.ledger.isEmpty ? store.state.ledger : r.ledger;
    if (store.ledgerIsClosed(ledger)) {
      _toast('「$ledger」已封账，不能删除账单', ok: false);
      return;
    }
    // RC 积分入账账单：走统一入口，把已到账积分退回未到账，避免删后又被重算生成。
    if (r.raw['rcCreditRecord'] == true) {
      final done = await deleteRcCreditBill(context,
          controller: widget.controller, credit: r);
      if (done && mounted) {
        resetAllSwipes();
        Navigator.pop(context);
      }
      return;
    }
    if ((r.linkId ?? '').isNotEmpty) {
      final isClaim = r.catId == 'claim';
      final ok = await askConfirm(
        context,
        '删除这笔${isClaim ? '报销' : '退款'}收入？',
        '删除后原账单会退回「${isClaim ? '待报销' : '未退款'}」，账户余额同步还原。',
        okText: '删除',
      );
      if (ok != true) return;
      if (!store.deleteRecord(r.id)) {
        _toast('已封账账本中的账单不能删除', ok: false);
        return;
      }
      widget.controller.commit();
      resetAllSwipes();
      if (mounted) Navigator.pop(context);
      return;
    }
    final purchaseHint = benefitPurchaseDeleteHint(store, r);
    final ok = await askConfirm(
        context, '删除这笔账单？', purchaseHint ?? '删除后不可恢复；账户余额同步还原。',
        okText: '删除');
    if (ok != true) return;
    if (!store.deleteRecord(r.id)) {
      _toast('已封账账本中的账单不能删除', ok: false);
      return;
    }
    widget.controller.commit();
    resetAllSwipes();
    if (mounted) Navigator.pop(context);
  }
}
