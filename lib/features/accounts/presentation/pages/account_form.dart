part of 'accounts_page.dart';

class AccountFormSheet extends StatefulWidget {
  final AppController controller;
  final Account? account;
  final Map<String, String>? preset;

  /// true = 全页表单（新增 / 编辑账户）；false = 底部弹窗（仅截图预览用）。
  final bool fullPage;
  const AccountFormSheet({
    super.key,
    required this.controller,
    this.account,
    this.preset,
    this.fullPage = false,
  });

  @override
  State<AccountFormSheet> createState() => AccountFormSheetState();
}

class AccountFormSheetState extends State<AccountFormSheet> {
  late String type;
  late TextEditingController name;
  late TextEditingController balance;

  /// 充值账户押金（八达通 / 交通卡等办卡押金，退卡可退、不能当现金花）
  late TextEditingController deposit;
  late TextEditingController limit;
  late TextEditingController billDay;
  late TextEditingController dueDay;

  /// 共享额度组名（自动管理，不再让用户手填）。选「共享同银行额度」时写入。
  late TextEditingController group;

  /// 当前要添加的银行名（来自银行选择器 preset.label）。
  /// 新建信用卡时若已有同银行信用卡，据此弹窗询问是否共享额度。
  String _bankLabel = '';

  /// 是否已经完成过「是否共享额度」的询问，避免重建时重复弹窗。
  bool _sharePrompted = false;

  /// 用户是否选择了「共享额度」（保存后需要把同银行已有卡并入同一组）。
  bool _didShare = false;

  late TextEditingController counterparty;
  late TextEditingController note;

  /// 卡号：储蓄卡填储蓄卡卡号，信用卡填信用卡卡号（选填）
  late TextEditingController cardNo;

  /// 信用卡 CVV 安全码（选填，3–4 位数字，默认隐藏输入）
  late TextEditingController cvv;

  /// 信用卡卡片有效期 MM/YY（选填）
  late TextEditingController cardExpiry;

  /// CVV 是否明文显示（默认遮住，点眼睛切换）
  bool _cvvVisible = false;

  /// 香港储蓄卡的 FPS ID（转数快识别码，选填）
  late TextEditingController fpsId;
  String currency = 'CNY';

  /// 发卡地区：cn 内地 / hk 香港。香港卡默认人民币余额 + 开启多币种
  String region = 'cn';

  /// 多币种账户开关（香港卡默认开，内地卡默认关）
  bool multiCur = false;

  /// 各币种余额：[{code, balance}]，subs[0] 为主币种
  List<Map<String, dynamic>> subs = <Map<String, dynamic>>[];
  String _icon = '';
  String _typeName = '';
  bool hidden = false;
  bool includeInNet = true;
  bool selectable = true;
  bool billInPeriod = false;

  /// Reward+ 积分账户的「计算来源账户」：勾选哪些账户的消费计入本积分账户。
  /// 为空表示未配置，沿用卡名自动识别；非空时只认这里勾选的账户。
  List<String> rcSourceAccountIds = <String>[];

  /// 2027 内地/澳门特别奖赏登记日（yyyy-MM-dd）：空 = 未登记，登记日前交易不算
  String rcMainland2027RegDate = '';
  String ledgerOf = '';

  Store get store => widget.controller.store!;

  /// 实际写入账户的归属账本：
  /// 开关开启时用用户选的值；关闭时归属当前账本（已有明确归属的账户保持不变，
  /// 避免只编辑了余额就被悄悄挪账本）。
  String get effectiveLedger {
    if (store.state.settings.accountLedgerSelectable) return ledgerOf;
    return ledgerOf.isEmpty ? store.state.ledger : ledgerOf;
  }

