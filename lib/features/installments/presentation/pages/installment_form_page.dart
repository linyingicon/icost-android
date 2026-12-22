import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/widgets/account_picker.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 分期计划表单（新增 / 编辑共用）。
/// 覆盖：类型、本金、扣款/负债账户、币种、账本、分类、备注、标签、
/// 报销 / 不计收支 / 不计预算、期数、首期日、周期、还款方式、年化、记账模式。
class InstallmentFormPage extends StatefulWidget {
  final AppController controller;

  /// 'bill' 账单分期 / 'consume' 消费分期
  final String kind;

  /// 编辑时传入原计划；为空表示新增
  final Map<String, dynamic>? plan;

  const InstallmentFormPage({
    super.key,
    required this.controller,
    this.kind = 'bill',
    this.plan,
  });

  @override
  State<InstallmentFormPage> createState() => _InstallmentFormPageState();
}

class _InstallmentFormPageState extends State<InstallmentFormPage> {
  late final TextEditingController _name;
  late final TextEditingController _principal;
  late final TextEditingController _periods;
  late final TextEditingController _rate;
  late final TextEditingController _fee;
  late final TextEditingController _billStart;
  late final TextEditingController _note;

  late String _kind;
  late String? _catId;
  late String? _accountId;
  late String? _liabilityId;

  /// 账单分期的还款账户（每期从该账户转账到信用卡）
  String? _repayAccountId;
  late String _currency;
  late String _ledger;
  late DateTime _firstDue;
  late String _method;
  late String _remainderRule;
  late String _mode;
  late bool _legacyMode;
  bool _modeTouched = false;
  late bool _reimbursable;
  late bool _excludeStats;
  late bool _excludeBudget;
  late List<String> _tagIds;

  Store get store => widget.controller.store!;

  @override
  void initState() {
    super.initState();
    final p = widget.plan;
    _kind = p == null ? widget.kind : '${p['kind'] ?? 'bill'}';
    _name = TextEditingController(text: '${p?['name'] ?? ''}');
    _principal =
        TextEditingController(text: p == null ? '' : _numText(p['principal']));
    _periods =
        TextEditingController(text: p == null ? '12' : '${p['periods'] ?? 12}');
    _rate = TextEditingController(
        text: p == null ? '0' : _numText(p['annualRate'] ?? 0));
    _fee = TextEditingController(
        text: p == null ? '0' : _numText(p['feePerPeriod'] ?? 0));
    _billStart = TextEditingController(
        text: p == null ? '1' : '${p['billStartSeq'] ?? 1}');
    _note = TextEditingController(text: '${p?['note'] ?? ''}');

    _currency = '${p?['currency'] ?? store.baseCurrency()}';
    final planLedger = '${p?['ledger'] ?? ''}';
    _ledger = planLedger.isEmpty ? store.state.ledger : planLedger;
    final expenseCats =
        store.state.categories.where((c) => c.type != 'income').toList();
    _catId = '${p?['catId'] ?? ''}'.isEmpty
        ? (expenseCats.isEmpty ? null : expenseCats.first.id)
        : '${p!['catId']}';
    final usable = _usableAccounts();
    _accountId = '${p?['accountId'] ?? ''}'.isEmpty
        ? (usable.isEmpty ? null : usable.first.id)
        : '${p!['accountId']}';
    _liabilityId = '${p?['liabilityAccountId'] ?? ''}'.isEmpty
        ? null
        : '${p!['liabilityAccountId']}';
    if (_kind == 'bill') {
      // 账单分期 = 对信用卡已有欠款做分期：只需选卡，币种 / 账本跟随卡片
      final cards = _creditCards();
      Account? card;
      final keepId = '${p?['accountId'] ?? ''}';
      for (final a in cards) {
        if (keepId.isNotEmpty && a.id == keepId) {
          card = a;
          break;
        }
      }
      if (card == null) {
        for (final a in cards) {
          if (a.balance < 0) {
            card = a;
            break;
          }
        }
      }
      if (card == null && cards.isNotEmpty) card = cards.first;
      if (card != null) {
        _accountId = card.id;
        _liabilityId = card.id;
        _currency = card.currency;
        if (card.ledgerOf.isNotEmpty) _ledger = card.ledgerOf;
      }
    }
    // 账单分期还款账户：优先沿用原计划，否则自动挑一张同地区储蓄卡
    _repayAccountId = '${p?['repayAccountId'] ?? ''}'.isEmpty
        ? null
        : '${p!['repayAccountId']}';
    if (_kind == 'bill' && _repayAccountId == null) {
      final list = _repayAccounts();
      if (list.isNotEmpty) _repayAccountId = list.first.id;
    }
    _method = '${p?['repayMethod'] ?? 'equalPayment'}' == 'equalPrincipal'
        ? 'equalPrincipal'
        : 'equalPayment';
    _remainderRule =
        '${p?['remainderRule'] ?? 'last'}' == 'first' ? 'first' : 'last';
    final rawMode = '${p?['mode'] ?? ''}';
    _legacyMode = p != null && (rawMode.isEmpty || rawMode == 'legacy');
    _mode = rawMode == 'accrual' ? 'accrual' : 'cash';
    _reimbursable = p?['reimbursable'] == true;
    _excludeStats = p?['excludeFromStats'] == true;
    _excludeBudget = p?['excludeFromBudget'] == true;
    _tagIds = [for (final t in (p?['tagIds'] as List? ?? const [])) '$t'];
    _firstDue = _initialDue(p);
  }

