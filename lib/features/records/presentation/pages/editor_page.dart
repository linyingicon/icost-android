import 'package:flutter/material.dart';

import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/utils/responsive.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/account_name_text.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/features/accounts/presentation/widgets/account_picker.dart';
import 'package:youshu_app/features/aa/presentation/pages/aa_page.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/widgets/forms/keypad.dart';
import 'package:youshu_app/features/benefits/presentation/pages/benefit_pages.dart';
import 'package:youshu_app/features/records/presentation/widgets/record_photo_field.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

class EditorPage extends StatefulWidget {
  final AppController controller;
  final String defaultMonth;

  /// 传入即为编辑模式；为空则新建
  final Record? record;

  /// 模板预填（type / catId / accountId / toAccountId / amount / currency / note / tagIds）
  final Map<String, dynamic>? preset;

  /// 限定可选的转出 / 支出账户（例如信用卡还款只允许对应地区的储蓄卡）
  final List<String>? fromAccountIds;

  /// 限定可选的转入账户（例如信用卡还款的转入账户只能是这张卡）
  final List<String>? toAccountIds;

  EditorPage({
    super.key,
    required this.controller,
    required this.defaultMonth,
    this.record,
    this.preset,
    this.fromAccountIds,
    this.toAccountIds,
  });

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  late String _type;
  late String _expr;
  late String _catId;
  String? _expandedCat; // 一级分类展开后显示二级分类面板（对齐 Web）
  bool _catAuto = false; // 新建账单尚未手选分类：按备注名称自动匹配分类图标/标签
  String? _accountId;
  String? _toAccountId;

  /// 跨境转账：银行实际到账金额（null 表示按汇率自动换算）
  double? _toAmount;

  /// 转账预计到账日期（null / 不晚于记账日 = 立即到账）
  DateTime? _transferExpectedAt;

  /// 收支延迟到账日期（null / 不晚于记账日 = 立即入账）
  DateTime? _settlementExpectedAt;

  /// 到期自动全额入账：延迟到账时可勾选，到期当天按原金额自动入账
  bool _autoArrive = false;

  /// 到账币种覆盖（为空时跟随转入账户币种）
  String? _toCurrency;
  late String _currency;
  final TextEditingController _note = TextEditingController();
  late DateTime _date;
  num _fee = 0;
  num _discount = 0;
  // 转账时手续费记在哪张卡：from=转出卡，to=转入卡（默认沿用旧口径：从到账金额里扣）
  String _feeSide = 'to';
  // 转账时优惠记在哪张卡，可与手续费不同；老数据缺省时跟随 feeSide
  String _discountSide = 'to';
  List<String> _tagIds = <String>[];
  bool _excludeFromStats = false;
  bool _excludeFromBudget = false;
  late String _ledger;

  /// 支付渠道：applepay / unionpay_qr / wechat_alipay / card
  String _channel = '';

  /// 凭证照片：本地文件路径 / data URL / http(s) URL
  String? _photo;

  /// AA 分摊配置（仅支出）
  AaSetupResult? _aa;

  /// 首帧后的表单快照，用于判断是否已改动（build 内可能修正 _catId，
  /// 所以不能在 initState 捕获）
  late String _initialSig;
  bool _sigReady = false;

  /// 保存中关页进行中：挡住重复保存与动画窗口内的残余点击
  bool _closing = false;

  @override
  void dispose() {
    _note.removeListener(_onNoteChanged);
    _note.dispose();
    super.dispose();
  }

  /// 备注变化时，新建账单（未手选分类）按名称自动匹配分类图标与标签。
  void _onNoteChanged() {
    if (!_catAuto || !mounted || _type == 'transfer') return;
    final store = widget.controller.store;
    if (store == null) return;
    final note = _note.text.trim();
    if (note.isEmpty) return;
    final id = store.autoCategoryIdFor(_type, note);
    if (id == null || id == _catId) return;
    setState(() {
      _catId = id;
      _expandedCat = store.category(id)?.parentId;
    });
  }

  String _sig() => [
        _type,
        _expr,
        _catId,
        _accountId ?? '',
        _toAccountId ?? '',
        _toAmount?.toString() ?? '',
        _transferExpectedAt?.toString() ?? '',
        _settlementExpectedAt?.toString() ?? '',
        '$_autoArrive',
        _toCurrency ?? '',
        _currency,
        _note.text,
        _date.toIso8601String(),
        '$_fee',
        '$_discount',
        _feeSide,
        _discountSide,
        _tagIds.join(','),
        '$_excludeFromStats',
        '$_excludeFromBudget',
        _ledger,
        _channel,
        _aa?.toJson().toString() ?? '',
      ].join('');

  bool get _dirty => _sig() != _initialSig;

  /// 关页入口：改动过先确认，避免误触丢掉整张表单
  Future<void> _requestClose() async {
    if (_closing) return;
    if (!_dirty) {
      _closing = true;
      Navigator.of(context).pop();
      return;
    }
    final leave = await appConfirm(context, '放弃这次编辑？', '已修改的内容还没有保存，返回将丢弃。',
        okText: '放弃', cancelText: '继续编辑');
    if (leave == true && mounted) {
      _closing = true;
      Navigator.of(context).pop();
    }
  }

  @override
  void initState() {
    super.initState();
    final store = widget.controller.store!;
    final r = widget.record;
    final p = widget.preset;
    final presetType = '${p?['type'] ?? ''}';
    _type = r?.type ??
        (presetType == 'income' || presetType == 'transfer'
            ? presetType
            : 'expense');
    final presetAmount = p?['amount'];
    _expr = r != null
        ? (r.amount == r.amount.roundToDouble()
            ? r.amount.toInt().toString()
            : '${r.amount}')
        : (presetAmount is num && presetAmount > 0
            ? (presetAmount == presetAmount.roundToDouble()
                ? presetAmount.toInt().toString()
                : '$presetAmount')
            : '');
    final presetCat = '${p?['catId'] ?? ''}';
    _catId = r?.catId ??
        (presetCat.isNotEmpty
            ? presetCat
            : (_type == 'income' ? 'salary' : 'food'));
    _catAuto = r == null && presetCat.isEmpty;
    // 编辑已有账单且选中的是二级分类时，展开其父级（对齐 Web renderCats）
    final pickedCat = store.category(_catId);
    _expandedCat = pickedCat?.parentId;
    final presetAcc = '${p?['accountId'] ?? ''}';
    // 新账单不预选账户，必须由用户手动选择；编辑账单或带预设的流程仍沿用原账户
    _accountId = r?.accountId ?? (presetAcc.isNotEmpty ? presetAcc : null);
    _toAccountId = r?.toAccountId;
    if (_toAccountId == null) {
      final presetTo = '${p?['toAccountId'] ?? ''}';
      if (presetTo.isNotEmpty) _toAccountId = presetTo;
    }
    // 编辑已有转账时沿用保存的到账币种 / 手动到账金额 / 在途到账日期；
    // 新建流程（如信用卡快速还款）可由 preset 指定到账币种。
    final presetToCur = '${p?['toCurrency'] ?? ''}';
    _toCurrency = r?.toCurrency ?? (presetToCur.isEmpty ? null : presetToCur);
    _toAmount = (r != null && r.toAmountManual) ? r.toAmount?.toDouble() : null;
    if (r != null && r.raw['pendingTransfer'] == true) {
      _transferExpectedAt = DateTime.tryParse(r.transferExpectedAt);
    }
    if (r != null && r.raw['pendingSettlement'] == true) {
      _settlementExpectedAt = DateTime.tryParse(r.settlementExpectedAt);
    }
    if (r != null) _autoArrive = r.raw['autoArrive'] == true;
    final presetCur = '${p?['currency'] ?? ''}';
    final accountCur = store.account(_accountId)?.currency.trim() ?? '';
    // 币种默认跟随账户；没有账户时默认人民币
    _currency = r?.currency ??
        (presetCur.isNotEmpty
            ? presetCur
            : (accountCur.isNotEmpty ? accountCur : 'CNY'));
    _note.text = r?.note ?? '${p?['note'] ?? ''}';
    _photo = r?.photo;
    _note.addListener(_onNoteChanged);
    _channel = '${r?.raw['channel'] ?? p?['channel'] ?? ''}';
    _date = r == null
        ? DateTime.now()
        : (DateTime.tryParse(r.date) ?? DateTime.now());
    _fee = r?.fee ?? 0;
    _discount = r?.discount ?? 0;
    // 编辑已有 AA 账单：金额 / 手续费 / 优惠还原成整单总额来显示和重算
    final aaBill = store.aaOf(r);
    if (aaBill != null) {
      _aa = AaSetupResult.fromBill(aaBill);
      final principal = num.tryParse('${aaBill['principal'] ?? 0}') ?? 0;
      _expr = principal == principal.roundToDouble()
          ? '${principal.toInt()}'
          : '$principal';
      _fee = num.tryParse('${aaBill['fee'] ?? 0}') ?? 0;
      _discount = num.tryParse('${aaBill['discount'] ?? 0}') ?? 0;
    }
    _feeSide = '${r?.raw['feeSide'] ?? 'to'}' == 'from' ? 'from' : 'to';
    // 优惠归属：老数据没有 discountSide 时跟随手续费，保持历史口径
    final rawDiscountSide = '${r?.raw['discountSide'] ?? ''}';
    _discountSide = rawDiscountSide == 'from' || rawDiscountSide == 'to'
        ? rawDiscountSide
        : _feeSide;
    final presetTags = p?['tagIds'];
    _tagIds = List<String>.from(r?.tagIds ??
        (presetTags is List ? presetTags.map((e) => '$e') : const <String>[]));
    // 渠道与标签双向同步：有渠道就补上对应渠道标签；否则从已选标签反推渠道
    if (_type == 'expense') {
      if (_channel.isNotEmpty) {
        final t = store.ensureChannelTag(_channel);
        if (t != null && !_tagIds.contains(t.id)) _tagIds.add(t.id);
      } else {
        _channel = store.channelFromTagIds(_tagIds);
      }
    }
    _excludeFromStats = r?.excludeFromStats ?? (_type == 'transfer');
    _excludeFromBudget = r?.excludeFromBudget ?? (_type == 'transfer');
    _ledger = (r?.ledger ?? '').isEmpty ? store.state.ledger : r!.ledger;
  }

