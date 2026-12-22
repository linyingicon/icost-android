part of 'benefit_pages.dart';

// ─────────────────────────── 券包表单 ───────────────────────────

class BenefitFormPage extends StatefulWidget {
  final AppController controller;
  final String? editId;

  /// 从某个权益账户详情进入时，默认把它设为券包所属权益账户。
  /// 付款账户（扣费卡）仍需要单独选择。
  final String? presetCardId;
  const BenefitFormPage(
      {super.key, required this.controller, this.editId, this.presetCardId});

  @override
  State<BenefitFormPage> createState() => _BenefitFormPageState();
}

class _BenefitFormPageState extends State<BenefitFormPage> {
  Store get store => widget.controller.store!;
  bool get _purchaseAlreadyRecorded =>
      widget.editId != null && store.hasBenefitPurchase(widget.editId!);

  /// 购买账单曾被从账单页手动删除：默认不勾选（不自动补账），由用户主动重新登记。
  bool get _purchaseUnlinked {
    if (widget.editId == null || _purchaseAlreadyRecorded) return false;
    return store.benefit(widget.editId)?.purchaseUnlinked == true;
  }

  final _name = TextEditingController();
  final _source = TextEditingController();
  String _icon = 'lbadge:⚡:#F0DBFA';
  String _purpose = 'charge';
  String? _cardId;
  String? _ownerAccountId;
  bool _recordPurchase = false;
  bool _saving = false;
  final _cost = TextEditingController();
  final _total = TextEditingController();
  final _charge = TextEditingController(text: '31');
  final _cut = TextEditingController();
  final _perMonth = TextEditingController(text: '3');
  String _error = '';
  DateTime? _firstIssueOn;
  String? _legacyExpiry; // 旧数据手工填写的到期日，未设置首期时间时沿用
  bool _legacyExpiryCleared = false;
  bool _choiceMode = false;
  final _choiceLimit = TextEditingController(text: '1');
  final List<TextEditingController> _choices = [];
  final List<TextEditingController> _choiceThresholds = [];
  final List<TextEditingController> _choiceDiscounts = [];
  final List<bool> _choiceSelected = [];
  final List<TextEditingController> _removedChoiceControllers = [];

  void _addChoice(
      {String name = '',
      String threshold = '',
      String discount = '',
      bool selected = false}) {
    _choices.add(TextEditingController(text: name));
    _choiceThresholds.add(TextEditingController(text: threshold));
    _choiceDiscounts.add(TextEditingController(text: discount));
    _choiceSelected.add(selected);
  }

  Future<void> _setChoiceMode(bool value) async {
    if (!value && _choiceSelected.any((selected) => selected)) {
      final confirmed = await appConfirm(
          context, '关闭多选权益包？', '保存后会移除所有候选项和已兑换标记；返回或不保存不会改变原数据。',
          okText: '继续', cancelText: '取消');
      if (confirmed != true || !mounted) return;
    }
    setState(() {
      _choiceMode = value;
      if (value && _choices.isEmpty) _addChoice();
    });
  }

  Future<void> _removeChoice(int index) async {
    if (_choiceSelected[index]) {
      final confirmed = await appConfirm(
          context, '删除已兑换的选项？', '保存后将移除此选项及其已兑换标记，其他选项不受影响。',
          okText: '删除', cancelText: '取消');
      if (confirmed != true || !mounted) return;
    }
    setState(() {
      _removedChoiceControllers.add(_choices.removeAt(index));
      _removedChoiceControllers.add(_choiceThresholds.removeAt(index));
      _removedChoiceControllers.add(_choiceDiscounts.removeAt(index));
      _choiceSelected.removeAt(index);
    });
  }