  @override
  void initState() {
    super.initState();
    final a = widget.account;
    final p = widget.preset;
    type = a?.type ?? p?['type'] ?? 'fund';
    name = TextEditingController(text: a?.name ?? p?['name'] ?? '');
    // 编辑时按账户自身币种回填（不能用折合本币的数值，否则保存后会改掉余额）
    balance = TextEditingController(
        text: a == null
            ? ''
            : _plain((type == 'credit' || type == 'payable')
                ? store.accTotalIn(a).abs()
                : store.accTotalIn(a)));
    deposit = TextEditingController(text: a == null ? '' : _plain(a.deposit));
    limit = TextEditingController(
        text: a == null
            ? ''
            : _plain(num.tryParse('${a.raw['limit'] ?? 0}') ?? 0));
    billDay = TextEditingController(
        text: a == null || a.billDay == 0 ? '' : a.billDay.toInt().toString());
    dueDay = TextEditingController(
        text: a == null || a.dueDay == 0 ? '' : a.dueDay.toInt().toString());
    group = TextEditingController(text: a?.limitGroup ?? '');
    counterparty =
        TextEditingController(text: '${a?.raw['counterparty'] ?? ''}');
    note = TextEditingController(text: '${a?.raw['note'] ?? ''}');
    cardNo = TextEditingController(text: '${a?.raw['cardNo'] ?? ''}');
    cvv = TextEditingController(text: '${a?.raw['cvv'] ?? ''}');
    cardExpiry = TextEditingController(text: '${a?.raw['cardExpiry'] ?? ''}');
    fpsId = TextEditingController(text: '${a?.raw['fpsId'] ?? ''}');
    _icon = '${a?.raw['icon'] ?? p?['icon'] ?? ''}';
    _typeName = '${p?['name'] ?? a?.name ?? ''}';
    // 发卡地区由后台判断（不提供手选入口）：选银行时 preset 带的 region 优先，
    // 否则按账户/银行名称识别；最终保存时还会再用名称校正一次。
    final presetRegion = p?['region'];
    region = (presetRegion == 'hk' || presetRegion == 'cn')
        ? presetRegion!
        : (a != null ? store.regionOf(a) : 'cn');
    final isHk = region == 'hk';
    // 编辑已有账户：各币种余额与主币种原样保留。
    // 不要再按发卡地区把主币种改成 CNY，否则用户选了港币/美元，
    // 保存后却显示人民币（「选了币种又变成其他币种」）。
    if (a != null) {
      subs = a.subs
          .map((s) => <String, dynamic>{'code': s.code, 'balance': s.balance})
          .toList();
      if (subs.isEmpty) {
        subs = [
          {'code': a.currency, 'balance': a.balance}
        ];
      }
      currency = a.currency;
      multiCur = a.raw['multiCur'] == true || subs.length > 1;
      balance.text = _plain((subs.first['balance'] as num?) ?? a.balance);
    } else {
      // 新建：香港卡默认人民币余额 + 多币种(CNY+HKD)；内地卡默认单币种 CNY。
      // 香港信用卡在多币种开启时进入拆分模式（保存后每个币种生成一个独立账户）。
      currency = 'CNY';
      multiCur = isHk;
      subs = multiCur
          ? [
              {'code': 'CNY', 'balance': 0.0, 'limit': 0.0},
              {'code': 'HKD', 'balance': 0.0, 'limit': 0.0},
            ]
          : [
              {'code': 'CNY', 'balance': 0.0, 'limit': 0.0}
            ];
    }
    hidden = a?.hidden ?? false;
    includeInNet = a?.includeInNet ?? true;
    selectable = a == null ? true : a.selectable;
    billInPeriod = a?.billInPeriod ?? false;
    rcSourceAccountIds = a == null || a.raw['rcSourceAccountIds'] is! List
        ? <String>[]
        : (a.raw['rcSourceAccountIds'] as List).map((e) => '$e').toList();
    rcMainland2027RegDate = '${a?.raw['rcMainland2027RegDate'] ?? ''}'.trim();
    ledgerOf = a?.ledgerOf ?? '';
    // 银行名：只在用户明确从银行选择器选了银行（preset.label）时记录，
    // 用于新建信用卡时触发「是否共享同银行额度」询问；编辑时不弹。
    // 只认 label（不从 name 猜），避免手输卡名或测试 preset 误触发。
    _bankLabel = a == null ? (p?['label'] ?? '').trim() : '';

    // 共享额度询问等承载页（底部弹层/路由）进场动画结束后再弹：
    // 首帧就弹会让 dialog 的 Fade+Scale 与 sheet 的滑入动画抢帧、两层
    // 半透明 barrier 叠加，观感很卡。首帧里挂监听，进场完成才弹一次。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final anim = ModalRoute.of(context)?.animation;
      if (anim == null || anim.isCompleted) {
        _maybeAskShare();
        return;
      }
      void onStatus(AnimationStatus s) {
        if (s == AnimationStatus.completed) {
          anim.removeStatusListener(onStatus);
          if (mounted) _maybeAskShare();
        }
      }

      anim.addStatusListener(onStatus);
    });
  }

  String _plain(num v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  /// 新建信用卡且已有同银行信用卡时，弹窗询问是否共享额度/账单日/还款日。
  /// 由 [initState] 在承载页进场动画结束后调用一次；用 [_sharePrompted] 防重复。
  void _maybeAskShare() {
    if (_sharePrompted) return;
    _sharePrompted = true;
    if (widget.account != null || type != 'credit') return;
    if (_bankLabel.trim().isEmpty) return;
    final existing = findSameBankCreditCard(store.state.accounts, _bankLabel);
    if (existing == null) return;
    _askShare(existing);
  }

  Future<void> _askShare(Account existing) async {
    if (!mounted) return;
    final share = await askConfirm(
      context,
      '与已有${_bankLabel}信用卡共享额度？',
      '检测到你已有一张 ${existing.name}。\n'
          '共享后新卡额度、账单日、还款日与它一致，合并计算可用额度；\n'
          '如果不共享，请手动填写额度和日期。',
      okText: '共享额度',
      danger: false,
    );
    if (!mounted) return;
    if (share == true) {
      final info = CreditShareInfo.fromCard(
        existing,
        shareGroupFor(store.state.accounts, _bankLabel),
      );
      setState(() {
        limit.text = info.limit > 0 ? _plain(info.limit) : '';
        billDay.text = info.billDay > 0 ? info.billDay.toInt().toString() : '';
        dueDay.text = info.dueDay > 0 ? info.dueDay.toInt().toString() : '';
        group.text = info.group;
        _didShare = true;
      });
    } else {
      // 不共享：留空手填，确保不带入任何共享信息
      setState(() {
        limit.text = '';
        billDay.text = '';
        dueDay.text = '';
        group.text = '';
      });
    }
  }

  @override
  void dispose() {
    for (final c in [
      name,
      balance,
      limit,
      billDay,
      dueDay,
      group,
      counterparty,
      note,
      cardNo,
      cvv,
      cardExpiry,
      fpsId
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final codes = <String>{
      ...kBuiltinRates.keys,
      ...store.state.settings.rates.keys,
      store.baseCurrency()
    }.toList()
      ..sort();
    // 储蓄 / 信用两类账户各有模板（对齐 Web openAccountForm 的 applyType）
    final isFund = type == 'fund';
    final isCredit = type == 'credit';
    // 资金账户里只有真正的储蓄卡才需要卡号；现金钱包 / 支付宝 / 微信钱包等虽属资金账户但不是卡。
    // 编辑已有账户时若本来就存了卡号，仍展示出来方便修改。
    final isDebitCard = isFund &&
        (_typeName.contains('储蓄卡') ||
            (widget.account != null && cardNo.text.trim().isNotEmpty));
    final isHk = region == 'hk';
    final nameHint = isFund
        ? '例如：交通银行储蓄卡'
        : isCredit
            ? '如：建设银行信用卡 6688'
            : '账户名称';
    final balanceLabel = type == 'rc'
        ? '积分余额'
        : isCredit
            ? '当前欠款'
            : type == 'receivable'
                ? '待收金额'
                : type == 'recharge'
                    ? '卡内余额'
                    : '账户余额';
    final fields = <Widget>[
      _typeRow(),
      // 积分账户没有货币概念，不显示币种选择
      if (type != 'rc') _currencyRow(codes),
      _field('账户名称', name, hint: nameHint),
      if (isDebitCard)
        _field('储蓄卡卡号', cardNo, hint: '选填，如 6222 0000 0000 0000'),
      // 香港储蓄卡支持转数快，记录 FPS ID 方便转账时核对
      if (isHk && isDebitCard)
        _field('FPS ID', fpsId, hint: '选填，如手机号 / 7 位识别码'),
      if (isCredit) _field('信用卡卡号', cardNo, hint: '选填，如 6225 0000 0000 0000'),
      // 拆分模式下欠款/额度改到下方币种区逐行填写，这里不再显示单一输入框
      if (!_isNewSplit)
        _field(balanceLabel, balance,
            number: true,
            hint: type == 'rc'
                ? '请输入积分数'
                : isCredit
                    ? '请输入当前欠款'
                    : (multiCur ? '主币种余额' : '0.00')),
      // 充值卡押金：八达通 / 交通卡等办卡押金，退卡可退、不能当现金花。
      // 计入总资产，但不计入可消费余额（可消费 = 卡内余额 − 押金）。
      if (type == 'recharge')
        _field('押金', deposit,
            number: true, hint: '选填，如八达通 50 / 公交卡 20；不计入可消费金额'),
      // Reward+ 积分账户：勾选哪些账户的消费计入本积分账户
      if (type == 'rc') _rcSourceAccountsRow(),
      if (type == 'rc') _rcMainland2027RegRow(),
      if (isHk && (isFund || isCredit)) _multiCurSwitch(),
      // 多币种（含拆分）逐行填写各币种余额；
      // 单币种信用卡也要展示「剩余额度」。
      if (multiCur || isCredit) _subsEditor(),
      if (isCredit) ...[
        // 拆分模式下额度改到币种区逐行填写；账单日/还款日共享，保留
        if (!_isNewSplit) _field('总信用额度', limit, number: true, hint: '请输入总额度'),
        Row(children: [
          Expanded(child: _dayField('账单日', billDay)),
          SizedBox(width: 10),
          Expanded(child: _dayField('还款日期', dueDay)),
        ]),
        // 共享额度组由上方弹窗自动管理，不再手动填写
        SizedBox(height: 8),
        _switch(
            '出账日账单计入当期', billInPeriod, (v) => setState(() => billInPeriod = v)),
        // 积分归属改由 Reward+ 账户编辑页的「积分来源账户」统一控制，
        // 信用卡编辑页不再提供开关。
        // 信用卡附加安全信息放在既有字段之后，避免挤动上方「账单日 / 还款日期」等既有布局
        _field('卡片有效期', cardExpiry,
            hint: '选填，MM/YY，如 08/28',
            keyboardType: TextInputType.datetime,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9/]')),
              LengthLimitingTextInputFormatter(5),
            ]),
        _field('CVV 安全码', cvv,
            hint: '选填，卡背面 3 位数字（AE 为 4 位）',
            obscure: !_cvvVisible,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            suffixIcon: IconButton(
              tooltip: _cvvVisible ? '隐藏 CVV' : '显示 CVV',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              icon: Icon(
                  _cvvVisible
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 18,
                  color: pal.tertiary),
              onPressed: () => setState(() => _cvvVisible = !_cvvVisible),
            )),
      ],
      if (type == 'receivable' || type == 'payable') ...[
        _field('对方', counterparty, hint: '如 张三 / 公司'),
      ],
      _field('备注', note, hint: '选填'),
      SizedBox(height: 8),
      _switch('计入总资产', includeInNet, (v) => setState(() => includeInNet = v)),
      _switch('记账时可被选择', selectable, (v) => setState(() => selectable = v)),
      _switch('隐藏账户', hidden, (v) => setState(() => hidden = v)),
      if (store.state.settings.accountLedgerSelectable) _ledgerRow(),
      if (widget.account != null) ...[
        SizedBox(height: 12),
        TextButton.icon(
          onPressed: () =>
              Navigator.pop(context, <String, dynamic>{'delete': true}),
          icon: Icon(Icons.delete_outline, size: 18, color: pal.red),
          label:
              Text(tr('删除账户'), style: TextStyle(color: pal.red, fontSize: 14)),
        ),
      ],
    ];

    // 新增 / 编辑都走全页，不再用底部弹窗；截图预览仍保留 sheet 形态。
    if (widget.fullPage) {
      return IcosPage(
        title: widget.account == null ? '添加账户' : '编辑账户',
        actions: [pageAction(icon: Icons.check, label: '保存', onTap: _save)],
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: fields,
      );
    }
    return Container(
      decoration: BoxDecoration(
          color: pal.bg,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(18, 14, 12, 6),
              child: Row(
                children: [
                  Text(widget.account == null ? '添加账户' : '编辑账户',
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: pal.label)),
                  Spacer(),
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(tr('取消'),
                          style: TextStyle(color: pal.secondary))),
                  TextButton(
                    onPressed: _save,
                    child: Text(tr('保存'),
                        style: TextStyle(
                            color: kAccent, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: EdgeInsets.fromLTRB(16, 4, 16, 20),
                children: fields,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static const _typeLabels = <String, String>{
    'fund': '资金账户',
    'credit': '信用账户',
    'recharge': '充值账户',
    'rc': '积分账户',
    'invest': '理财账户',
    'receivable': '应收账户',
    'payable': '应付账户',
  };

  String _typeLabel(String t) => _typeLabels[t] ?? '账户';
  Color _typeColor(String t) => accountTypeColor(t);

  IconData _iconFor(String t) {
    switch (t) {
      case 'credit':
        return Icons.credit_card_outlined;
      case 'recharge':
        return Icons.local_activity_outlined;
      case 'rc':
        return Icons.star_outline;
      case 'invest':
        return Icons.trending_up_outlined;
      case 'receivable':
        return Icons.south_west_outlined;
      case 'payable':
        return Icons.north_east_outlined;
      default:
        return Icons.account_balance_wallet_outlined;
    }
  }

  /// 已选账户类型行（对齐 Web `type-picker-row`）：具体账户 + 大类，点击重选
  Widget _typeRow() {
    final c = _typeColor(type);
    final title =
        _typeName.trim().isNotEmpty ? _typeName.trim() : _typeLabel(type);
    final sub = _typeLabel(type);
    return GestureDetector(
      onTap: _pickType,
      behavior: HitTestBehavior.opaque,
      child: Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
            color: pal.surface, borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            _typeIcon(c),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: pal.label)),
                  if (sub != title) ...[
                    const SizedBox(height: 2),
                    Text(sub,
                        style: TextStyle(fontSize: 11.5, color: pal.secondary)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(tr('更换'), style: TextStyle(fontSize: 12, color: pal.tint)),
            Icon(Icons.chevron_right, size: 16, color: pal.tertiary),
          ],
        ),
      ),
    );
  }

  /// 与「选择类型」页同款：品牌图裁圆、通用项黄底白字
  Widget _typeIcon(Color c) {
    if (_icon.endsWith('.webp') ||
        _icon.endsWith('.png') ||
        _icon.endsWith('.jpg')) {
      final path = _icon.startsWith('assets/') ? _icon : 'assets/icons/$_icon';
      return ClipOval(
        child: Image.asset(path,
            width: 34,
            height: 34,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _typeFallback(c)),
      );
    }
    if (_icon.startsWith('svg:')) {
      return Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
            color: Color(0xFFFFC53D), shape: BoxShape.circle),
        child: icoGlyph(_icon, size: 18, color: Colors.white),
      );
    }
    return _typeFallback(c);
  }

  Widget _typeFallback(Color c) => Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
            color: Color(0xFFFFC53D), shape: BoxShape.circle),
        child: Icon(_iconFor(type), size: 18, color: Colors.white),
      );

  /// 重新选具体账户（整页预设列表，选完带类型与图标回到表单）
  Future<void> _pickType() async {
    final picked = await Navigator.of(context).push<Map<String, String>>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: pal.bg,
          body: AccountTypePicker(controller: widget.controller),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      type = picked['type'] ?? type;
      _icon = picked['icon'] ?? _icon;
      _typeName = picked['name'] ?? _typeName;
      if (name.text.trim().isEmpty && _typeName.isNotEmpty)
        name.text = _typeName;
    });
  }

  /// 币种多选入口：点开勾选，选中的币种直接驱动下方「币种余额」金额行。
  /// 第一行是主币种（与上方余额框同步）；除积分账户外都可选择币种。
  Widget _currencyRow(List<String> codes) {
    final picked = subs.map((s) => '${s['code']}').toList();
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
          color: pal.surface, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Text(tr('币种'), style: TextStyle(fontSize: 13, color: pal.secondary)),
          const Spacer(),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _pickCurrencies(codes),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Flexible(
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 5,
                        runSpacing: 4,
                        children: [
                          for (final c in picked)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                  color: pal.surfaceAlt,
                                  borderRadius: BorderRadius.circular(8)),
                              child: Text(c,
                                  style: TextStyle(
                                      fontSize: 12.5, color: pal.label)),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.expand_more, size: 18, color: pal.tertiary),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 币种多选弹层：勾选后重建 subs（保留已有币种余额，新币种为 0）。
  /// 第一个勾选的币种作为主币种；不再强制人民币，方便八达通等港币账户。
  Future<void> _pickCurrencies(List<String> codes) async {
    final selected = <String>{for (final s in subs) '${s['code']}'};
    final oldBal = <String, num>{
      for (final s in subs) '${s['code']}': (s['balance'] as num?) ?? 0
    };
    final oldLimit = <String, num>{
      for (final s in subs) '${s['code']}': (s['limit'] as num?) ?? 0
    };
    final picked = await showAppDialog<List<String>>(
      context: context,
      builder: (ctx) {
        var temp =
            List<String>.from(selected.isEmpty ? <String>['CNY'] : selected);
        // 编辑已有账户时保持原来的主币种顺序
        temp = [for (final s in subs) '${s['code']}', ...temp].toSet().toList();
        return StatefulBuilder(builder: (ctx, setStateD) {
          return AppDialog(
            title: Text(tr('选择币种'), textAlign: TextAlign.center),
            icon: Icons.currency_exchange_rounded,
            input: true,
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(tr('勾选的第一个币种作为主币种，可多选'),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: pal.tertiary)),
                    ),
                    for (final c in codes)
                      optionRow(
                        title: c,
                        right: temp.contains(c)
                            ? checkMark(size: 20)
                            : const SizedBox.shrink(),
                        onTap: () {
                          setStateD(() {
                            if (!temp.contains(c)) {
                              temp.add(c);
                            } else if (temp.length > 1) {
                              temp.remove(c); // 至少保留一个币种
                            }
                          });
                        },
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx), child: Text(tr('取消'))),
              TextButton(
                  onPressed: () => Navigator.pop(ctx, temp),
                  child: Text(tr('确定'))),
            ],
          );
        });
      },
    );
    if (picked == null || !mounted) return;
    final ordered = picked.isEmpty ? <String>['CNY'] : picked;
    setState(() {
      subs = [
        for (final c in ordered)
          {'code': c, 'balance': oldBal[c] ?? 0.0, 'limit': oldLimit[c] ?? 0.0}
      ];
      currency = ordered.first;
      multiCur = ordered.length > 1;
      balance.text = _plain((subs.first['balance'] as num?) ?? 0);
    });
  }

  /// 多币种开关：香港卡默认开。开启只是允许填写多个币种，
  /// 不再把主币种改成人民币；关闭时收敛为当前主币种。
  Widget _multiCurSwitch() {
    return _switchCard(
        '多币种账户',
        multiCur,
        (v) => setState(() {
              multiCur = v;
              if (v) {
                // 开启：保留当前主币种，香港卡顺手补一行 HKD 方便填写
                if (!pickedCodes().contains('HKD')) {
                  subs = [
                    ...subs,
                    {'code': 'HKD', 'balance': 0.0, 'limit': 0.0}
                  ];
                }
              } else {
                // 关闭：只保留当前主币种及其余额
                final main = subs.isNotEmpty
                    ? subs.first
                    : {'code': currency, 'balance': 0.0, 'limit': 0.0};
                subs = [main];
                currency = '${main['code']}';
                balance.text = _plain((main['balance'] as num?) ?? 0);
              }
            }),
        hint: type == 'credit'
            ? '开启后每个币种生成一个独立账户，分别填额度与欠款'
            : '开启后一张卡可存多个币种，币种金额在下方逐行填写');
  }

  List<String> pickedCodes() => subs.map((s) => '${s['code']}').toList();

  /// 拆分模式：新建 + 香港 + 多币种 + 信用卡/储蓄卡 时启用。
  /// 该模式下多币种区逐行填写（信用卡=额度+欠款，储蓄卡=各币种余额），
  /// 保存后每个币种拆成一个独立单币种账户；编辑已有账户不进入此模式，历史数据保持原样。
  bool get _isNewSplit =>
      widget.account == null &&
      region == 'hk' &&
      multiCur &&
      (type == 'credit' || type == 'fund');

  Widget _switchCard(String label, bool value, ValueChanged<bool> onChanged,
      {String? hint}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _switch(label, value, onChanged),
        if (hint != null && value)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 5, 14, 0),
            child: Text(hint,
                style:
                    TextStyle(fontSize: 11, color: pal.tertiary, height: 1.3)),
          ),
      ],
    );
  }

  /// 币种余额管理：
  /// - 信用卡：第一行主币种显示「剩余额度」= 总信用额度 - 当前欠款（自动算、只读），
  ///   不再与上方「当前欠款」输入框共用同一个数字；其余币种仍可手工填欠款。
  /// - 非信用卡：每个币种一行余额输入框，主币种行绑定上方余额输入框。
  Widget _subsEditor() {
    final isCreditCard = type == 'credit';
    final split = _isNewSplit;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
          color: pal.surface, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Text(
                split
                    ? (isCreditCard ? '各币种额度 / 欠款' : '各币种余额')
                    : (isCreditCard ? '剩余额度 / 各币种欠款' : '币种余额'),
                style: TextStyle(fontSize: 13, color: pal.secondary)),
            const Spacer(),
            Text(
                split
                    ? '保存后每个币种生成一个独立账户'
                    : (isCreditCard ? '主币种为剩余额度，其余填欠款' : '按上方所选币种逐行填写'),
                style: TextStyle(fontSize: 11, color: pal.tertiary)),
          ]),
          const SizedBox(height: 6),
          if (split && isCreditCard) ...[
            Row(children: [
              const SizedBox(width: 52),
              const SizedBox(width: 6),
              const Spacer(),
              SizedBox(
                  width: 104,
                  child: Text(tr('额度'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: pal.tertiary))),
              const SizedBox(width: 8),
              SizedBox(
                  width: 104,
                  child: Text(tr('欠款'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: pal.tertiary))),
            ]),
            const SizedBox(height: 2),
          ],
          for (int i = 0; i < subs.length; i++) _subRow(i),
        ],
      ),
    );
  }

  Widget _subRow(int i) {
    final s = subs[i];
    final code = '${s['code']}';
    final isMain = i == 0;
    // 拆分模式：每个币种一行，信用卡填「额度 + 欠款」，储蓄填「余额」，保存后拆成独立账户。
    if (_isNewSplit) return _splitSubRow(i, code);
    // 信用卡主币种：剩余额度 = 总额度 - 当前欠款，只读展示，随两个输入框实时刷新。
    if (isMain && type == 'credit') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          Container(
            width: 52,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
                color: pal.surfaceAlt, borderRadius: BorderRadius.circular(8)),
            child:
                Text(code, style: TextStyle(fontSize: 12.5, color: pal.label)),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child:
                Text(tr('主'), style: TextStyle(fontSize: 10, color: kAccent)),
          ),
          const Spacer(),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: balance,
            builder: (_, __, ___) => ValueListenableBuilder<TextEditingValue>(
              valueListenable: limit,
              builder: (_, __, ___) {
                // 「当前欠款」按量级取绝对值（历史数据可能存负数）
                final debt = (inputNumber(balance.text.trim())).abs();
                final lim = (inputNumber(limit.text.trim())).abs();
                final rest = lim > debt ? lim - debt : 0;
                return Text('剩余 ${_plain(rest)}',
                    style: TextStyle(fontSize: 13, color: pal.label));
              },
            ),
          ),
        ]),
      );
    }
    final ctl = isMain
        ? balance
        : TextEditingController(
            text: _plain((type == 'credit' || type == 'payable')
                ? ((s['balance'] as num?) ?? 0).abs()
                : ((s['balance'] as num?) ?? 0)));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        Container(
          width: 52,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
              color: pal.surfaceAlt, borderRadius: BorderRadius.circular(8)),
          child: Text(code, style: TextStyle(fontSize: 12.5, color: pal.label)),
        ),
        if (isMain)
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child:
                Text(tr('主'), style: TextStyle(fontSize: 10, color: kAccent)),
          ),
        const Spacer(),
        SizedBox(
          width: 120,
          child: TextField(
            key: ValueKey('sub-bal-$code'),
            controller: ctl,
            keyboardType: TextInputType.none,
            showCursor: false,
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 13, color: pal.label),
            onChanged: (v) => subs[i]['balance'] = num.tryParse(v.trim()) ?? 0,
            onTap: () async {
              final v = await appAskNumber(
                context,
                title: '$code 余额',
                initial: inputDouble(ctl.text.trim()),
              );
              if (v == null || !mounted) return;
              setState(() {
                ctl.text = _plain(v);
                subs[i]['balance'] = v;
              });
            },
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              hintText: '0.00',
              hintStyle: TextStyle(fontSize: 12, color: pal.tertiary),
              suffixIcon:
                  Icon(Icons.calculate_outlined, size: 15, color: pal.tertiary),
              suffixIconConstraints:
                  const BoxConstraints(minWidth: 20, minHeight: 20),
            ),
          ),
        ),
      ]),
    );
  }

  /// 拆分模式下的币种行：信用卡显示「额度 + 欠款」两个输入框，储蓄只显示「余额」。
  /// 数据写回 subs[i] 的 limit / balance 字段。
  Widget _splitSubRow(int i, String code) {
    final isCreditCard = type == 'credit';
    final limitCtl = TextEditingController(
      text: _plain((subs[i]['limit'] as num?) ?? 0),
    );
    final balCtl = TextEditingController(
      text: _plain((subs[i]['balance'] as num?) ?? 0),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        Container(
          width: 52,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
              color: pal.surfaceAlt, borderRadius: BorderRadius.circular(8)),
          child: Text(code, style: TextStyle(fontSize: 12.5, color: pal.label)),
        ),
        const Spacer(),
        if (isCreditCard)
          SizedBox(
            width: 104,
            child: TextField(
              key: ValueKey('sub-limit-$code'),
              controller: limitCtl,
              keyboardType: TextInputType.none,
              showCursor: false,
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 13, color: pal.label),
              onChanged: (v) => subs[i]['limit'] = num.tryParse(v.trim()) ?? 0,
              onTap: () async {
                final v = await appAskNumber(
                  context,
                  title: '$code 额度',
                  initial: inputDouble(limitCtl.text.trim()),
                );
                if (v == null || !mounted) return;
                setState(() {
                  limitCtl.text = _plain(v);
                  subs[i]['limit'] = v;
                });
              },
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: '额度',
                hintStyle: TextStyle(fontSize: 12, color: pal.tertiary),
                suffixIcon: Icon(Icons.calculate_outlined,
                    size: 15, color: pal.tertiary),
                suffixIconConstraints:
                    const BoxConstraints(minWidth: 20, minHeight: 20),
              ),
            ),
          ),
        if (isCreditCard) const SizedBox(width: 8),
        SizedBox(
          width: isCreditCard ? 104 : 120,
          child: TextField(
            key: ValueKey('sub-bal-$code'),
            controller: balCtl,
            keyboardType: TextInputType.none,
            showCursor: false,
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 13, color: pal.label),
            onChanged: (v) => subs[i]['balance'] = num.tryParse(v.trim()) ?? 0,
            onTap: () async {
              final v = await appAskNumber(
                context,
                title: isCreditCard ? '$code 欠款' : '$code 余额',
                initial: inputDouble(balCtl.text.trim()),
              );
              if (v == null || !mounted) return;
              setState(() {
                balCtl.text = _plain(v);
                subs[i]['balance'] = v;
              });
            },
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              hintText: isCreditCard ? '欠款' : '余额',
              hintStyle: TextStyle(fontSize: 12, color: pal.tertiary),
              suffixIcon:
                  Icon(Icons.calculate_outlined, size: 15, color: pal.tertiary),
              suffixIconConstraints:
                  const BoxConstraints(minWidth: 20, minHeight: 20),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _field(String label, TextEditingController c,
      {bool number = false,
      String? hint,
      bool obscure = false,
      TextInputType? keyboardType,
      List<TextInputFormatter>? inputFormatters,
      Widget? suffixIcon}) {
    return Container(
      margin: EdgeInsets.only(top: 10),
      padding: EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
          color: pal.surface, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 11, color: pal.tertiary)),
          SizedBox(height: 2),
          if (number)
            TextField(
              controller: c,
              keyboardType: TextInputType.none,
              showCursor: false,
              style: TextStyle(fontSize: 15, color: pal.label),
              onTap: () async {
                final v = await appAskNumber(
                  context,
                  title: label,
                  initial: inputDouble(c.text.trim()),
                );
                if (v == null || !mounted) return;
                setState(() => c.text = _plain(v));
              },
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: hint,
                hintStyle: TextStyle(fontSize: 13, color: pal.tertiary),
                suffixIcon: Icon(Icons.calculate_outlined,
                    size: 17, color: pal.tertiary),
              ),
            )
          else
            TextField(
              controller: c,
              keyboardType: keyboardType ?? TextInputType.text,
              obscureText: obscure,
              inputFormatters: inputFormatters,
              style: TextStyle(fontSize: 15, color: pal.label),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: hint,
                hintStyle: TextStyle(fontSize: 13, color: pal.tertiary),
                suffixIcon: suffixIcon,
              ),
            ),
        ],
      ),
    );
  }

  /// 账单日 / 还款日：点击弹出 1–28 日选择列表（对齐 Web pickDaySheet），不再手输。
  /// 选中显示「X 日」，未设置显示「选择」，与 Web 的 billBtn/dueBtn 一致。
  Widget _dayField(String label, TextEditingController ctl) {
    final v = inputInt(ctl.text.trim());
    return Container(
      margin: EdgeInsets.only(top: 10),
      child: GestureDetector(
        onTap: () => _pickDay(label, ctl),
        child: Container(
          padding: EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(14)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 11, color: pal.tertiary)),
              SizedBox(height: 2),
              Row(children: [
                Text(v > 0 ? '$v 日' : '选择',
                    style: TextStyle(
                        fontSize: 15, color: v > 0 ? pal.label : pal.tertiary)),
                Spacer(),
                Icon(Icons.keyboard_arrow_down, size: 16, color: pal.tertiary),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  /// 弹出 1–31 日竖排列表（对齐 Web pickDaySheet：选日 / 不设置）。
  /// 日期按自然日 1–31 提供，具体月份不足 31 天时由计算逻辑自动取当月最后一天。
  Future<void> _pickDay(String label, TextEditingController ctl) async {
    final cur = inputInt(ctl.text.trim());
    final picked = await showAppDialog<int>(
      context: context,
      builder: (ctx) => AppDialog(
        title: Text('$label（1–31 日）'),
        icon: Icons.calendar_month_rounded,
        input: true,
        content: SizedBox(
          height: 330,
          child: SingleChildScrollView(
            child: Column(
              children: [
                _dayRow('不设置', 0, cur, () => Navigator.pop(ctx, 0)),
                for (var d = 1; d <= 31; d++)
                  _dayRow('$d', d, cur, () => Navigator.pop(ctx, d)),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: Text(tr('取消'))),
        ],
      ),
    );
    if (picked != null && mounted) {
      setState(() => ctl.text = picked == 0 ? '' : '$picked');
    }
  }

  /// 日期选择里的一行（竖排列表项）
  Widget _dayRow(String label, int day, int cur, VoidCallback onTap) {
    final selected = cur == day;
    return InkWell(
      onTap: onTap,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: Alignment.centerLeft,
        child: Row(
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                    color: selected
                        ? pal.tint
                        : (day == 0 ? pal.secondary : pal.label))),
            const Spacer(),
            if (selected) Icon(Icons.check, size: 18, color: pal.tint),
          ],
        ),
      ),
    );
  }

  /// 归属到账本：空 = 全部账本；设置后账户只在该账本显示/可选
  Widget _ledgerRow() {
    final ledgers = store.state.ledgers;
    final label = ledgerOf.isEmpty ? '全部账本' : ledgerOf;
    return Container(
      margin: EdgeInsets.only(top: 10),
      child: GestureDetector(
        onTap: () async {
          final picked = await showAppSheet<String>(
              context: context,
              builder: (ctx) => SafeArea(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        Padding(
                          padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
                          child: Text(tr('归属到账本'),
                              style: TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w600)),
                        ),
                        for (final l in ['', ...ledgers.map((x) => x.name)])
                          pickRow(
                            title: l.isEmpty ? '全部账本' : l,
                            sub: l.isEmpty ? '账户在所有账本中显示' : null,
                            selected: ledgerOf == l,
                            onTap: () => Navigator.pop(ctx, l),
                          ),
                      ],
                    ),
                  ));
          if (picked != null) setState(() => ledgerOf = picked);
        },
        child: Container(
          padding: EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(14)),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('归属到账本'),
                        style: TextStyle(fontSize: 14, color: pal.label)),
                    SizedBox(height: 2),
                    Text(tr('设置后，账户仅在指定账本中显示'),
                        style: TextStyle(fontSize: 10.5, color: pal.tertiary)),
                  ],
                ),
              ),
              Text(label, style: TextStyle(fontSize: 13, color: pal.secondary)),
              SizedBox(width: 4),
              Icon(Icons.chevron_right, size: 16, color: pal.chevron),
            ],
          ),
        ),
      ),
    );
  }

  Widget _switch(String label, bool value, ValueChanged<bool> onChanged) {
    return Container(
      margin: EdgeInsets.only(top: 10),
      padding: EdgeInsets.symmetric(horizontal: 14),
      height: 48,
      decoration: BoxDecoration(
          color: pal.surface, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Text(label, style: TextStyle(fontSize: 14, color: pal.label)),
          Spacer(),
          icosSwitch(value, onChanged),
        ],
      ),
    );
  }

  /// Reward+ 积分账户：选择「积分来源账户」——哪些信用卡的消费计入本积分账户。
  /// 这是控制某张卡是否累计积分的唯一入口（信用卡编辑页不再提供开关）。
  /// 只列信用卡（积分按信用卡签账计算），支持多选与搜索；
  /// 未选任何账户时沿用旧的名称自动识别口径。
  Widget _rcSourceAccountsRow() {
    final cards = store.state.accounts
        .where((a) => a.type == 'credit' && !a.hidden)
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final names = <String>[
      for (final id in rcSourceAccountIds) store.account(id)?.displayName ?? id,
    ];
    return GestureDetector(
      onTap: () async {
        final picked = await showAppSheet<List<String>>(
          context: context,
          isScrollControlled: true,
          builder: (ctx) => _RcSourcePickerSheet(
            cards: cards,
            selected: rcSourceAccountIds,
          ),
        );
        if (picked != null && mounted) {
          setState(() => rcSourceAccountIds = picked);
        }
      },
      child: Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
            color: pal.surface, borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            Icon(Icons.stars_outlined, size: 18, color: pal.tint),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('计入积分的信用卡'),
                      style: TextStyle(fontSize: 14, color: pal.label)),
                  const SizedBox(height: 2),
                  Text(
                    names.isEmpty
                        ? '未选择 · 按卡名自动识别汇丰信用卡'
                        : '已选 ${names.length} 张：${names.join('、')}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: pal.tertiary),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 16, color: pal.chevron),
          ],
        ),
      ),
    );
  }

  /// 2027 内地/澳门特别奖赏：记录 Reward+ 登记日。
  /// 2027-01-01 起须先登记才享 2.6%，登记当日之前的交易不计入门槛也不享加码。
  Widget _rcMainland2027RegRow() {
    final on = rcMainland2027RegDate.isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
      decoration: BoxDecoration(
          color: pal.surface, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('已登记 2027 内地/澳门特别奖赏'),
                        style: TextStyle(fontSize: 14, color: pal.label)),
                    const SizedBox(height: 2),
                    Text(
                      on
                          ? '2027 起每月先满 ¥3,000，超出部分 2.6%，月上限 100 分'
                          : '未登记：2027 起须在汇丰 Reward+ 登记后才享 2.6%',
                      style: TextStyle(fontSize: 11, color: pal.tertiary),
                    ),
                  ],
                ),
              ),
              icosSwitch(on, (v) {
                final n = DateTime.now();
                String two(int x) => x.toString().padLeft(2, '0');
                setState(() {
                  rcMainland2027RegDate =
                      v ? '${n.year}-${two(n.month)}-${two(n.day)}' : '';
                });
              }),
            ],
          ),
          if (on)
            GestureDetector(
              onTap: _pickRegDate,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Text('登记日期 $rcMainland2027RegDate（点按修改，登记日前交易不算）',
                        style: TextStyle(fontSize: 11, color: pal.tint)),
                    const SizedBox(width: 2),
                    Icon(Icons.edit_outlined, size: 12, color: pal.tint),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _pickRegDate() async {
    final now = DateTime.now();
    final initial = DateTime.tryParse(rcMainland2027RegDate) ?? now;
    final picked = await showAppDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2026, 1, 1),
      lastDate: DateTime(2028, 12, 31),
    );
    if (picked == null || !mounted) return;
    String two(int x) => x.toString().padLeft(2, '0');
    setState(() {
      rcMainland2027RegDate =
          '${picked.year}-${two(picked.month)}-${two(picked.day)}';
    });
  }

  void _save() {
    final n = name.text.trim();
    if (n.isEmpty) {
      showAppToast(context, '账户名称不能为空');
      return;
    }
    // 信用卡附加字段校验：CVV 3–4 位数字（可空）；有效期 MM/YY（可空，自动规范化）
    var cvvDigits = '';
    var expiryNorm = '';
    if (type == 'credit') {
      cvvDigits = cvv.text.replaceAll(RegExp(r'\D'), '');
      if (cvvDigits.isNotEmpty && (cvvDigits.length < 3 || cvvDigits.length > 4)) {
        showAppToast(context, 'CVV 安全码应为 3–4 位数字');
        return;
      }
      final expRaw = cardExpiry.text.trim();
      if (expRaw.isNotEmpty) {
        final norm = normalizeCardExpiry(expRaw);
        if (norm == null) {
          showAppToast(context, '卡片有效期格式应为 MM/YY，如 08/28');
          return;
        }
        expiryNorm = norm;
      }
    }
    final bal = inputNumber(balance.text.trim());
    // 地区由后台按最终账户名判定（不依赖手选）；名字识别不出时沿用选卡时的 region
    final finalRegion = store.regionByName(n) ?? region;

    // 拆分模式：新建香港多币种账户 → 每个币种生成一个独立单币种账户
    if (_isNewSplit) {
      // 同一次拆分生成的所有账户共享一个 group id，删除时同组一起删。
      final splitGroup =
          'sg${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
      final accounts = <Map<String, dynamic>>[];
      for (final s in subs) {
        final code = '${s['code']}';
        // 负债账户欠款按 Web 约定存负数（表单里用户输入的是正数欠款）
        final rawBal = round2((s['balance'] as num?) ?? 0);
        final subBal =
            (type == 'credit' || type == 'payable') ? -rawBal.abs() : rawBal;
        final subLimit = round2((s['limit'] as num?) ?? 0);
        accounts.add(<String, dynamic>{
          'name': '$n ${currencyName(code)}',
          'type': type,
          'currency': code,
          'balance': subBal,
          'region': finalRegion,
          'multiCur': false,
          'singleCurrency': true,
          'cardNo': cardNo.text.replaceAll(RegExp(r'\s+'), ''),
          if (type == 'credit') 'cvv': cvvDigits,
          if (type == 'credit') 'cardExpiry': expiryNorm,
          'fpsId': fpsId.text.trim(),
          'splitGroup': splitGroup,
          'subs': [
            {'code': code, 'balance': subBal, 'limit': subLimit}
          ],
          'limit': subLimit,
          'billDay': inputNumber(billDay.text.trim()),
          'dueDay': inputNumber(dueDay.text.trim()),
          'billInPeriod': type == 'credit' && billInPeriod,
          'limitGroup': group.text.trim(),
          'counterparty': counterparty.text.trim(),
          'note': note.text.trim(),
          'icon': _icon,
          'typeName': '$n ${currencyName(code)}',
          'hidden': hidden,
          'includeInNet': includeInNet,
          'selectable': selectable,
          'ledger': effectiveLedger,
          if (type == 'recharge') 'deposit': inputNumber(deposit.text.trim()),
          if (type == 'rc') 'rcSourceAccountIds': rcSourceAccountIds,
          if (type == 'rc') 'rcMainland2027RegDate': rcMainland2027RegDate,
        });
      }
      Navigator.pop(context, <String, dynamic>{'_splitAccounts': accounts});
      return;
    }

    // 负债账户（信用卡/应付）欠款按 Web 约定存负数；表单里用户输入的是正数。
    final signed = (type == 'credit' || type == 'payable') ? -bal.abs() : bal;
    // 主币种余额 = 上方输入框；同步回 subs[0]
    if (subs.isNotEmpty) {
      subs[0]['code'] = currency;
      subs[0]['balance'] = signed;
    } else {
      subs = [
        {'code': currency, 'balance': signed}
      ];
    }
    // 保存用户实际选择的币种：不再按地区强制成人民币，
    // 否则「选了美元/港币」的账户保存后会用另一种币种展示。
    final outCurrency = currency;
    final outMulti = multiCur;
    final outSubs = [
      for (final s in subs)
        {
          'code': '${s['code']}',
          'balance': (type == 'credit' || type == 'payable')
              ? -((s['balance'] as num?) ?? 0).abs()
              : ((s['balance'] as num?) ?? 0),
        }
    ];
    final data = <String, dynamic>{
      'name': n,
      'type': type,
      'currency': outCurrency,
      'balance': signed,
      'cardNo': cardNo.text.replaceAll(RegExp(r'\s+'), ''),
      if (type == 'credit') 'cvv': cvvDigits,
      if (type == 'credit') 'cardExpiry': expiryNorm,
      'fpsId': fpsId.text.trim(),
      'region': finalRegion,
      'multiCur': outMulti,
      'subs': outSubs,
      'limit': inputNumber(limit.text.trim()),
      'billDay': inputNumber(billDay.text.trim()),
      'dueDay': inputNumber(dueDay.text.trim()),
      'billInPeriod': type == 'credit' && billInPeriod,
      'limitGroup': group.text.trim(),
      'counterparty': counterparty.text.trim(),
      'note': note.text.trim(),
      'icon': _icon,
      'typeName': _typeName.trim(),
      'hidden': hidden,
      'includeInNet': includeInNet,
      'selectable': selectable,
      'ledger': effectiveLedger,
      if (type == 'recharge') 'deposit': inputNumber(deposit.text.trim()),
      if (type == 'rc') 'rcSourceAccountIds': rcSourceAccountIds,
      if (type == 'rc') 'rcMainland2027RegDate': rcMainland2027RegDate,
      // 内部标记：选了「共享同银行额度」，保存后由 createAccountFlow 把同银行
      // 已有信用卡并入同一 limitGroup，使额度真正联动。不写入账户 raw。
      if (_didShare && _bankLabel.isNotEmpty) '_shareBank': _bankLabel,
    };
    Navigator.pop(context, data);
  }
}

/// 供 /?screen=accounts-form 截图预览的表单态
Widget accountFormPreview(AppController controller) {
  final t = Uri.base.queryParameters['ftype'];
  final preset = (t == null || t.isEmpty)
      ? null
      : <String, String>{
          'type': t,
          'name': t == 'credit'
              ? '信用卡'
              : t == 'fund'
                  ? '储蓄卡'
                  : '账户',
          'icon': 'svg:card',
        };
  return Align(
    alignment: Alignment.bottomCenter,
    child: AccountFormSheet(controller: controller, preset: preset),
  );
}

/// 供 /?screen=account-detail 截图预览的账户详情态
Widget accountDetailPreview(AppController controller) {
  final store = controller.store;
  final acc = store?.state.accounts.isNotEmpty == true
      ? store!.state.accounts.first
      : null;
  if (acc == null) return const SizedBox.shrink();
  return AccountDetailPage(controller: controller, account: acc);
}