  double get _amount => Keypad.evaluate(_expr) ?? 0;

  /// 量一下一段文字在指定字号下的宽度（用于表达式自适应缩放）
  double _measureText(String text, double fontSize, FontWeight weight,
      {double letterSpacing = 0}) {
    final tp = TextPainter(
      text: TextSpan(
          text: text,
          style: TextStyle(
              fontSize: fontSize,
              fontWeight: weight,
              letterSpacing: letterSpacing)),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    return tp.width;
  }

  Account? get _toAccount => widget.controller.store?.account(_toAccountId);

  /// 到账币种：优先用记录里保存的币种，否则跟随转入账户。
  String get _toCur {
    final saved = _toCurrency;
    final c = (saved != null && saved.isNotEmpty)
        ? saved
        : (_toAccount?.currency ?? _currency);
    return c.isEmpty ? _currency : c;
  }

  /// 参与换算的到账金额：手续费记转入卡则少收、优惠记转入卡则多收；
  /// 记在转出卡的费用不影响到账金额。
  double get _convertBase {
    final net = _amount -
        (_feeSide == 'to' ? _fee : 0) +
        (_discountSide == 'to' ? _discount : 0);
    return net < 0 ? 0 : net.toDouble();
  }

  /// 按内置汇率自动折算的到账金额（含币种换算）。
  double get _autoToAmount =>
      widget.controller.store?.convert(_convertBase, _currency, _toCur) ??
      _convertBase;

  /// 界面显示的到账金额：手动填写优先（银行实际到账），否则自动折算。
  double get _shownToAmount => _toAmount ?? _autoToAmount;

  /// 1 单位转出币种能换多少到账币种。
  double get _shownRate {
    final base = _convertBase;
    if (base <= 0) {
      return widget.controller.store?.convert(1, _currency, _toCur) ?? 1;
    }
    return _shownToAmount / base;
  }

  /// 预计到账日期晚于记账日才视为延迟到账
  bool get _isDelayedTransfer {
    final at = _transferExpectedAt;
    if (at == null) return false;
    final recordDay = DateTime(_date.year, _date.month, _date.day);
    final atDay = DateTime(at.year, at.month, at.day);
    return atDay.isAfter(recordDay);
  }

  /// 收支延迟到账：预计入账日期晚于记账日
  bool get _isDelayedSettlement {
    final at = _settlementExpectedAt;
    if (at == null) return false;
    final recordDay = DateTime(_date.year, _date.month, _date.day);
    final atDay = DateTime(at.year, at.month, at.day);
    return atDay.isAfter(recordDay);
  }

  /// 已到账的转账不允许再改回在途
  bool get _transferArrived =>
      widget.record?.raw['transferArrivedAt'] != null &&
      widget.record?.raw['pendingTransfer'] != true;

  /// 选择预计到账日期：立即到账 / 指定日期（转账 / 收支通用）
  /// 只要指定日期，到期当天即由 App 按原金额自动入账，无需手动登记。
  Future<void> _pickTransferArrival() async {
    final isTransfer = _type == 'transfer';
    final delayed = isTransfer ? _isDelayedTransfer : _isDelayedSettlement;
    final current = isTransfer ? _transferExpectedAt : _settlementExpectedAt;
    final base = DateTime(_date.year, _date.month, _date.day);
    final choice = await showAppSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                    child: Text(
                        tr(isTransfer
                            ? '延时到账'
                            : (_type == 'expense' ? '报销入账' : '延时到账')),
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: pal.label)),
                  ),
                  pickRow(
                    icon: Icons.bolt_outlined,
                    title: isTransfer ? '立即到账' : '立即入账',
                    titleColor: delayed ? null : pal.tint,
                    selected: !delayed,
                    onTap: () => Navigator.pop(ctx, 'now'),
                  ),
                  pickRow(
                    icon: Icons.event_outlined,
                    iconColor: pal.orange,
                    title: '选择预计到账日期',
                    selected: delayed,
                    onTap: () => Navigator.pop(ctx, 'pick'),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                    child: Text(
                        isTransfer
                            ? '到期自动按原金额入账；提前到账可在账单里手动登记。'
                            : '到期自动按原金额入账；提前到账可在账单里手动登记。',
                        style: TextStyle(
                            fontSize: 10.5, color: pal.tertiary, height: 1.5)),
                  ),
                ],
              ),
            ));
    if (!mounted || choice == null) return;
    if (choice == 'now') {
      setState(() {
        if (isTransfer) {
          _transferExpectedAt = null;
        } else {
          _settlementExpectedAt = null;
        }
        _autoArrive = false;
      });
      return;
    }
    final picked = await showAppDatePicker(
      context: context,
      initialDate: current ?? base.add(const Duration(days: 1)),
      firstDate: base,
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() {
        final d = DateTime(picked.year, picked.month, picked.day);
        if (isTransfer) {
          _transferExpectedAt = d;
        } else {
          _settlementExpectedAt = d;
        }
        // 设了到期日即自动到账，无需手动登记
        _autoArrive = true;
      });
    }
  }

  /// 手动改成银行实际到账金额
  Future<void> _editToAmount() async {
    final v = await appAskNumber(
      context,
      title: '到账金额',
      initial: _shownToAmount,
      prefix: symbolOf(_toCur),
    );
    if (v == null || !mounted) return;
    setState(() => _toAmount = v < 0 ? 0 : v);
  }

  /// 转账下方的换算卡：转出 →（汇率）→ 到账，支持改成银行实际到账金额。
  /// 出现场景：内地储蓄卡 → 香港储蓄卡；香港储蓄卡 / 香港信用卡 → 内地账户。
  Widget _transferConvertCard(Store store) {
    final from = store.account(_accountId);
    final to = store.account(_toAccountId);
    if (from == null || to == null || from.id == to.id) {
      return const SizedBox.shrink();
    }
    final fromRegion = store.regionOf(from);
    final toRegion = store.regionOf(to);
    final mainlandToHk = from.type == 'fund' &&
        to.type == 'fund' &&
        store.isCrossBorderTransfer(from, to);
    final hkToMainland = fromRegion == 'hk' &&
        (from.type == 'fund' || from.type == 'credit') &&
        toRegion == 'cn';
    if (!mainlandToHk && !hkToMainland) return const SizedBox.shrink();
    final savedTripOutRate = store.savedCrossBorderTripRate();
    final cross = _currency != _toCur;
    final received = _shownToAmount;
    final refRate = store.convert(1, _currency, _toCur);
    final actualRate = _shownRate;
    final showRefRate = mainlandToHk &&
        _toAmount != null &&
        (actualRate - refRate).abs() > 0.00005;
    // 回程（香港→内地）预览：与之前的去程配对，估算人民币往返损益
    CrossBorderRoundTrip? roundTrip;
    if (hkToMainland && _currency == 'HKD' && _toCur == 'CNY' && _amount > 0) {
      roundTrip = store.crossBorderRoundTrip(Record({
        'id': '__preview__',
        'type': 'transfer',
        'accountId': _accountId,
        'toAccountId': _toAccountId,
        'currency': _currency,
        'toCurrency': _toCur,
        'amount': _amount,
        'toAmount': received,
        'date':
            '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}T${_date.hour.toString().padLeft(2, '0')}:${_date.minute.toString().padLeft(2, '0')}',
      }));
    }
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
      decoration: BoxDecoration(
          color: pal.surface, borderRadius: BorderRadius.circular(kRadiusTile)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.swap_horiz_rounded, size: 15, color: pal.tint),
              const SizedBox(width: 6),
              Text(tr('到账换算'),
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: pal.label)),
              if (mainlandToHk) ...[
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                      color: pal.tint.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(4)),
                  child: Text(tr('跨境支付通'),
                      style: TextStyle(fontSize: 9.5, color: pal.tint)),
                ),
              ],
              const Spacer(),
              if (_toAmount != null)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _toAmount = null),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Text(tr('恢复按汇率'),
                        style: TextStyle(fontSize: 11, color: pal.tint)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Text(tr('转出'),
                  style: TextStyle(fontSize: 12, color: pal.secondary)),
              const Spacer(),
              Text('$_currency ${fmtMoney(_amount)}',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: pal.label)),
            ],
          ),
          InkWell(
            onTap: _editToAmount,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Text(tr('到账'),
                      style: TextStyle(fontSize: 12, color: pal.secondary)),
                  const Spacer(),
                  Text('$_toCur ${fmtMoney(received)}',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: pal.label)),
                  const SizedBox(width: 4),
                  Icon(Icons.edit_outlined, size: 13, color: pal.tertiary),
                ],
              ),
            ),
          ),
          if (cross)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                children: [
                  Text(mainlandToHk && _toAmount != null ? '实际汇率' : '汇率',
                      style: TextStyle(fontSize: 12, color: pal.secondary)),
                  const Spacer(),
                  Text(
                      '1 $_currency = ${actualRate.toStringAsFixed(4)} $_toCur',
                      style: TextStyle(
                          fontSize: 12,
                          color: mainlandToHk && _toAmount != null
                              ? pal.tint
                              : pal.secondary)),
                ],
              ),
            ),
          if (showRefRate)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                children: [
                  Text(tr('参考汇率'),
                      style: TextStyle(fontSize: 11, color: pal.tertiary)),
                  const Spacer(),
                  Text('1 $_currency = ${refRate.toStringAsFixed(4)} $_toCur',
                      style: TextStyle(fontSize: 11, color: pal.tertiary)),
                ],
              ),
            ),
          if (cross && _amount > 0)
            Builder(builder: (_) {
              final base = store.baseCurrency();
              final fx = store.convert(received, _toCur, base) -
                  store.convert(_amount, _currency, base);
              if (fx.abs() < 0.01) return const SizedBox.shrink();
              final loss = fx < 0;
              return Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(
                      color: (loss ? pal.red : pal.green)
                          .withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(7)),
                  child: Text(
                    '预计换汇${loss ? '损失' : '收益'} '
                    '${symbolOf(base)}${fmtMoney(fx.abs())}'
                    '，保存后计入汇兑损益（不重复扣余额）',
                    style: TextStyle(
                        fontSize: 10.5,
                        color: loss ? pal.red : pal.green),
                  ),
                ),
              );
            }),
          // 含费用明细：把优惠 / 手续费与含费用净损益合成一条展示，
          // 便于在保存前核对（704.28 这类转出金额本身不含这两笔）；
          // 金额与收支统计口径不变，费用仍由独立账单计入。
          if (cross && _amount > 0 && (_fee > 0 || _discount > 0))
            Builder(builder: (_) {
              final base = store.baseCurrency();
              final feeBase =
                  _fee > 0 ? store.convert(_fee, _currency, base) : 0.0;
              final discBase =
                  _discount > 0 ? store.convert(_discount, _currency, base) : 0.0;
              final fx = store.convert(received, _toCur, base) -
                  store.convert(_amount, _currency, base);
              final netPnl = fx -
                  (_feeSide == 'from' ? feeBase : 0) +
                  (_discountSide == 'from' ? discBase : 0);
              final parts = <String>[
                if (_discount > 0) '优惠 ${fmtMoney(_discount)} $_currency',
                if (_fee > 0) '手续费 ${fmtMoney(_fee)} $_currency',
              ];
              final hide = store.state.hideAmounts;
              final netText = hide
                  ? '****'
                  : '${netPnl >= 0 ? '+' : '-'}${symbolOf(base)}${fmtMoney(netPnl.abs())}';
              return Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(
                    color: pal.blueSoft,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    '含费用明细：${parts.join(' · ')} → 含费用净损益 $netText',
                    style: TextStyle(fontSize: 10.5, color: pal.tint),
                  ),
                ),
              );
            }),
          if (mainlandToHk && savedTripOutRate > 0)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                children: [
                  Text(tr('已存整体汇率'),
                      style: TextStyle(fontSize: 11, color: pal.tint)),
                  const Spacer(),
                  Text('1 CNY = ${savedTripOutRate.toStringAsFixed(4)} HKD',
                      style: TextStyle(fontSize: 11, color: pal.tint)),
                ],
              ),
            ),
          if (roundTrip != null)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                    color: pal.surfaceAlt,
                    borderRadius: BorderRadius.circular(7)),
                child: Text(
                  '往返预估${roundTrip.fromSaved ? '（沿用已保存汇率）' : ''}：去程${roundTrip.multi ? ' ${roundTrip.outbounds.length} 笔合计' : ''}投入 ¥${fmtMoney(roundTrip.spentCny)}'
                  ' → 本次到账 ¥${fmtMoney(roundTrip.receivedCny)}，'
                  '${roundTrip.diff >= 0 ? '多' : '少'} ¥${fmtMoney(roundTrip.diff.abs())}'
                  '（${roundTrip.diffPct.abs().toStringAsFixed(2)}%）',
                  style: TextStyle(
                      fontSize: 10.5,
                      color: roundTrip.diff >= 0 ? pal.red : pal.green),
                ),
              ),
            ),
          Text(
              mainlandToHk
                  ? '按银行汇率成交，点「到账」填实际到账金额，自动算实际汇率。'
                  : cross
                      ? '按内置汇率自动折算，点「到账」可改成银行实际到账金额'
                      : '到账金额默认等于转出金额，点「到账」可修改',
              style: TextStyle(fontSize: 10, color: pal.tertiary)),
        ],
      ),
    );
  }

  Future<void> _save({bool again = false}) async {
    if (_closing) return; // 关页动画窗口内的残余点击：只保存一次
    final store = widget.controller.store!;
    // 封账账本只读：不允许新增 / 修改账单（切换到该账本查看仍允许）。
    // 编辑旧账单时若把它改到封账账本也要拦截。
    if (store.ledgerIsClosed(_ledger)) {
      _toast('「$_ledger」已封账，不能记账或修改', ok: false);
      return;
    }
    final amount = _amount;
    if (amount <= 0) {
      _toast('请输入金额', ok: false);
      return;
    }
    // 账户均可不选：支出/消费可不关联账户；转账转出账户也可不选（外部资金转入，只加钱到转入账户）
    // 转账仍要求选择转入账户（必须有人收钱），且两个账户都选时不能相同
    if (_type == 'transfer') {
      if (_toAccountId == null) {
        _toast('请选择转入账户', ok: false);
        return;
      }
      if (_accountId != null && _toAccountId == _accountId) {
        _toast('转出和转入不能是同一个账户', ok: false);
        return;
      }
    }
    // AA 需要有效的应收账户才能生成代付转账
    if (_aa != null) {
      final aaP = store.aaPreview(amount, _fee, _discount, _aa!.toJson());
      if ((aaP['othersOwed'] as num) > 0 &&
          store.account(_aa!.receivableId) == null) {
        _toast('请重新设置 AA 应收账户', ok: false);
        return;
      }
    }
    final date =
        '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}'
        'T${_date.hour.toString().padLeft(2, '0')}:${_date.minute.toString().padLeft(2, '0')}';
    // 渠道与标签双向同步：渠道为空时按已选渠道标签反推；
    // 一笔账单只保留一个渠道标签，避免档位判断混淆。
    var tagIds = List<String>.from(_tagIds);
    var channel = _type == 'expense' ? _channel : '';
    if (channel.isEmpty) channel = store.channelFromTagIds(tagIds);
    final channelTagIds = store.channelTagIds();
    tagIds = tagIds.where((id) => !channelTagIds.contains(id)).toList();
    if (channel.isNotEmpty) {
      final t = store.ensureChannelTag(channel);
      if (t != null) tagIds.add(t.id);
    }
    final payload = <String, dynamic>{
      'type': _type,
      'amount': amount,
      'currency': _currency,
      'catId': _type == 'transfer' ? 'transfer' : _catId,
      'accountId': _accountId,
      'toAccountId': _type == 'transfer' ? _toAccountId : null,
      'toCurrency': _type == 'transfer' ? _toCur : null,
      if (_type == 'transfer' && _toAmount != null) 'toAmount': _toAmount,
      // 延迟到账：转账可指定预计到账日，到账前不记入转入账户
      'pendingTransfer': _type == 'transfer' && _isDelayedTransfer,
      if (_type == 'transfer' && _isDelayedTransfer)
        'transferExpectedAt':
            '${_transferExpectedAt!.year}-${_transferExpectedAt!.month.toString().padLeft(2, '0')}-${_transferExpectedAt!.day.toString().padLeft(2, '0')}',
      // 收支延迟到账：到账前不动账户余额
      'pendingSettlement':
          (_type == 'expense' || _type == 'income') && _isDelayedSettlement,
      if ((_type == 'expense' || _type == 'income') && _isDelayedSettlement)
        'settlementExpectedAt':
            '${_settlementExpectedAt!.year}-${_settlementExpectedAt!.month.toString().padLeft(2, '0')}-${_settlementExpectedAt!.day.toString().padLeft(2, '0')}',
      if ((_type == 'expense' || _type == 'income') && _isDelayedSettlement)
        ...{
        'settlementAccountId': _accountId,
        'settlementCurrency': _currency,
      },
      'note': _note.text,
      'date': date,
      'photo': _photo,
      'fee': _fee,
      'discount': _discount,
      'feeSide': _type == 'transfer' ? _feeSide : null,
      'discountSide': _type == 'transfer' ? _discountSide : null,
      'tagIds': tagIds,
      'ledger': _ledger,
      'channel': channel.isEmpty ? null : channel,
      // 转账固定不计收支 / 预算（界面不再提供开关）
      'excludeFromStats': _type == 'transfer' ? true : _excludeFromStats,
      'excludeFromBudget': _type == 'transfer' ? true : _excludeFromBudget,
      if (_aa != null) 'aa': _aa!.toJson(),
      // 编辑过 AA 的记录（含关闭 AA）走整组重建
      if (_aa != null || widget.record?.raw['aaId'] != null) 'aaForm': true,
      // 到期自动全额入账标记：只有延迟到账时才生效，编辑时也会同步清除
      // preset 额外的 extra（如信用卡还款的 repayment 标记）一并合并
      'extra': {
        'autoArrive':
            (_isDelayedTransfer || _isDelayedSettlement) && _autoArrive,
        if (widget.preset?['extra'] is Map)
          ...Map<String, dynamic>.from(
              widget.preset!['extra'] as Map<String, dynamic>),
      },
    };
    final editing = widget.record != null;
    final oldPhoto = widget.record?.photo;
    Record? saved;
    if (editing) {
      saved = store.updateRecord(widget.record!.id, payload);
    } else {
      saved = store.addRecord(payload);
    }
    // 保存成功后清理被替换/移除的旧照片文件（仍被其他账单引用时保留）；
    // 失败路径不动文件，避免「保存失败但照片已丢」。
    if (saved != null && oldPhoto != _photo) {
      await discardRecordPhotoIfOrphan(store, oldPhoto);
    }
    widget.controller.commit();
    if (!mounted) return;
    // 汇丰信用卡消费会自动累计 Reward+ 积分：把积分信息并入成功提示，
    // 而不是单独弹提示后 return——否则会跳过下面的关页 / 保存再记逻辑，
    // 让用户误以为「保存不了」。
    final rcPost = saved?.raw['rcPostPoints'];
    final rcHint = (_type == 'expense' && rcPost is num && rcPost > 0)
        ? '，预计获得 ${fmtMoney(rcPost)} 分 Reward+ 积分（待入账）'
        : '';
    if (again && !editing) {
      // 保存再记：保留类型/账户/账本，清空金额与备注继续下一笔
      setState(() {
        _expr = '';
        _note.clear();
        _fee = 0;
        _discount = 0;
        _toAmount = null;
        _tagIds = <String>[];
        _aa = null;
      });
      _toast('已记一笔$rcHint，可以继续记下一笔');
    } else {
      _closing = true;
      Navigator.of(context).pop();
      _toast('${editing ? '账单已更新' : '已记一笔'}$rcHint');
    }
  }

  void _toast(String msg, {bool? ok}) {
    if (!mounted) return;
    showAppToast(context, msg, ok: ok);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store!;
    final symbol = symbolOf(_currency);
    final cats = store.state.categories
        .where((c) => c.type == (_type == 'income' ? 'income' : 'expense'))
        .where((c) => c.parentId == null)
        .toList();
    // 选中的二级分类是合法的，不要被重置为一级分类
    final catStillValid = cats.any((c) => c.id == _catId) ||
        store.state.categories.any((k) => k.id == _catId && k.parentId != null);
    if (!catStillValid && cats.isNotEmpty) {
      _catId = cats.first.id;
      _expandedCat = null;
      _catAuto = true;
    }
    // 首帧（含上面的分类修正）之后捕获快照，之后每次 build 对比即可知是否改动
    if (!_sigReady) {
      _sigReady = true;
      _initialSig = _sig();
    }

    final body = Column(
      children: [
        _topBar(store),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
            children: [
              _amountArea(store, symbol),
              _selectorArea(store, cats),
            ],
          ),
        ),
        _toolRow(store),
        _keypadArea(),
      ],
    );
    return PopScope(
      // 拦截系统返回手势：有改动先走 _requestClose 确认（Navigator.pop 直调不受影响）
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _requestClose();
      },
      child: Scaffold(
        backgroundColor: pal.bg,
        body: SafeArea(
          // 平板/桌面：记账内容居中限宽，避免金额/键盘被横向拉宽
          child: isTabletWide(context)
              ? Center(
                  child: ConstrainedBox(
                    constraints:
                        const BoxConstraints(maxWidth: kPageContentMaxWidth),
                    child: body,
                  ),
                )
              : body,
        ),
      ),
    );
  }

  Widget _topBar(Store store) {
    final ledgerName = store.state.ledgers
        .firstWhere((l) => l.name == _ledger,
            orElse: () => Ledger({'name': _ledger}))
        .name;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 14, 8),
      child: Row(
        children: [
          // 关闭按钮（圆形灰底）
          Pressable(
            onTap: _requestClose,
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: pal.surfaceAlt,
                  borderRadius: BorderRadius.circular(17)),
              child: Icon(Icons.close, size: 18, color: pal.secondary),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: _seg()),
          const SizedBox(width: 8),
          // 账本按钮（带蓝点 + 账本名 + 箭头）
          GestureDetector(
            onTap: () => _pickLedger(store),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                  color: pal.surfaceAlt,
                  borderRadius: BorderRadius.circular(9)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                          color: pal.tint,
                          borderRadius: BorderRadius.circular(4))),
                  const SizedBox(width: 5),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 70),
                    child: Text(ledgerName,
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: pal.label),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  ),
                  Icon(Icons.keyboard_arrow_down,
                      size: 14, color: pal.secondary),
                ],
              ),
            ),
          ),
          if (widget.record != null)
            GestureDetector(
              onTap: () async {
                final purchaseHint = benefitPurchaseDeleteHint(
                    widget.controller.store!, widget.record!);
                final ok = await askConfirm(
                    context, '删除这笔账单？', purchaseHint ?? '删除后不可恢复。',
                    okText: '删除');
                if (ok == true && mounted) {
                  widget.controller.store!.deleteRecord(widget.record!.id);
                  widget.controller.commit();
                  Navigator.of(context).pop();
                }
              },
              behavior: HitTestBehavior.opaque,
              child: SizedBox(
                width: 36,
                height: 36,
                child: Center(
                    child:
                        Icon(Icons.delete_outline, size: 20, color: pal.red)),
              ),
            ),
        ],
      ),
    );
  }

  /// 类型切换：一行平铺的纯文字 tab（对齐 Web .type-tabs，无图标）。
  /// 统一走 common.icosSegmented，选中项白底浮起。
  Widget _seg() {
    return icosSegmented(
      const [('expense', '支出'), ('income', '收入'), ('transfer', '转账')],
      _type,
      _switchType,
      expanded: true,
    );
  }

  /// 切换收支类型（滑块与平铺按钮共用）
  void _switchType(String type) {
    if (_type == type) return;
    setState(() {
      _type = type;
      _expr = '';
      _fee = 0;
      _discount = 0;
      if (type != 'expense') _aa = null;
      _catAuto = type != 'transfer';
      final note = _note.text.trim();
      final store = widget.controller.store;
      final auto = (type != 'transfer' && note.isNotEmpty && store != null)
          ? store.autoCategoryIdFor(type, note)
          : null;
      _catId = auto ??
          (type == 'income'
              ? 'salary'
              : (type == 'transfer' ? 'transfer' : 'food'));
      _expandedCat = auto == null ? null : store?.category(auto)?.parentId;
      _excludeFromStats = type == 'transfer';
      _excludeFromBudget = type == 'transfer';
      _toAmount = null;
      _toCurrency = null;
    });
  }

  Widget _amountArea(Store store, String symbol) {
    final amount = _amount;
    final spendable = _type == 'transfer' ? _spendableBalance(store) : 0.0;
    final kindColor = _type == 'expense'
        ? pal.red
        : _type == 'income'
            ? pal.green
            : pal.tint;
    final kindText = _type == 'expense'
        ? '支出金额'
        : _type == 'income'
            ? '收入金额'
            : '转账金额';
    final hasExpr = _expr.isNotEmpty && _expr != '0';
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 4, bottom: 6),
      padding: const EdgeInsets.fromLTRB(20, 20, 18, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(kRadiusCard),
        color: pal.surface,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (ctx, cons) {
                    final text = hasExpr ? _expr : '0.00';
                    // 多段算式自动缩小字号，保证整条表达式都显示在同一个框内
                    final symW = _measureText(symbol, 38, FontWeight.w600) + 5;
                    var fs = 46.0;
                    final avail = cons.maxWidth - symW;
                    if (avail > 0) {
                      final w = _measureText(text, fs, FontWeight.w600,
                          letterSpacing: -1.5);
                      if (w > avail) {
                        fs = (fs * avail / w).clamp(18.0, 46.0);
                      }
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        // 货币符号即币种入口：点击切换记账币种
                        Semantics(
                          button: true,
                          label: '切换记账币种，当前 $symbol',
                          child: GestureDetector(
                            onTap: () => _pickCurrency(store),
                            behavior: HitTestBehavior.opaque,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 2),
                              child: Text(symbol,
                                  style: TextStyle(
                                      fontSize: 38,
                                      fontWeight: FontWeight.w600,
                                      color: pal.tint)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            text,
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                              fontSize: fs,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -1.5,
                              color: hasExpr ? pal.label : pal.tertiary,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                            color: kindColor,
                            borderRadius: BorderRadius.circular(4))),
                    const SizedBox(width: 6),
                    if (_type == 'transfer' && _accountId != null)
                      Flexible(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(kindText,
                                style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: pal.secondary)),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                  '可用 ${symbolOf(_currency)}${fmtMoney(spendable)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 11, color: pal.tertiary)),
                            ),
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: spendable > 0 ? _fillAllBalance : null,
                              behavior: HitTestBehavior.opaque,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 3),
                                decoration: BoxDecoration(
                                    color: pal.tint.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                        color: pal.tint.withValues(alpha: 0.35),
                                        width: 0.5)),
                                child: Text(tr('全部'),
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: pal.tint)),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Text(kindText,
                          style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: pal.secondary)),
                  ],
                ),
                if (_expr.contains('×') ||
                    _expr.contains('÷') ||
                    _expr.contains('+') ||
                    _expr.contains('-'))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('= ${fmtMoney(amount)}',
                        style: TextStyle(fontSize: 12, color: pal.tint)),
                  ),
              ],
            ),
          ),
          // 清空按钮：有输入时显示
          if (hasExpr)
            GestureDetector(
              onTap: () => setState(() {
                _expr = '';
                _fee = 0;
                _discount = 0;
              }),
              child: Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                    color: pal.surface,
                    borderRadius: BorderRadius.circular(15)),
                child: Icon(Icons.close, size: 16, color: pal.secondary),
              ),
            ),
        ],
      ),
    );
  }

  Widget _selectorArea(Store store, List<Category> cats) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_type == 'transfer')
          // 转账：转出 / 转入账户 + 到账换算卡
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                    color: pal.surface,
                    borderRadius: BorderRadius.circular(kRadiusTile)),
                child: Row(
                  children: [
                    Expanded(
                      child: _accChip(store, '转出账户', _accountId,
                          (id) => _setFromAccount(store, id)),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: _swapButton(store),
                    ),
                    Expanded(
                      child: _accChip(
                          store,
                          '转入账户',
                          _toAccountId,
                          (id) => setState(() {
                                _toAccountId = id;
                                _toAmount = null;
                                _toCurrency = null;
                              }),
                          to: true),
                    ),
                  ],
                ),
              ),
              _transferConvertCard(store),
            ],
          )
        else ...[
          // 分类标题（iOS 分组小标题）
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
            child: Text(_type == 'income' ? '选择收入分类' : '选择支出分类',
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: pal.secondary)),
          ),
          // 分类网格：5 列换行平铺（对齐 Web .cat-grid，不再是横向滑块）
          LayoutBuilder(
            builder: (context, constraints) {
              const cols = 5;
              const gapH = 2.0;
              const gapV = 6.0;
              final cellW = (constraints.maxWidth - gapH * (cols - 1)) / cols;
              // 对齐 Web renderCats：一级分类 5 列平铺，二级面板内联插入到
              // 被点一级分类「所在行的末尾」之后（占满整行），后续一级顺势下移
              return Wrap(
                spacing: gapH,
                runSpacing: gapV,
                children: _buildCatGridItems(store, cats, cellW, gapH, gapV),
              );
            },
          ),
        ],
      ],
    );
  }

  /// 单个一级分类格（对齐 Web .cat-tile）
  Widget _catTile(Store store, Category c) {
    final kids =
        store.state.categories.where((k) => k.parentId == c.id).toList();
    final hasKids = kids.isNotEmpty;
    final on = c.id == _catId || kids.any((k) => k.id == _catId);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() {
        _catId = c.id;
        _catAuto = false;
        _expandedCat = hasKids ? (_expandedCat == c.id ? null : c.id) : null;
      }),
      child: Column(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: on
                  ? pal.tint.withValues(alpha: 0.20)
                  : _colorOf(c.color).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(kRadiusTile),
              border: on ? Border.all(color: pal.tint, width: 1.6) : null,
            ),
            child: Center(child: icoGlyph(c.icon, size: 25)),
          ),
          const SizedBox(height: 4),
          Text(c.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 10.5,
                  color: on ? pal.tint : pal.secondary,
                  fontWeight: on ? FontWeight.w700 : FontWeight.w500)),
        ],
      ),
    );
  }

  /// 对齐 Web renderCats：一级分类按顺序平铺；若有展开的二级，则把面板插到
  /// 该一级分类「所在行的最后一个格子」之后（占满整行），后续一级顺势下移。
  List<Widget> _buildCatGridItems(Store store, List<Category> cats,
      double cellW, double gapH, double gapV) {
    const cols = 5;
    final items = <Widget>[];
    int? insertAfter;
    if (_expandedCat != null) {
      final idx = cats.indexWhere((c) => c.id == _expandedCat);
      if (idx >= 0) {
        final rowEnd = (idx ~/ cols) * cols + cols - 1;
        insertAfter = rowEnd < cats.length - 1 ? rowEnd : cats.length - 1;
      }
    }
    for (var i = 0; i < cats.length; i++) {
      items.add(SizedBox(width: cellW, child: _catTile(store, cats[i])));
      if (insertAfter != null && i == insertAfter) {
        items.add(SizedBox(
          width: double.infinity,
          child: _subCategoryPanel(store, _expandedCat!, cellW, gapH, gapV),
        ));
      }
    }
    // 「权益用券」融入记账：支出分类网格末尾的固定入口，点选「券自用 / 充电转卖」二选一。
    if (_type == 'expense') {
      items.add(SizedBox(
        width: cellW,
        child: _benefitUseTile(),
      ));
    }
    return items;
  }

  Widget _benefitUseTile() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _chooseBenefitUseMode,
      child: Column(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: pal.orange.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(kRadiusTile),
            ),
            child: Center(child: icoGlyph('lbadge:⚡:#F0DBFA', size: 25)),
          ),
          const SizedBox(height: 4),
          Text(tr('权益用券'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 10.5,
                  color: pal.secondary,
                  fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  /// 权益用券二选一：券自用（记实际支付，自选券包）/ 充电转卖（4 笔流水）。
  Future<void> _chooseBenefitUseMode() async {
    final mode = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => Container(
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
                    color: pal.separator,
                    borderRadius: BorderRadius.circular(2)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(tr('权益用券'),
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: pal.label)),
              ),
              Material(
                type: MaterialType.transparency,
                child: ListTile(
                  leading: Icon(Icons.confirmation_number_outlined,
                      size: 22, color: pal.tint),
                  title: Text(tr('券自用'),
                      style: TextStyle(fontSize: 14, color: pal.label)),
                  subtitle: Text(tr('用券消费，只记实际支付金额'),
                      style: TextStyle(fontSize: 11.5, color: pal.secondary)),
                  onTap: () => Navigator.of(context).pop('self'),
                ),
              ),
              Material(
                type: MaterialType.transparency,
                child: ListTile(
                  leading: Icon(Icons.swap_horiz, size: 22, color: pal.orange),
                  title: Text(tr('充电转卖'),
                      style: TextStyle(fontSize: 14, color: pal.label)),
                  subtitle: Text(tr('充值后转卖，记录押金与收款流水'),
                      style: TextStyle(fontSize: 11.5, color: pal.secondary)),
                  onTap: () => Navigator.of(context).pop('sell'),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (mode == null || !mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => mode == 'self'
          ? BenefitSelfUsePage(controller: widget.controller)
          : BenefitSellPage(controller: widget.controller),
    ));
  }

  /// 二级分类面板：与主网格同结构（5 列、同列宽、同间距），无标题无卡片。
  /// 只列真实二级分类——「全部」「添加」两个格子已去掉。
  Widget _subCategoryPanel(
      Store store, String parentId, double cellW, double gapH, double gapV) {
    final parent = store.category(parentId);
    if (parent == null) return const SizedBox.shrink();
    final kids =
        store.state.categories.where((k) => k.parentId == parentId).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 4),
      child: Wrap(
        spacing: gapH,
        runSpacing: gapV,
        children: [
          for (final k in kids)
            SizedBox(
                width: cellW, child: _subTile(k.id, k.name, k.icon, k.color)),
        ],
      ),
    );
  }

  Widget _subTile(String id, String name, String icon, String color) {
    final on = id == _catId;
    final tint = _colorOf(color);
    return GestureDetector(
      onTap: () => setState(() {
        _catId = id;
        _catAuto = false;
      }),
      child: Column(
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? tint : pal.bg,
              shape: BoxShape.circle,
              border: on ? null : Border.all(color: pal.separator, width: 1),
            ),
            child: Center(
              child: icon == 'grid'
                  ? Icon(Icons.grid_view_rounded,
                      size: 22, color: on ? Colors.white : tint)
                  : icoGlyph(icon, size: 24),
            ),
          ),
          const SizedBox(height: 5),
          Text(name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 10.5,
                  color: on ? pal.tint : pal.secondary,
                  fontWeight: on ? FontWeight.w700 : FontWeight.normal)),
        ],
      ),
    );
  }

  /// 工具行：账户 / AA / 优惠 / 手续费 / 日期 / 备注 / 标签 / 更多
  /// 只放高频项，模板收进「更多」，避免横向滚动过长。
  Widget _toolRow(Store store) {
    final symbol = symbolOf(_currency);
    final acc = store.account(_accountId);
    final noAccLabel = store.state.settings.assetsEnabled ? '选择账户' : '不选账户';
    final accLabel = acc == null ? noAccLabel : acc.chipDisplayName;
    return Container(
      height: 34,
      color: pal.bg,
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 0),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _toolChip(
            icon: Icons.account_balance_wallet_outlined,
            label: accLabel,
            tint: pal.tint,
            active: acc != null,
            onTap: () =>
                _pickAccount(store, (id) => _setFromAccount(store, id)),
          ),
          if (_type == 'expense')
            _toolChip(
              icon: Icons.groups_outlined,
              label: _aa == null ? 'AA' : 'AA ${_aa!.people}人',
              tint: pal.tint,
              active: _aa != null,
              onTap: () => _openAa(store),
            ),
          _toolChip(
            icon: Icons.local_offer_outlined,
            // 优惠与手续费合并为一个入口，减少工具行占用
            label: (_discount > 0 && _fee > 0)
                ? '优惠+手续费'
                : _discount > 0
                    ? '$symbol${fmtMoney(_discount)}'
                    : _fee > 0
                        ? '$symbol${fmtMoney(_fee)}'
                        : '优惠/手续费',
            tint: pal.tint,
            active: _discount > 0 || _fee > 0,
            onTap: _openFeeDiscount,
          ),
          if (_type == 'transfer' && _toAccountId != null && !_transferArrived)
            _toolChip(
              icon: Icons.schedule_outlined,
              label: _isDelayedTransfer
                  ? '延时到账 ${_transferExpectedAt!.month}月${_transferExpectedAt!.day}日'
                  : '立即到账',
              tint: pal.orange,
              active: _isDelayedTransfer,
              onTap: _pickTransferArrival,
            ),
          if (_type == 'expense' || _type == 'income')
            _toolChip(
              icon: Icons.schedule_outlined,
              label: _isDelayedSettlement
                  ? (_type == 'expense'
                      ? '报销入账 ${_settlementExpectedAt!.month}月${_settlementExpectedAt!.day}日'
                      : '延时到账 ${_settlementExpectedAt!.month}月${_settlementExpectedAt!.day}日')
                  : '立即入账',
              tint: pal.orange,
              active: _isDelayedSettlement,
              onTap: _pickTransferArrival,
            ),
          _toolChip(
            icon: Icons.event_outlined,
            label: '${_date.month}月${_date.day}日',
            tint: const Color(0xFF5E5CE6),
            onTap: _pickDate,
          ),
          _toolChip(
            icon: Icons.sticky_note_2_outlined,
            label: _note.text.isEmpty
                ? '备注'
                : (_note.text.length > 4
                    ? '${_note.text.substring(0, 4)}…'
                    : _note.text),
            tint: const Color(0xFFFF9F0A),
            active: _note.text.isNotEmpty,
            onTap: _editNote,
          ),
          _toolChip(
            icon: Icons.sell_outlined,
            label: _tagIds.isEmpty ? '标签' : '标签 ${_tagIds.length}',
            tint: const Color(0xFFAF52DE),
            active: _tagIds.isNotEmpty,
            onTap: () => _pickTags(store),
          ),
          // 凭证照片：与详情页共用同一套相册/拍照/查看/移除菜单
          _toolChip(
            icon: Icons.photo_camera_outlined,
            label: (_photo == null || _photo!.isEmpty) ? '照片' : '已加照片',
            tint: const Color(0xFF64D2FF),
            active: _photo != null && _photo!.isNotEmpty,
            onTap: () => showRecordPhotoMenu(context, _photo, (v) {
              setState(() => _photo = v);
            }),
          ),
        ],
      ),
    );
  }

  /// 优惠与手续费合并弹层：一次设置两项，转账时还可选择手续费记入哪一侧
  Future<void> _openFeeDiscount() async {
    final discCtl = TextEditingController(
        text: _discount > 0 ? _plainAmount(_discount) : '');
    final feeCtl =
        TextEditingController(text: _fee > 0 ? _plainAmount(_fee) : '');
    var feeSide = _feeSide;
    var discountSide = _discountSide;
    final ok = await showAppSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (ctx) => StatefulBuilder(
              builder: (ctx, setSheet) => SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      16, 8, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(tr('优惠与手续费'),
                            style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: pal.label)),
                        const SizedBox(height: 4),
                        Text(tr('优惠计入收入，手续费额外计入支出；都可留空'),
                            style: TextStyle(
                                fontSize: 11.5, color: pal.secondary)),
                        const SizedBox(height: 12),
                        card([
                          appNumberField(ctx,
                              label: '优惠',
                              ctl: discCtl,
                              onChanged: () => setSheet(() {})),
                          appNumberField(ctx,
                              label: '手续费',
                              ctl: feeCtl,
                              onChanged: () => setSheet(() {})),
                        ]),
                        if (_type == 'transfer') ...[
                          const SizedBox(height: 12),
                          Text(tr('分别选择记入哪张卡'),
                              style: TextStyle(
                                  fontSize: 11.5, color: pal.secondary)),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Text(tr('手续费'),
                                  style: TextStyle(
                                      fontSize: 12.5, color: pal.label)),
                              const Spacer(),
                              pillChip(
                                  label: '转出卡',
                                  selected: feeSide == 'from',
                                  onTap: () =>
                                      setSheet(() => feeSide = 'from')),
                              const SizedBox(width: 6),
                              pillChip(
                                  label: '转入卡',
                                  selected: feeSide == 'to',
                                  onTap: () => setSheet(() => feeSide = 'to')),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Text(tr('优惠'),
                                  style: TextStyle(
                                      fontSize: 12.5, color: pal.label)),
                              const Spacer(),
                              pillChip(
                                  label: '转出卡',
                                  selected: discountSide == 'from',
                                  onTap: () =>
                                      setSheet(() => discountSide = 'from')),
                              const SizedBox(width: 6),
                              pillChip(
                                  label: '转入卡',
                                  selected: discountSide == 'to',
                                  onTap: () =>
                                      setSheet(() => discountSide = 'to')),
                            ],
                          ),
                        ],
                        const SizedBox(height: 16),
                        primaryButton('确定', () => Navigator.pop(ctx, true)),
                      ],
                    ),
                  ),
                ),
              ),
            ));
    final disc = inputNumber(discCtl.text.trim());
    final fee = inputNumber(feeCtl.text.trim());
    // 弹层退场动画结束前仍会引用控制器，延迟释放避免 use-after-dispose
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      discCtl.dispose();
      feeCtl.dispose();
    });
    if (ok != true || !mounted) return;
    setState(() {
      _discount = disc < 0 ? 0 : disc;
      _fee = fee < 0 ? 0 : fee;
      _feeSide = feeSide;
      _discountSide = discountSide;
    });
  }

  String _plainAmount(num v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

  Future<void> _editNote() async {
    final v = await askText(context, '备注', _note.text,
        hint: '给这笔账单加点说明', maxLength: 40);
    if (v != null) setState(() => _note.text = v);
  }

  /// 工具胶囊：浅色圆角磁贴 + 彩色图标底座，选中时整体换成该功能的主色
  Widget _toolChip({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
    Color? tint,
  }) {
    final c = tint ?? pal.tint;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Center(
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: onTap,
          child: Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              // iOS 工具条：统一淡底胶囊，选中态用功能色淡底
              color: active ? c.withValues(alpha: 0.12) : pal.surfaceAlt,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 13, color: active ? c : pal.secondary),
                const SizedBox(width: 4),
                Text(label,
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                        color: active ? c : pal.label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openAa(Store store) async {
    if (_amount <= 0) {
      _toast('请先输入金额');
      return;
    }
    final res = await showAaSetupSheet(
      context,
      store: store,
      principal: _amount,
      fee: _fee.toDouble(),
      discount: _discount.toDouble(),
      currency: _currency,
      ledger: _ledger,
      initial: _aa,
    );
    if (res == null || !mounted) return;
    setState(() => _aa = res.people < 2 ? null : res);
  }

  Future<void> _pickTags(Store store) async {
    // 先补齐四个渠道标签，保证可以直接在标签列表里勾选渠道
    if (_type == 'expense') {
      for (final c in Store.channelTagNames.keys) {
        store.ensureChannelTag(c);
      }
    }
    final picked = List<String>.from(_tagIds);
    var pickedChannel = _channel;
    await showAppSheet<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
              builder: (ctx, setSheet) => SafeArea(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
                      child: Row(
                        children: [
                          Text(tr('选择标签'),
                              style: TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w600)),
                          Spacer(),
                          TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: Text(tr('完成'))),
                        ],
                      ),
                    ),
                    if (store.state.tags.isEmpty)
                      Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(tr('还没有标签，请先在「我的 → 标签管理」里创建'),
                            style:
                                TextStyle(color: pal.secondary, fontSize: 13)),
                      ),
                    ...store.state.tags.map((t) {
                      final on = picked.contains(t.id);
                      final ch = Store.channelOfTagName(t.name);
                      return pickRow(
                        iconChild:
                            tagIcon(t.color, size: 30, radius: 9, iconSize: 17),
                        title: t.name,
                        sub: ch.isEmpty ? null : '支付渠道标签',
                        selected: on,
                        onTap: () => setSheet(() {
                          if (ch.isEmpty) {
                            if (on) {
                              picked.remove(t.id);
                            } else {
                              picked.add(t.id);
                            }
                            return;
                          }
                          // 渠道标签互斥：选一个渠道就清掉其它渠道标签
                          if (on) {
                            picked.remove(t.id);
                            if (pickedChannel == ch) pickedChannel = '';
                          } else {
                            final chIds = store.channelTagIds();
                            picked.removeWhere((id) => chIds.contains(id));
                            picked.add(t.id);
                            pickedChannel = ch;
                          }
                        }),
                      );
                    }),
                    SizedBox(height: 8),
                  ],
                ),
              ),
            ));
    setState(() {
      _tagIds = picked;
      _channel = pickedChannel;
    });
  }

  Color _colorOf(String hex) => parseHexColor(hex, fallback: 0x1677FF);

  Future<void> _pickLedger(Store store) async {
    await showAppSheet<void>(
        context: context,
        builder: (ctx) => SafeArea(
              child: ListView(
                shrinkWrap: true,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
                    child: Text(tr('选择账本'),
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w600)),
                  ),
                  for (final l in store.state.ledgers.where((x) => !x.closed))
                    pickRow(
                      title: l.name,
                      selected: l.name == _ledger,
                      onTap: () {
                        // 记录上存的是账本名（Web 同构），不是 id
                        setState(() => _ledger = l.name);
                        Navigator.pop(ctx);
                      },
                    ),
                ],
              ),
            ));
  }

  Future<void> _pickCurrency(Store store) async {
    // 币种跟随所选账户：主币种 + 该账户的多币种子账户；
    // 没有账户（或账户没有币种）时只允许人民币。
    final codes = <String>{..._availableCurrencies(store)};
    // 编辑旧账单时保留原币种，避免账户币种调整后无法显示
    if (_currency.trim().isNotEmpty) codes.add(_currency.trim());
    await showAppSheet<void>(
        context: context,
        builder: (ctx) => SafeArea(
              top: false,
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                    child: Text(tr('记账币种'),
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: pal.label)),
                  ),
                  card([
                    for (final code in codes.toList()..sort())
                      optionRow(
                        title: code,
                        onTap: () {
                          setState(() => _currency = code);
                          Navigator.pop(ctx);
                        },
                        right: code == _currency
                            ? Icon(Icons.check, color: pal.tint, size: 18)
                            : null,
                      ),
                  ]),
                ],
              ),
            ));
  }

  /// 转账中间的切换按钮：两张卡都选好且没有还款等账户限制时可互换方向。
  Widget _swapButton(Store store) {
    final from = store.account(_accountId);
    final to = store.account(_toAccountId);
    final canSwap = from != null &&
        to != null &&
        from.id != to.id &&
        widget.fromAccountIds == null &&
        widget.toAccountIds == null;
    if (!canSwap) {
      return Icon(Icons.arrow_forward, size: 16, color: pal.secondary);
    }
    return Tooltip(
      message: '交换转入转出账户',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _swapTransferAccounts(store),
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
              color: pal.blueSoft, borderRadius: BorderRadius.circular(10)),
          child: Icon(Icons.swap_horiz_rounded, size: 16, color: pal.tint),
        ),
      ),
    );
  }

  Widget _accChip(
      Store store, String label, String? value, ValueChanged<String?> onPick,
      {bool to = false}) {
    final acc = store.account(value);
    return GestureDetector(
      onTap: () => _pickAccount(store, onPick, to: to),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
            color: pal.surfaceAlt, borderRadius: BorderRadius.circular(9)),
        child: Row(
          children: [
            Expanded(
              child: acc == null
                  ? Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 13, color: pal.secondary))
                  : AccountNameText(
                      account: acc,
                      style: TextStyle(fontSize: 13, color: pal.label)),
            ),
            const SizedBox(width: 4),
            Icon(Icons.keyboard_arrow_right, size: 16, color: pal.secondary),
          ],
        ),
      ),
    );
  }

  /// 账户行右侧金额：资金账户「余额:」；信用卡欠款为负显示「欠款:」，无欠款显示「金额:」
  String _accAmountLabel(Store store, Account a) {
    final sub = a.subs.isNotEmpty
        ? a.subs.first
        : CurrencySub({'code': a.currency, 'balance': a.balance});
    final sym = currencySymbol(sub.code);
    final amt = '$sym${fmtMoney(sub.balance.abs())}';
    if (a.type == 'credit') {
      return sub.balance < 0 ? '欠款: $amt' : '金额: $amt';
    }
    return '余额: $amt';
  }

  /// 记账页账户行的资产类型标签：信用卡 / 储蓄卡 / 其他
  String _accTypeLabel(Account a) {
    switch (a.type) {
      case 'credit':
        return '信用卡';
      case 'fund':
        return '储蓄卡';
      default:
        return '其他';
    }
  }

  /// 信用卡：距离下一还款日还剩多少天（dueDay<=0 时不显示）
  String _dueHint(Account a) {
    if (a.type != 'credit') return '';
    final dd = a.dueDay.toInt();
    if (dd <= 0 || dd > 31) return '';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dimNow = DateTime(now.year, now.month + 1, 0).day;
    var target = DateTime(now.year, now.month, dd > dimNow ? dimNow : dd);
    if (target.isBefore(today)) {
      final next = DateTime(now.year, now.month + 1, 1);
      final dimNext = DateTime(next.year, next.month + 1, 0).day;
      target = DateTime(next.year, next.month, dd > dimNext ? dimNext : dd);
    }
    final days = target.difference(today).inDays;
    return days == 0 ? '今天还款' : '$days 天后还款';
  }

  /// 当前账户可用的记账币种：主币种 + 多币种子账户；
  /// 未选账户 / 账户没有币种时默认人民币。
  List<String> _availableCurrencies(Store store, {String? accountId}) {
    final acc = store.account(accountId ?? _accountId);
    if (acc == null) return const ['CNY'];
    final codes = <String>{};
    final main = acc.currency.trim();
    if (main.isNotEmpty) codes.add(main);
    for (final s in store.accSubs(acc)) {
      final c = s.code.trim();
      if (c.isNotEmpty) codes.add(c);
    }
    if (codes.isEmpty) codes.add('CNY');
    return codes.toList()..sort();
  }

  /// 转账「可用余额」：取转出账户在当前记账币种下的余额。
  /// 多币种账户按当前币种取对应子账户；当前币种无余额时退回账户主币种。
  double _spendableBalance(Store store) {
    final acc = store.account(_accountId);
    if (acc == null) return 0;
    final subs = store.accSubs(acc);
    double gross;
    if (subs.isEmpty) {
      gross = acc.balance.toDouble();
    } else {
      final match = subs.where((s) => s.code == _currency);
      gross = match.isNotEmpty
          ? match.first.balance.toDouble()
          : subs.first.balance.toDouble();
    }
    // 冻结押金（八达通 / 交通卡）不能当现金花：可消费 = 卡内余额 − 押金。
    // 押金按账户主币种存，充值账户为单币种、当前币种即主币种，直接扣减即可。
    final spendable = gross - acc.deposit.toDouble();
    return spendable > 0 ? spendable : 0;
  }

  /// 「全部」：把转出账户可用余额填入转账金额输入框。
  /// 写纯数字表达式（不带运算符），与键盘求值口径一致。
  void _fillAllBalance() {
    final store = widget.controller.store;
    if (store == null) return;
    final v = _spendableBalance(store);
    if (v <= 0) return;
    setState(() {
      _expr = v == v.roundToDouble() ? v.toInt().toString() : '$v';
      _fee = 0;
      _discount = 0;
    });
  }

  /// 选择转出账户：记账币种跟随账户主币种（港币账户就按港币转出）。
  /// 转账、支出、收入都适用，避免账户是港币却按人民币落账。
  void _setFromAccount(Store store, String? id) {
    setState(() {
      _accountId = id;
      _toAmount = null;
      final options = _availableCurrencies(store, accountId: id);
      // 选账户后币种跟随账户主币种；没有币种的账户回到人民币。
      // 多币种账户也可稍后点金额左侧的货币符号，切到该账户支持的其他币种。
      final main = store.account(id)?.currency.trim() ?? '';
      _currency = options.contains(main) ? main : options.first;
    });
  }

  /// 交换转账的转出 / 转入账户：币种跟随各自账户，
  /// 手续费 / 优惠归属随原卡一起换位，手动填写的到账金额属于原转入账户所以清空重算。
  void _swapTransferAccounts(Store store) {
    setState(() {
      final oldFrom = _accountId;
      final oldTo = _toAccountId;
      final oldToCur = _toCur;
      final oldFeeSide = _feeSide;
      final oldDiscountSide = _discountSide;

      _accountId = oldTo;
      _toAccountId = oldFrom;
      final options = _availableCurrencies(store, accountId: oldTo);
      final main = store.account(oldTo)?.currency.trim() ?? '';
      _currency = options.contains(oldToCur)
          ? oldToCur
          : (options.contains(main) ? main : options.first);
      _toCurrency = null;
      _toAmount = null;
      _feeSide = oldFeeSide == 'from' ? 'to' : 'from';
      _discountSide = oldDiscountSide == 'from' ? 'to' : 'from';
    });
  }

  Future<void> _pickAccount(Store store, ValueChanged<String?> onPick,
      {bool to = false}) async {
    final st = store.state.settings;
    final showHidden = st.showHiddenInEditor;
    final assetsOn = st.assetsEnabled;
    final priority = _type == 'income'
        ? st.priorityIncomeAccount
        : (_type == 'expense' ? st.priorityExpenseAccount : '');
    // 还款等场景限制可选账户范围（转出只能选合规储蓄卡，转入只能是目标卡）
    final allow = to ? widget.toAccountIds : widget.fromAccountIds;
    final isInvest = (Account a) =>
        a.type == 'invest' || a.type == 'investChart' || a.type == 'safe';
    final list = store.state.accounts
        .where((a) =>
            (allow == null || allow.contains(a.id)) &&
            (showHidden || !a.hidden) &&
            (showHidden || a.selectable) &&
            store.accountInLedger(a, _ledger) &&
            // Reward+ 积分账户只允许「转账」记一笔（积分往来），支出 / 收入不可手动选
            (_type == 'transfer' || a.type != 'rc') &&
            a.type != 'receivable' &&
            a.type != 'payable' &&
            // 理财账户只做资产管理，不参与支出 / 收入记账；转账仍可选
            (_type == 'transfer' || !isInvest(a)))
        .toList()
      ..sort((a, b) {
        // 优先账户置顶，其余按名称排序（对齐 Web）
        final pa = a.id == priority ? 0 : 1;
        final pb = b.id == priority ? 0 : 1;
        if (pa != pb) return pa - pb;
        return a.name.compareTo(b.name);
      });
    final picked = await showAccountPicker(
      context,
      title: '选择账户',
      accounts: list,
      selectedId: to ? _toAccountId : _accountId,
      // 转出账户 / 收支账户允许「不选择」；转入账户必须选，不提供该项
      allowNone: !to,
      noneSub: _type == 'transfer' ? '从账户外转入，只增加转入账户余额' : '该笔账单不关联任何账户',
      emptyText: assetsOn ? '还没有可用账户，请先在「资产」中添加账户后再记账' : null,
      subtitle: (a) {
        final label = _accTypeLabel(a);
        final due = _dueHint(a);
        return due.isEmpty ? label : '$label · $due';
      },
      trailing: (a) => _accAmountLabel(store, a),
      priorityId: priority,
      // 转账时放行 Reward+ 积分账户；支出 / 收入保持公共选择器默认剔除
      allowRc: _type == 'transfer',
    );
    if (picked == null) return;
    onPick(picked.isEmpty ? null : picked);
  }

  Future<void> _pickDate() async {
    final picked = await showAppDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() => _date = DateTime(
          picked.year, picked.month, picked.day, _date.hour, _date.minute));
    }
  }

  Widget _keypadArea() {
    return Keypad(
      expression: _expr,
      onChanged: (v) => setState(() => _expr = v),
      onDone: () => _save(),
      editing: widget.record != null,
      onDoneAndAgain: () => _save(again: true),
    );
  }
}