  DateTime _initialDue(Map<String, dynamic>? p) {
    final firstRaw = '${p?['firstDueDate'] ?? ''}'.trim();
    final parsed = firstRaw.length >= 10
        ? DateTime.tryParse(firstRaw.substring(0, 10))
        : null;
    if (parsed != null) return parsed;
    if (p != null) {
      final due = store.periodicDueDate(p, 1);
      return DateTime(due.year, due.month, due.day);
    }
    final now = DateTime.now();
    final next = DateTime(now.year, now.month + 1, 1);
    final dim = DateTime(next.year, next.month + 1, 0).day;
    return DateTime(next.year, next.month, now.day > dim ? dim : now.day);
  }

  List<Account> _usableAccounts() => store.state.accounts
      .where((a) =>
          !a.hidden &&
          a.selectable &&
          store.accountInLedger(a, _ledger) &&
          a.type != 'rc' &&
          a.type != 'receivable' &&
          a.type != 'payable' &&
          // 理财账户不参与支出扣款账户选择
          a.type != 'invest' &&
          a.type != 'investChart' &&
          a.type != 'safe')
      .toList();

  /// 账单分期只针对信用卡
  List<Account> _creditCards() => store.state.accounts
      .where((a) =>
          !a.hidden &&
          a.selectable &&
          a.type == 'credit' &&
          store.accountInLedger(a, _ledger))
      .toList();

  /// 账单分期的还款账户：与信用卡同地区的储蓄卡
  List<Account> _repayAccounts() {
    final card = store.account(_accountId);
    final region = card == null ? 'cn' : store.regionOf(card);
    return store.state.accounts
        .where((a) =>
            !a.hidden &&
            a.selectable &&
            a.type == 'fund' &&
            store.accountInLedger(a, _ledger) &&
            store.regionOf(a) == region)
        .toList();
  }

  @override
  void dispose() {
    _name.dispose();
    _principal.dispose();
    _periods.dispose();
    _rate.dispose();
    _fee.dispose();
    _billStart.dispose();
    _note.dispose();
    super.dispose();
  }

  String _numText(dynamic v) {
    final n = v is num ? v : num.tryParse('$v') ?? 0;
    return n % 1 == 0 ? n.toInt().toString() : '$n';
  }