  @override
  void initState() {
    super.initState();
    final p = widget.editId == null ? null : store.benefit(widget.editId);
    if (p != null) {
      _name.text = p.name;
      _source.text = p.source;
      _firstIssueOn = DateTime.tryParse('${p.firstIssueOn ?? ''}');
      _legacyExpiry = p.expiresOn;
      _icon = p.icon;
      _purpose = p.purpose;
      // 老数据不自动补购买账单；只有本来就有购买流水时才保持已登记状态。
      _recordPurchase = store.hasBenefitPurchase(p.id);
      // 付款账户与归属账户分开：老券包没有归属字段时仍从 cardId 回退显示。
      _cardId = p.cardId;
      _ownerAccountId = p.ownerAccountId;
      _cost.text = '${p.cost}';
      _total.text = '${p.total}';
      _charge.text = '${p.charge}';
      _cut.text = '${p.cut}';
      _perMonth.text = '${p.perMonth}';
      final options = p.raw['choiceOptions'];
      if (options is List && options.isNotEmpty) {
        _choiceMode = true;
        _choiceLimit.text = '${p.raw['choiceLimit'] ?? 1}';
        for (final option in options) {
          if (option is Map) {
            _addChoice(
              name: '${option['name'] ?? ''}',
              threshold: '${option['threshold'] ?? ''}',
              discount: '${option['discount'] ?? ''}',
              selected: option['selected'] == true,
            );
          }
        }
      }
    } else {
      // 新增默认登记购买账单；老券包编辑默认不自动补账。
      _recordPurchase = true;
      if (widget.presetCardId != null) _ownerAccountId = widget.presetCardId;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _source.dispose();
    _cost.dispose();
    _total.dispose();
    _charge.dispose();
    _cut.dispose();
    _perMonth.dispose();
    _choiceLimit.dispose();
    for (final choice in [
      ..._choices,
      ..._choiceThresholds,
      ..._choiceDiscounts,
      ..._removedChoiceControllers
    ]) {
      choice.dispose();
    }
    super.dispose();
  }

  void _chooseIcon() async {
    final picked = await Navigator.of(context).push<IconPickResult>(
      MaterialPageRoute(builder: (_) => const IconPickerPage()),
    );
    if (picked != null && mounted) setState(() => _icon = picked.iconValue);
  }

  void _chooseCard() async {
    final accs = store.state.accounts
        .where((a) =>
            a.selectable &&
            !a.hidden &&
            a.type != 'benefit' &&
            store.accountInLedger(a, store.state.ledger))
        .toList();
    final id = await showAccountPicker(
      context,
      title: '付款账户（买券刷的卡）',
      accounts: accs,
      selectedId: _cardId,
      allowNone: true,
      noneLabel: '不指定',
    );
    if (id != null && mounted)
      setState(() {
        _cardId = id.isEmpty ? null : id;
        // 用户明确选了付款账户，说明就是要为这次买券扣款；自动开启记账开关，
        // 避免编辑旧券包时开关默认关闭、选了账户却不记账的困惑。
        if (_cardId != null && !_purchaseAlreadyRecorded)
          _recordPurchase = true;
      });
  }

  void _chooseOwner() async {
    final accs = store.state.accounts
        .where((a) =>
            a.type == 'benefit' &&
            a.selectable &&
            !a.hidden &&
            store.accountInLedger(a, store.state.ledger))
        .toList();
    final id = await showAccountPicker(
      context,
      title: '所属权益账户（券包显示在哪里）',
      accounts: accs,
      selectedId: _ownerAccountId,
      allowNone: true,
      noneLabel: '不指定',
      emptyText: '还没有权益账户，可稍后在资产页创建',
    );
    if (id != null && mounted)
      setState(() => _ownerAccountId = id.isEmpty ? null : id);
  }

  Future<void> _pickFirstIssue() async {
    final initial = _firstIssueOn ?? DateTime.now();
    final date = await showDatePicker(
        context: context,
        initialDate: initial,
        firstDate: DateTime(1900),
        lastDate: DateTime(2100));
    if (date != null && mounted) {
      setState(() {
        _firstIssueOn = date;
        // 新首期时间生效后，旧的手工到期日不再沿用。
        _legacyExpiryCleared = true;
      });
    }
  }

  Future<void> _removePackageKeepRecords() async {
    final p = store.benefit(widget.editId);
    if (p == null) return;
    final ok = await appConfirm(context, '移除券包管理记录？',
        '将移除「${p.name}」及其券包管理信息；已有账单和账户余额保持不变。此操作不会向平台退款，移除后无法在此恢复。',
        okText: '移除', cancelText: '取消');
    if (ok != true || !mounted) return;
    try {
      store.removeBenefitKeepRecords(p.id);
      widget.controller.commit();
      Navigator.of(context).pop(true);
    } on StateError catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _deletePackage() async {
    final p = store.benefit(widget.editId);
    if (p == null) return;
    if (store.benefitFlows(p.id).isNotEmpty) {
      await appConfirm(context, '暂不能删除券包', '该券包有关联账单。为避免账单与账户余额不一致，请暂时保留券包。',
          okText: '知道了', cancelText: '取消');
      return;
    }
    final ok = await appConfirm(
        context, '删除「${p.name}」？', '该券包没有关联账单，删除后无法在此恢复。',
        okText: '删除', cancelText: '取消');
    if (ok != true || !mounted) return;
    store.deleteBenefit(p.id);
    widget.controller.commit();
    Navigator.of(context).pop(true);
  }

  void _save() {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = '请填写优惠券包名称');
      return;
    }
    final cost = num.tryParse(_cost.text) ?? 0;
    final total = num.tryParse(_total.text) ?? 0;
    final cut = num.tryParse(_cut.text) ?? 0;
    final charge = num.tryParse(_charge.text) ?? 0;
    final limit = int.tryParse(_choiceLimit.text);
    if (_choiceMode &&
        (limit == null ||
            limit < 1 ||
            _choices.isEmpty ||
            limit > _choices.length)) {
      setState(() => _error = '可选次数须在 1 与选项数量之间');
      return;
    }
    if (_choiceMode &&
        _choiceSelected.where((selected) => selected).length > limit!) {
      setState(() => _error = '可选次数不能少于已兑换的选项数量，请先撤销记录');
      return;
    }
    if (_choiceMode) {
      for (var i = 0; i < _choices.length; i++) {
        final threshold = num.tryParse(_choiceThresholds[i].text.trim());
        final discount = num.tryParse(_choiceDiscounts[i].text.trim());
        final legacyNameOnly = widget.editId != null &&
            _choices[i].text.trim().isNotEmpty &&
            _choiceThresholds[i].text.trim().isEmpty &&
            _choiceDiscounts[i].text.trim().isEmpty;
        if (!legacyNameOnly &&
            (threshold == null ||
                discount == null ||
                !threshold.isFinite ||
                !discount.isFinite ||
                threshold <= 0 ||
                discount <= 0 ||
                discount > threshold)) {
          setState(() => _error = '请填写每个选项的满减金额，抵扣金额不能大于门槛');
          return;
        }
      }
    }
    // 买券成本允许为 0（免费领取的券包），只要求非负且有限。
    if (!_choiceMode &&
        (!cost.isFinite || cost < 0 || total <= 0 || cut <= 0 || charge <= 0)) {
      setState(() => _error = tr('请输入有效的买券成本、券总数、充电原价和每券抵扣'));
      return;
    }
    if (_saving) return;
    // 成本为 0 时没有实际扣款：不生成 0 元购买账单，也不强制选择付款账户。
    final shouldRecordPurchase =
        _recordPurchase && !_purchaseAlreadyRecorded && cost > 0;
    if (shouldRecordPurchase &&
        (_cardId == null ||
            store.account(_cardId) == null ||
            store.account(_cardId)!.type == 'benefit')) {
      setState(() => _error = '请填写有效购买金额并选择付款账户（买券刷的卡）');
      return;
    }
    final data = <String, dynamic>{
      'name': _name.text.trim(),
      'source': _source.text.trim(),
      'firstIssueOn': _firstIssueOn?.toIso8601String().substring(0, 10),
      // 设置首期时间或主动清除日期时，同时清掉旧的手工到期日；否则保留旧值兼容。
      if (_firstIssueOn != null || _legacyExpiryCleared) 'expiresOn': null,
      'icon': _icon,
      'purpose': _purpose,
      'cardId': _cardId,
      // 总是提交，便于编辑时清空归属；store 内 null 会移除旧字段。
      'ownerAccountId': _ownerAccountId,
      'cost': cost,
      'total': total,
      'charge': charge,
      'cut': cut,
      'perMonth': num.tryParse(_perMonth.text) ?? 1,
      // 总是提交这两个键：关闭多选时传 null，由 store 清除历史选项。
      'choiceLimit': _choiceMode ? limit : null,
      'choiceOptions': _choiceMode
          ? [
              for (var i = 0; i < _choices.length; i++)
                <String, dynamic>{
                  'name': _choices[i].text.trim(),
                  if (num.tryParse(_choiceThresholds[i].text.trim()) != null)
                    'threshold': num.parse(_choiceThresholds[i].text.trim()),
                  if (num.tryParse(_choiceDiscounts[i].text.trim()) != null)
                    'discount': num.parse(_choiceDiscounts[i].text.trim()),
                  'selected': _choiceSelected[i],
                },
            ]
          : null,
    };
    setState(() => _saving = true);
    String? savedId;
    try {
      if (widget.editId == null) {
        savedId = store.addBenefit(data).id;
      } else {
        savedId = widget.editId;
        store.updateBenefit(widget.editId!, data);
      }
      if (shouldRecordPurchase && !store.hasBenefitPurchase(savedId!)) {
        store.recordBenefitPurchase(
          packageId: savedId,
          accountId: _cardId!,
          date: DateTime.now().toIso8601String().substring(0, 10),
        );
      }
    } catch (e) {
      // 新增时若记账失败，回滚刚建的券包，避免出现「有券包没账单」。
      if (widget.editId == null && savedId != null) {
        store.removeBenefitKeepRecords(savedId);
      }
      if (mounted)
        setState(() => _error = e is StateError ? e.message : '保存失败，请重试');
      return;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    widget.controller.commit();
    final didRecord = shouldRecordPurchase && _cardId != null;
    final accName = _cardId == null ? '' : (store.account(_cardId)?.displayName ?? '');
    // 明确反馈记账结果，避免「选了付款账户却不知道有没有扣款」。
    final msg = didRecord
        ? '已保存，并登记购买账单：¥${fmtMoney(cost)} 已从 $accName 扣除'
        : '已保存（未登记购买账单，不产生扣款）';
    if (mounted) showAppToast(context, msg);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final totalNow = num.tryParse(_total.text.trim()) ?? 0;
    final perMonthNow = num.tryParse(_perMonth.text.trim()) ?? 1;
    final periods = store.benefitPeriodsOf(totalNow, perMonthNow);
    final firstIssueYmd = _firstIssueOn?.toIso8601String().substring(0, 10);
    final derivedExpiry =
        store.benefitDerivedExpiryOf(firstIssueYmd, totalNow, perMonthNow);
    final schedule =
        store.benefitIssueScheduleOf(firstIssueYmd, totalNow, perMonthNow);
    final derivedYmd = schedule.isNotEmpty
        ? schedule.last.expiryOn
        : derivedExpiry?.toIso8601String().substring(0, 10);
    final firstExpiryYmd = schedule.isNotEmpty ? schedule.first.expiryOn : null;
    final perMonthLabel =
        perMonthNow % 1 == 0 ? '${perMonthNow.toInt()}' : '$perMonthNow';
    final String expiryHint;
    if (derivedYmd != null) {
      expiryHint =
          '每月发券 $perMonthLabel 张，共 $periods 期；第 1 期 $firstExpiryYmd 到期，之后每期顺延 1 个月，末期满期 $derivedYmd。'
          '当期到期前 $kBenefitExpiryWarnDays 天会在权益页和每日通知中提醒；不会自动删除。';
    } else if (_legacyExpiry != null && !_legacyExpiryCleared) {
      expiryHint = '旧数据沿用原到期日 $_legacyExpiry；设置首期时间后改为按「首期时间 + 期数」自动计算到期日。'
          '到期前 $kBenefitExpiryWarnDays 天会在权益页和每日通知中提醒。';
    } else {
      expiryHint = '设置首期时间后，按「券总数 ÷ 每月发券（向上取整）」得出期数；每期券当月有效，末期满期 = 首期时间 + 期数个月。'
          '到期前 $kBenefitExpiryWarnDays 天会在权益页和每日通知中提醒；不会自动删除。';
    }
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: AppBar(
        backgroundColor: pal.bg,
        elevation: 0,
        centerTitle: true,
        title: Text(widget.editId == null ? '新增权益' : '编辑权益',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        actions: [
          TextButton(
              onPressed: _save,
              child: Text(tr('保存'),
                  style: TextStyle(color: pal.tint, fontSize: 16))),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            if (_error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(_error,
                    style: TextStyle(color: pal.red, fontSize: 12)),
              ),
            SwitchListTile(
              title: Text(tr('多选权益包')),
              subtitle: Text(tr('兑换后手动记录，不会在原平台兑换')),
              value: _choiceMode,
              onChanged: _setChoiceMode,
            ),
            if (_choiceMode) ...[
              _group([
                _field('可选次数', _choiceLimit, suffix: '次', hint: '1'),
                for (var i = 0; i < _choices.length; i++) ...[
                  Row(children: [
                    Expanded(
                        child: _field('权益 ${i + 1}名称', _choices[i],
                            hint: '如充电权益', numeric: false)),
                    IconButton(
                      tooltip: '删除选项 ${i + 1}',
                      onPressed: () => _removeChoice(i),
                      icon: Icon(Icons.delete_outline, color: pal.secondary),
                    ),
                  ]),
                  _field('选项 ${i + 1} · 满', _choiceThresholds[i],
                      suffix: '元', hint: '如 31'),
                  _field('选项 ${i + 1} · 减', _choiceDiscounts[i],
                      suffix: '元', hint: '如 30'),
                ],
              ], title: '可选权益'),
              TextButton.icon(
                  onPressed: () => setState(_addChoice),
                  icon: const Icon(Icons.add),
                  label: Text(tr('添加选项'))),
            ],
            // 图标 + 名称
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                  color: pal.surface,
                  borderRadius: BorderRadius.circular(kRadiusCard)),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: _chooseIcon,
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                          color: pal.surfaceAlt,
                          borderRadius: BorderRadius.circular(12)),
                      child: icoGlyph(_icon, size: 30),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _name,
                      decoration: const InputDecoration(
                          hintText: '输入优惠券包名称',
                          filled: false,
                          border: InputBorder.none),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _group([
              _field('买券成本', _cost, suffix: '元', hint: '128'),
              _field('券总数', _total,
                  suffix: '张', hint: '12', onChanged: (_) => setState(() {})),
            ], title: '买券与扣费'),
            const SizedBox(height: 8),
            SwitchListTile(
              title: Text(tr('登记购买账单')),
              subtitle: Text(_purchaseAlreadyRecorded
                  ? '已登记购买流水，成本与付款账户不可修改'
                  : (_purchaseUnlinked
                      ? '购买账单已从账单页删除；可重新开启登记（不会自动补账）'
                      : '计入日常支出，并扣减付款账户余额')),
              value: _purchaseAlreadyRecorded || _recordPurchase,
              onChanged: _purchaseAlreadyRecorded
                  ? null
                  : (v) => setState(() => _recordPurchase = v),
            ),
            const SizedBox(height: 12),
            if (!_choiceMode) ...[
              _group([
                _field('充电原价', _charge, suffix: '元', hint: '31'),
                _field('每券抵扣', _cut, suffix: '元', hint: '30'),
                _field('每月发券', _perMonth,
                    suffix: '张/月',
                    hint: '3',
                    onChanged: (_) => setState(() {})),
              ], title: '券面与发券'),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text(tr('到期日按「首期时间 + 期数」自动计算；期数 = 券总数 ÷ 每月发券（向上取整）。'),
                    style: TextStyle(
                        fontSize: 11.5, color: pal.secondary, height: 1.5)),
              ),
              const SizedBox(height: 12),
            ],
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                  color: pal.surface,
                  borderRadius: BorderRadius.circular(kRadiusCard)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('用途'),
                      style: TextStyle(fontSize: 12, color: pal.secondary)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final x in const [
                        ('charge', '充电'),
                        ('chargefee', '充电费'),
                        ('fuel', '充油费'),
                        ('general', '通用'),
                      ])
                        ChoiceChip(
                          label: Text(x.$2),
                          selected: _purpose == x.$1,
                          showCheckmark: false,
                          selectedColor: pal.blueSoft,
                          backgroundColor: pal.surfaceAlt,
                          side: BorderSide.none,
                          shape: const StadiumBorder(),
                          labelStyle: TextStyle(
                              color: _purpose == x.$1 ? pal.tint : pal.label,
                              fontSize: 13),
                          onSelected: (_) => setState(() => _purpose = x.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(tr('来源'),
                      style: TextStyle(fontSize: 12, color: pal.secondary)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _source,
                    decoration: const InputDecoration(
                        hintText: '如保险附赠、会员权益',
                        filled: false,
                        border: InputBorder.none),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _selectRow(
                Icons.account_balance_wallet_outlined,
                '所属权益账户',
                _ownerAccountId == null
                    ? '不指定'
                    : (store.account(_ownerAccountId)?.displayName ?? '不指定'),
                _chooseOwner),
            const SizedBox(height: 8),
            _selectRow(
                Icons.event_outlined,
                '首期时间',
                _firstIssueOn == null
                    ? '不设置'
                    : _firstIssueOn!.toIso8601String().substring(0, 10),
                _pickFirstIssue),
            if (_firstIssueOn != null)
              Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                      onPressed: () => setState(() {
                            _firstIssueOn = null;
                            _legacyExpiryCleared = true;
                          }),
                      child: Text(tr('清除首期时间')))),
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 4, bottom: 4),
              child: Text(expiryHint,
                  style: TextStyle(
                      fontSize: 11.5, color: pal.secondary, height: 1.5)),
            ),
            if (schedule.isNotEmpty) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                    color: pal.surfaceAlt,
                    borderRadius: BorderRadius.circular(kRadiusCard)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('发券与到期'),
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: pal.label)),
                    const SizedBox(height: 3),
                    Text(tr('每张券自当期发券日起 1 个月内有效'),
                        style: TextStyle(fontSize: 11.5, color: pal.secondary)),
                    const SizedBox(height: 8),
                    for (final e in schedule) ...[
                      if (e.period > 1)
                        Divider(
                            height: 1, thickness: 0.5, color: pal.separator),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            SizedBox(
                                width: 48,
                                child: Text('第 ${e.period} 期',
                                    style: TextStyle(
                                        fontSize: 12, color: pal.label))),
                            Expanded(
                              child: Text(
                                '${e.issueOn} 发 ${fmtMoney(e.count, decimals: 0)} 张 → ${e.expiryOn} 到期',
                                style: TextStyle(
                                    fontSize: 11.5, color: pal.secondary),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 12),
            _selectRow(
                Icons.credit_card,
                '付款账户',
                _cardId == null
                    ? '不指定'
                    : (store.account(_cardId)?.displayName ?? '不指定'),
                _chooseCard),
            const SizedBox(height: 8),
            Text(tr('付款账户只用于买券扣款；券包显示在上面选择的权益账户中。'),
                style: TextStyle(
                    fontSize: 11.5, color: pal.secondary, height: 1.5)),
            const SizedBox(height: 4),
            Text(tr('卖价不预设：每次转卖时按实际收款记账，回本按实际卖价计算。'),
                style: TextStyle(
                    fontSize: 11.5, color: pal.secondary, height: 1.5)),
            if (widget.editId != null) ...[
              const SizedBox(height: 20),
              Center(
                  child: TextButton(
                      onPressed: _removePackageKeepRecords,
                      child: Text(tr('移除券包（保留账单）'),
                          style: TextStyle(color: pal.red)))),
              Center(
                  child: TextButton(
                      onPressed: _deletePackage,
                      child:
                          Text(tr('删除券包'), style: TextStyle(color: pal.red)))),
            ],
          ],
        ),
      ),
    );
  }

  Widget _group(List<Widget> rows, {String? title}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 6),
              child: Text(title,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: pal.secondary)),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            decoration: BoxDecoration(
                color: pal.surface,
                borderRadius: BorderRadius.circular(kRadiusCard)),
            child: Column(children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0)
                  Divider(height: 1, thickness: 0.5, color: pal.separator),
                rows[i],
              ],
            ]),
          ),
        ],
      );

  Widget _field(String label, TextEditingController c,
          {String? suffix,
          String? hint,
          bool numeric = true,
          ValueChanged<String>? onChanged}) =>
      Row(
        children: [
          SizedBox(
              width: 88,
              child: Text(label,
                  style: TextStyle(fontSize: 13, color: pal.label))),
          Expanded(
            child: TextField(
              controller: c,
              keyboardType: numeric
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : TextInputType.text,
              onChanged: onChanged,
              textAlign: TextAlign.right,
              decoration: InputDecoration(
                  filled: false,
                  border: InputBorder.none,
                  hintText: hint,
                  contentPadding: const EdgeInsets.symmetric(vertical: 16)),
            ),
          ),
          if (suffix != null)
            SizedBox(
                width: 40,
                child: Text(suffix,
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 12, color: pal.secondary))),
        ],
      );

  Widget _selectRow(
          IconData icon, String label, String value, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
              color: pal.surface,
              borderRadius: BorderRadius.circular(kRadiusCard)),
          child: Row(
            children: [
              Icon(icon, size: 18, color: pal.tint),
              const SizedBox(width: 10),
              Text(label, style: TextStyle(fontSize: 13, color: pal.label)),
              const Spacer(),
              Text(value, style: TextStyle(fontSize: 13, color: pal.secondary)),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, size: 16, color: pal.tertiary),
            ],
          ),
        ),
      );
}