  String _ymd(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  void _toast(String msg) {
    if (!mounted) return;
    showAppToast(context, msg);
  }

  Map<String, dynamic> _previewPlan() {
    final periods = inputInt(_periods.text.trim());
    final first = _ymd(_firstDue);
    return <String, dynamic>{
      'principal': inputNumber(_principal.text.trim()),
      'periods': periods <= 0 ? 1 : periods,
      'annualRate': inputNumber(_rate.text.trim()),
      'repayMethod': _method,
      'remainderRule': _remainderRule,
      'firstDueDate': first,
      'startDate': first,
      'day': _firstDue.day,
    };
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.plan != null;
    final symbol = symbolOf(_currency);
    final preview = _previewPlan();
    final rows = store.buildPeriodicSchedule(preview);
    final periods = preview['periods'] as int;
    final per = rows.isEmpty ? 0.0 : rows.first.payment;
    final interest = store.periodicTotalInterest(preview);
    final firstDue = store.periodicDueDate(preview, 1);
    final secondDue =
        store.periodicDueDate(preview, periods >= 2 ? 2 : periods);

    return IcosPage(
      title: editing ? '编辑分期' : '新增分期',
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      children: [
        _section('基础信息', [
          _field('名称', _name,
              hint: _kind == 'bill' ? '如：招行账单分期' : '如：iPhone 分期'),
          if (_kind == 'bill') ...[
            _pickerRow(
                '信用卡', _accountName(_accountId, empty: '请选择信用卡'), _pickCard),
            _field('欠款金额', _principal,
                number: true, hint: '0.00', prefix: symbol),
            _pickerRow('还款账户', _accountName(_repayAccountId, empty: '请选择还款账户'),
                _pickRepayAccount),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Text(tr('每期从该储蓄卡转入信用卡还款，欠款减少、额度逐期释放。'),
                  style: TextStyle(fontSize: 11, color: pal.tertiary)),
            ),
          ] else ...[
            _field('本金', _principal,
                number: true, hint: '0.00', prefix: symbol),
            _pickerRow(
                '扣款账户', _accountName(_accountId), () => _pickAccount(false)),
            if (_mode == 'accrual')
              _pickerRow('负债账户', _accountName(_liabilityId, empty: '不关联负债账户'),
                  () => _pickAccount(true)),
            _pickerRow('币种', _currency, _pickCurrency),
            _pickerRow('账本', _ledger, _pickLedger),
            _categoryRow(),
          ],
          _field('备注', _note, hint: '可选'),
          if (_kind != 'bill') _pickerRow('标签', _tagLabel(), _pickTags),
        ]),
        const SizedBox(height: 16),
        _section('计划与还款', [
          _rowFields(
            _field('期数', _periods,
                number: true, hint: '12', noPadding: true, labelWidth: 44),
            _field('年化 %', _rate,
                number: true, hint: '0', noPadding: true, labelWidth: 58),
          ),
          _field('每期手续费', _fee, number: true, hint: '0（计划币种，可选）'),
          _pickerRow('首期入账时间', _ymd(_firstDue), _pickDate),
          _field('开始期数', _billStart, number: true, hint: '1', prefix: '第'),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: Text(
                _kind == 'consume'
                    ? '第 N 期之前的期次按「已还款」处理，不计入剩余本金。'
                    : '第 N 期之前的期次按「已入账」处理，不再生成新账单。',
                style: TextStyle(fontSize: 11, color: pal.tertiary)),
          ),
          _chipRow(
              '还款方式',
              const [('equalPayment', '等额本息'), ('equalPrincipal', '等额本金')],
              _method,
              (v) => setState(() => _method = v)),
          _chipRow('余数规则', const [('last', '末期补差'), ('first', '首期补差')],
              _remainderRule, (v) => setState(() => _remainderRule = v)),
          if (_kind != 'bill') ...[
            _chipRow(
                '记账模式',
                const [('cash', '现金流'), ('accrual', '权责发生')],
                _mode,
                (v) => setState(() {
                      _mode = v;
                      _modeTouched = true;
                    })),
            _modeIntro(),
          ],
        ]),
        if (_kind != 'bill') ...[
          const SizedBox(height: 16),
          _section('更多选项', [
            _switchRow('是否报销', _reimbursable,
                (v) => setState(() => _reimbursable = v)),
            _switchRow('不计收支', _excludeStats,
                (v) => setState(() => _excludeStats = v)),
            _switchRow('不计预算', _excludeBudget,
                (v) => setState(() => _excludeBudget = v)),
          ]),
        ],
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(16)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(Icons.pie_chart_outline, size: 16, color: pal.tint),
                const SizedBox(width: 6),
                Text(tr('还款测算'),
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: pal.label)),
              ]),
              const SizedBox(height: 10),
              Text('$symbol${fmtMoney(per)}',
                  style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: pal.tint)),
              Text(_method == 'equalPrincipal' ? '首期应还（逐期递减）' : '每期应还',
                  style: TextStyle(fontSize: 11, color: pal.secondary)),
              const SizedBox(height: 10),
              _calcRow('总利息', '$symbol${fmtMoney(interest)}'),
              _calcRow('首期入账', _ymd(firstDue)),
              _calcRow('次期入账', _ymd(secondDue)),
              _calcRow('余数规则',
                  _remainderRule == 'first' ? '首期补差（除不尽放首期）' : '末期补差（除不尽放末期）'),
              if (_kind != 'bill') ...[
                _calcRow('记账模式',
                    _mode == 'accrual' ? '权责发生：到期入账，还款划转' : '现金流：还款时记账'),
                if (_mode == 'accrual')
                  _calcRow(
                      '入账账户',
                      _liabilityId == null
                          ? '扣款账户'
                          : _accountName(_liabilityId)),
              ],
            ],
          ),
        ),
        if (_legacyMode)
          Padding(
            padding: const EdgeInsets.only(top: 10, left: 4),
            child: Text(tr('旧版本创建的分期，未选模式前仍按原方式到期自动记账。'),
                style: TextStyle(fontSize: 11.5, color: pal.tertiary)),
          ),
      ],
      footer: SizedBox(
        width: double.infinity,
        height: 46,
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: pal.tint,
            foregroundColor: Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: _save,
          child: Text(editing ? '保存修改' : '创建分期',
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        ),
      ),
    );
  }

  Widget _section(String title, List<Widget> rows) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [groupTitle(title), card(rows)],
      );

  Widget _field(String label, TextEditingController ctl,
          {bool number = false,
          String? hint,
          String? prefix,
          bool noPadding = false,
          double labelWidth = 88}) =>
      Padding(
        padding:
            EdgeInsets.fromLTRB(14, noPadding ? 7 : 11, 14, noPadding ? 7 : 11),
        child: Row(
          children: [
            SizedBox(
                width: labelWidth,
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: pal.label))),
            if (prefix != null)
              Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(prefix,
                      style: TextStyle(fontSize: 13, color: pal.secondary))),
            Expanded(
              child: TextField(
                controller: ctl,
                keyboardType: number
                    ? const TextInputType.numberWithOptions(decimal: true)
                    : null,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: hint,
                  border: InputBorder.none,
                  isDense: true,
                  hintStyle: TextStyle(fontSize: 13, color: pal.tertiary),
                ),
                style: TextStyle(fontSize: 13, color: pal.label),
              ),
            ),
          ],
        ),
      );

  Widget _rowFields(Widget a, Widget b) => Row(
        children: [
          Expanded(child: a),
          Container(width: 0.5, height: 24, color: pal.separator),
          Expanded(child: b),
        ],
      );

  Widget _pickerRow(String label, String value, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(
            children: [
              SizedBox(
                  width: 88,
                  child: Text(label,
                      style: TextStyle(fontSize: 13, color: pal.label))),
              Expanded(
                child: Text(value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 13, color: pal.label)),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, size: 16, color: pal.tertiary),
            ],
          ),
        ),
      );

  Color _catColor(String hex) => parseHexColor(hex, fallback: 0x1677FF);

  /// 分类行：图标 + 名称，和「记一笔」的分类磁贴保持一致
  Widget _categoryRow() {
    final cat = _catId == null ? null : store.category(_catId!);
    return GestureDetector(
      onTap: _pickCategory,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
        child: Row(
          children: [
            SizedBox(
                width: 88,
                child: Text(tr('分类'),
                    style: TextStyle(fontSize: 13, color: pal.label))),
            if (cat != null) ...[
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                    color: _catColor(cat.color).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8)),
                child: Center(child: icoGlyph(cat.icon, size: 15)),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(cat?.name ?? '请选择',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: pal.label)),
            ),
            Icon(Icons.chevron_right, size: 16, color: pal.tertiary),
          ],
        ),
      ),
    );
  }

  Widget _chipRow(String label, List<(String, String)> items, String value,
          ValueChanged<String> onTap) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
        child: Row(
          children: [
            SizedBox(
                width: 88,
                child: Text(label,
                    style: TextStyle(fontSize: 13, color: pal.label))),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: icosSegmented(items, value, onTap),
              ),
            ),
          ],
        ),
      );

  /// 记账模式说明：两种模式的差别 + 当前选中模式的效果
  Widget _modeIntro() {
    Widget line(String value, String title, String desc) {
      final on = _mode == value;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 16,
            height: 16,
            margin: const EdgeInsets.only(top: 1),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: on ? pal.tint : Colors.transparent,
              border:
                  Border.all(color: on ? pal.tint : pal.tertiary, width: 1.2),
            ),
            child: on
                ? const Icon(Icons.check, size: 10, color: Colors.white)
                : null,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: on ? pal.tint : pal.label)),
                const SizedBox(height: 2),
                Text(desc,
                    style: TextStyle(
                        fontSize: 11,
                        height: 1.5,
                        color: on ? pal.label : pal.secondary)),
              ],
            ),
          ),
        ],
      );
    }

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
          color: pal.surfaceAlt, borderRadius: BorderRadius.circular(10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line(
            'cash',
            '现金流',
            '还款时才记账，每期从扣款账户支出，账单日期即还款日；适合普通按月还款。',
          ),
          const SizedBox(height: 10),
          line(
            'accrual',
            '权责发生',
            '到期先记入「负债账户」，还款时从扣款账户划转冲抵（不计收支）；适合信用卡/花呗先消费后还款。',
          ),
        ],
      ),
    );
  }

  Widget _switchRow(String label, bool value, ValueChanged<bool> onTap) =>
      settingRow(label: label, toggle: icosSwitch(value, onTap));

  Widget _calcRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Text(label, style: TextStyle(fontSize: 12, color: pal.secondary)),
            const Spacer(),
            Flexible(
              child: Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 12, color: pal.label)),
            ),
          ],
        ),
      );

  String _accountName(String? id, {String empty = '请选择'}) {
    if (id == null || id.isEmpty) return empty;
    return store.account(id)?.displayName ?? '已删除账户';
  }

  String _tagLabel() {
    if (_tagIds.isEmpty) return '未选择';
    final names = <String>[];
    for (final id in _tagIds) {
      final t = store.tag(id);
      if (t != null) names.add(t.name);
    }
    return names.isEmpty ? '未选择' : names.join('、');
  }

  Future<void> _pickAccount(bool liability) async {
    final list = _usableAccounts();
    final picked = await showAccountPicker(
      context,
      title: liability ? '选择负债账户' : '选择扣款账户',
      accounts: list,
      selectedId: liability ? _liabilityId : _accountId,
      allowNone: liability,
      noneLabel: '不关联负债账户',
      noneSub: '到期入账记到扣款账户',
      noneIcon: Icons.link_off,
      subtitle: (a) => _accType(a),
    );
    if (picked == null) return;
    setState(() {
      if (liability) {
        _liabilityId = picked.isEmpty ? null : picked;
      } else {
        _accountId = picked;
      }
    });
  }

  /// 账单分期选卡：只列信用卡，并显示当前欠款
  Future<void> _pickCard() async {
    final cards = _creditCards();
    final picked = await showAccountPicker(
      context,
      title: '选择信用卡',
      accounts: cards,
      selectedId: _accountId,
      subtitle: (a) => a.balance < 0
          ? '欠款 ${symbolOf(a.currency)}${fmtMoney(-a.balance)}'
          : '无欠款',
    );
    if (picked == null) return;
    final card = store.account(picked);
    setState(() {
      _accountId = picked;
      _liabilityId = picked;
      if (card != null) {
        _currency = card.currency;
        if (card.ledgerOf.isNotEmpty) _ledger = card.ledgerOf;
      }
      final list = _repayAccounts();
      if (list.isNotEmpty && !list.any((a) => a.id == _repayAccountId)) {
        _repayAccountId = list.first.id;
      }
    });
  }

  /// 选择账单分期的还款账户
  Future<void> _pickRepayAccount() async {
    final list = _repayAccounts();
    if (list.isEmpty) {
      _toast('请先添加一张同地区的储蓄卡');
      return;
    }
    final picked = await showAccountPicker(
      context,
      title: '选择还款账户',
      accounts: list,
      selectedId: _repayAccountId,
      subtitle: (a) => _accType(a),
    );
    if (picked == null) return;
    setState(() => _repayAccountId = picked.isEmpty ? null : picked);
  }

  String _accType(Account a) {
    switch (a.type) {
      case 'credit':
        return '信用卡';
      case 'fund':
        return '储蓄卡';
      case 'invest':
        return '理财';
      default:
        return '账户';
    }
  }

  Future<void> _pickCurrency() async {
    final codes = <String>{store.baseCurrency(), _currency};
    for (final k in store.state.settings.rates.keys) {
      codes.add(k);
    }
    for (final a in store.state.accounts) {
      for (final s in store.accSubs(a)) {
        codes.add(s.code);
      }
    }
    final sorted = codes.where((c) => c.isNotEmpty).toList()..sort();
    final picked = await _sheet(
      '选择币种',
      [for (final c in sorted) (value: c, label: c, sub: null)],
      _currency,
    );
    if (picked != null) setState(() => _currency = picked);
  }

  Future<void> _pickLedger() async {
    final picked = await _sheet(
      '选择账本',
      [
        for (final l in store.state.ledgers)
          (value: l.name, label: l.name, sub: null)
      ],
      _ledger,
    );
    if (picked != null) {
      setState(() {
        _ledger = picked;
        // 账本切换后，如果当前账户不属于该账本则重新挑一个
        final usable = _usableAccounts();
        if (usable.isNotEmpty && !usable.any((a) => a.id == _accountId)) {
          _accountId = usable.first.id;
        }
      });
    }
  }

  Future<void> _pickCategory() async {
    final picked = await showCategoryPicker(context, store, selected: _catId);
    if (picked != null) setState(() => _catId = picked);
  }

  Future<void> _pickDate() async {
    final picked = await showAppDatePicker(
      context: context,
      initialDate: _firstDue,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(
          () => _firstDue = DateTime(picked.year, picked.month, picked.day));
    }
  }

  Future<void> _pickTags() async {
    final picked = List<String>.from(_tagIds);
    await showAppSheet<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
              builder: (ctx, setSheet) => SafeArea(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                      child: Row(
                        children: [
                          Text(tr('选择标签'),
                              style: TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w600)),
                          const Spacer(),
                          TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: Text(tr('完成'))),
                        ],
                      ),
                    ),
                    if (store.state.tags.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(tr('还没有标签，请先在「我的 → 标签管理」里创建'),
                            style:
                                TextStyle(color: pal.secondary, fontSize: 13)),
                      ),
                    for (final t in store.state.tags)
                      pickRow(
                        iconChild:
                            tagIcon(t.color, size: 30, radius: 9, iconSize: 17),
                        title: t.name,
                        selected: picked.contains(t.id),
                        onTap: () => setSheet(() {
                          if (picked.contains(t.id)) {
                            picked.remove(t.id);
                          } else {
                            picked.add(t.id);
                          }
                        }),
                      ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ));
    setState(() => _tagIds = picked);
  }

  Future<String?> _sheet(
    String title,
    List<({String value, String label, String? sub})> items,
    String selected,
  ) {
    return showAppSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(ctx).size.height * 0.7),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                      child: Text(title,
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w600)),
                    ),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final it in items)
                            pickRow(
                              title: it.label,
                              sub: it.sub,
                              selected: it.value == selected,
                              onTap: () => Navigator.pop(ctx, it.value),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ));
  }

  void _save() {
    final bill = _kind == 'bill';
    final principal = inputNumber(_principal.text.trim());
    final periods = inputInt(_periods.text.trim());
    if (principal <= 0) {
      _toast(bill ? '请输入大于 0 的欠款金额' : '请输入大于 0 的本金');
      return;
    }
    if (periods <= 0) {
      _toast('请输入大于 0 的期数');
      return;
    }
    final startSeq = int.tryParse(_billStart.text.trim()) ?? 1;
    if (startSeq < 1 || startSeq > periods) {
      _toast('开始生成期数需在 1 到 $periods 之间');
      return;
    }
    if (!bill && _catId == null) {
      _toast('请先添加并选择一个支出分类');
      return;
    }
    if (_accountId == null) {
      _toast(bill ? '请先添加并选择信用卡' : '请先添加并选择扣款账户');
      return;
    }
    if (bill && _repayAccountId == null) {
      _toast('请选择还款账户');
      return;
    }
    final first = _ymd(_firstDue);
    final input = <String, dynamic>{
      'name': _name.text.trim().isEmpty ? '分期' : _name.text.trim(),
      'kind': _kind,
      'type': 'expense',
      'principal': principal,
      'amount': principal,
      'periods': periods,
      'annualRate': inputNumber(_rate.text.trim()),
      'feePerPeriod': inputNumber(_fee.text.trim()),
      'repayMethod': _method,
      'remainderRule': _remainderRule,
      'accountId': _accountId,
      'liabilityAccountId': bill
          ? (_accountId ?? '')
          : (_mode == 'accrual' ? (_liabilityId ?? '') : ''),
      'catId': bill ? '' : _catId,
      'currency': _currency,
      'ledger': _ledger,
      'note': _note.text.trim(),
      'tagIds': _tagIds,
      'reimbursable': _reimbursable,
      'excludeFromStats': _excludeStats,
      'excludeFromBudget': _excludeBudget,
      'firstDueDate': first,
      'startDate': first,
      'billStartSeq': startSeq,
      if (bill) 'repayAccountId': _repayAccountId ?? '',
      'day': _firstDue.day,
      'enabled': true,
    };
    if (widget.plan == null) {
      // 账单分期固定按权责发生：到期入账到信用卡，还款只冲抵负债
      input['mode'] = bill ? 'accrual' : _mode;
      store.addPeriodic(input);
    } else {
      // 旧版计划未主动改模式时不写 mode，保持原来的到期自动记账
      if (bill) {
        if (!_legacyMode) input['mode'] = 'accrual';
      } else if (!_legacyMode || _modeTouched) {
        input['mode'] = _mode;
      }
      store.updatePeriodic('${widget.plan!['id']}', input);
    }
    widget.controller.commit();
    if (mounted) Navigator.pop(context, true);
  }
}
