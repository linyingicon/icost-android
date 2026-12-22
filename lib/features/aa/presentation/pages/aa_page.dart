import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/widgets/account_picker.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// AA 设置结果：参与人数、他人昵称、分摊方式、本金份额、应收账户。
class AaSetupResult {
  final int people;
  final List<String> names;
  final bool custom;
  final List<double>? shares;
  final String receivableId;

  const AaSetupResult({
    required this.people,
    required this.names,
    required this.custom,
    required this.shares,
    required this.receivableId,
  });

  Map<String, dynamic> toJson() => {
        'people': people,
        'names': names,
        'mode': custom ? 'custom' : 'even',
        if (shares != null) 'shares': shares,
        'receivableAccountId': receivableId,
      };

  factory AaSetupResult.fromBill(Map bill) {
    final parts = bill['participants'] as List? ?? const [];
    final names = <String>[];
    final shares = <double>[
      (num.tryParse('${bill['myPrincipal'] ?? 0}') ?? 0).toDouble()
    ];
    for (final p in parts) {
      if (p is! Map) continue;
      names.add('${p['name'] ?? ''}');
      shares.add((num.tryParse('${p['principal'] ?? 0}') ?? 0).toDouble());
    }
    return AaSetupResult(
      people: (num.tryParse('${bill['people'] ?? (names.length + 1)}') ??
              (names.length + 1))
          .toInt(),
      names: names,
      custom: true,
      shares: shares,
      receivableId: '${bill['receivableAccountId'] ?? ''}',
    );
  }
}

/// AA 设置弹层：人数 / 昵称 / 均分或自定义本金份额 / 应收账户。
Future<AaSetupResult?> showAaSetupSheet(
  BuildContext context, {
  required Store store,
  required double principal,
  required double fee,
  required double discount,
  required String currency,
  String ledger = '',
  AaSetupResult? initial,
}) {
  return showAppSheet<AaSetupResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AaSetupSheet(
            store: store,
            principal: principal,
            fee: fee,
            discount: discount,
            currency: currency,
            ledger: ledger,
            initial: initial,
          ));
}

class _AaSetupSheet extends StatefulWidget {
  final Store store;
  final double principal;
  final double fee;
  final double discount;
  final String currency;
  final String ledger;
  final AaSetupResult? initial;

  const _AaSetupSheet({
    required this.store,
    required this.principal,
    required this.fee,
    required this.discount,
    required this.currency,
    required this.ledger,
    this.initial,
  });

  @override
  State<_AaSetupSheet> createState() => _AaSetupSheetState();
}

class _AaSetupSheetState extends State<_AaSetupSheet> {
  late int _people;
  late List<String> _names;
  late bool _custom;
  late List<double> _shares;
  late String _receivableId;
  String _err = '';

  @override
  void initState() {
    super.initState();
    final init = widget.initial;
    _people = (init?.people ?? 2).clamp(2, 20);
    _names = List<String>.from(init?.names ?? ['好友1']);
    _custom = init?.custom ?? false;
    _shares = List<double>.filled(_people, 0);
    final s = init?.shares;
    if (s != null) {
      for (var i = 0; i < _people && i < s.length; i++) {
        _shares[i] = s[i];
      }
    }
    _receivableId = init?.receivableId ?? _firstReceivableId();
    _resize();
  }

  String _firstReceivableId() {
    final list = _receivableAccounts();
    return list.isEmpty ? '' : list.first.id;
  }

  List<Account> _receivableAccounts() => widget.store.state.accounts
      .where((a) =>
          a.type == 'receivable' &&
          !a.hidden &&
          widget.store.accountInLedger(a, widget.ledger))
      .toList();

  void _resize() {
    while (_names.length > _people - 1) {
      _names.removeLast();
    }
    while (_names.length < _people - 1) {
      _names.add('好友${_names.length + 1}');
    }
    while (_shares.length > _people) {
      _shares.removeLast();
    }
    while (_shares.length < _people) {
      _shares.add(0);
    }
  }

  Map<String, dynamic> get _cfg => {
        'people': _people,
        'names': _names,
        'mode': _custom ? 'custom' : 'even',
        'shares': _custom ? _shares : null,
        'receivableAccountId': _receivableId,
      };

  Map<String, dynamic> get _preview => widget.store
      .aaPreview(widget.principal, widget.fee, widget.discount, _cfg);

  void _setPeople(int n) {
    if (n < 2 || n > 20) return;
    setState(() {
      _people = n;
      _resize();
      _err = '';
    });
  }

  /// 切到自定义时，用当前均分结果预填，避免出现一堆空输入框。
  void _setCustom(bool v) {
    if (v == _custom) return;
    setState(() {
      if (v) {
        final p = _preview;
        _shares = List<double>.from(p['shares'] as List<double>);
      }
      _custom = v;
      _err = '';
    });
  }

  Future<void> _pickReceivable() async {
    final list = _receivableAccounts();
    if (list.isEmpty) {
      final acc = widget.store.addAccount({
        'name': 'AA 待收',
        'type': 'receivable',
        'currency': widget.currency,
        'balance': 0,
      });
      setState(() => _receivableId = acc.id);
      return;
    }
    final id = await showAccountPicker(
      context,
      title: '选择应收账户',
      accounts: list,
      selectedId: _receivableId.isEmpty ? null : _receivableId,
    );
    if (id == null || id.isEmpty || !mounted) return;
    setState(() => _receivableId = id);
  }

  @override
  Widget build(BuildContext context) {
    final p = _preview;
    final total = (p['total'] as num).toDouble();
    final myTotal = (p['myTotal'] as num).toDouble();
    final othersOwed = (p['othersOwed'] as num).toDouble();
    final symbol = symbolOf(widget.currency);
    final shares = p['shares'] as List<double>;
    return SafeArea(
      child: Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.86),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 10, 2),
                child: Row(
                  children: [
                    Text(tr('AA 账单'),
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: pal.label)),
                    const Spacer(),
                    if (widget.initial != null)
                      TextButton(
                        onPressed: () => Navigator.pop(
                          context,
                          const AaSetupResult(
                            people: 1,
                            names: [],
                            custom: false,
                            shares: null,
                            receivableId: '',
                          ),
                        ),
                        child: Text(tr('关闭 AA'),
                            style:
                                TextStyle(fontSize: 13, color: pal.secondary)),
                      ),
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(tr('取消'),
                            style: TextStyle(fontSize: 14, color: pal.tint))),
                  ],
                ),
              ),
              Divider(height: 1, color: pal.separator),
              Flexible(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                  children: [
                    Container(
                      padding: const EdgeInsets.fromLTRB(16, 5, 16, 5),
                      decoration: BoxDecoration(
                          color: pal.bg,
                          borderRadius: BorderRadius.circular(kRadiusTile)),
                      child: Column(
                        children: [
                          _sumRow('总额', '$symbol${fmtMoney(total)}',
                              bold: true),
                          _sumRow('人均', '$symbol${fmtMoney(total / _people)}'),
                          _sumRow('我付', '$symbol${fmtMoney(myTotal)}'),
                          _sumRow('待收', '$symbol${fmtMoney(othersOwed)}',
                              color: pal.orange),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(tr('分摊设置'), style: _sectionStyle),
                    const SizedBox(height: 2),
                    _settingRow(
                      '参与人数',
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        _stepBtn(Icons.remove_rounded,
                            () => _setPeople(_people - 1)),
                        SizedBox(
                          width: 42,
                          child: Center(
                            child: Text('$_people',
                                style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: pal.label,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures()
                                    ])),
                          ),
                        ),
                        _stepBtn(
                            Icons.add_rounded, () => _setPeople(_people + 1)),
                      ]),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Text(tr('分摊方式'),
                            style: TextStyle(fontSize: 14, color: pal.label)),
                        const Spacer(),
                        SizedBox(
                          width: 190,
                          height: 34,
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                                color: pal.bg,
                                borderRadius: BorderRadius.circular(9)),
                            child: Row(
                              children: [
                                Expanded(
                                    child: _segment('均分', !_custom,
                                        () => _setCustom(false))),
                                Expanded(
                                    child: _segment('自定义份额', _custom,
                                        () => _setCustom(true))),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    InkWell(
                      onTap: _pickReceivable,
                      child: _settingRow(
                        '应收账户',
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(
                              widget.store.account(_receivableId)?.displayName ??
                                  (_receivableAccounts().isEmpty
                                      ? '新建 AA 待收'
                                      : '请选择'),
                              style: TextStyle(
                                  fontSize: 14,
                                  color: _receivableId.isEmpty
                                      ? pal.orange
                                      : pal.secondary)),
                          const SizedBox(width: 2),
                          Icon(Icons.chevron_right,
                              size: 18, color: pal.chevron),
                        ]),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(tr('参与人'), style: _sectionStyle),
                    const SizedBox(height: 4),
                    _personRow(0, '我', shares[0], null),
                    for (var i = 1; i < _people; i++)
                      _personRow(i, _names[i - 1], shares[i], i - 1),
                    if (_custom) ...[
                      const SizedBox(height: 8),
                      Text(
                        () {
                          final sum = _shares.fold<double>(0, (a, b) => a + b);
                          final diff = round2(widget.principal - sum);
                          return '已分配本金 $symbol${fmtMoney(sum)} · '
                              '差额 $symbol${fmtMoney(diff)}（计入我的份额）';
                        }(),
                        style: TextStyle(
                            fontSize: 11.5,
                            color: pal.secondary,
                            fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                      const SizedBox(height: 2),
                      Text(tr('自定义的是「本金份额」，手续费 / 优惠仍按人均分摊'),
                          style:
                              TextStyle(fontSize: 10.5, color: pal.tertiary)),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_err.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(_err,
                            style: TextStyle(fontSize: 12, color: pal.red)),
                      ),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: pal.tint,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14))),
                        onPressed: () {
                          // 没有应收账户时自动建一个，避免确定后无法保存
                          var recId = _receivableId;
                          if (othersOwed > 0 && recId.isEmpty) {
                            recId = widget.store.addAccount({
                              'name': 'AA 待收',
                              'type': 'receivable',
                              'currency': widget.currency,
                              'balance': 0,
                            }).id;
                          }
                          if (_custom) {
                            // 我的份额由总额兜底，只需保证其他人合计不超过本金
                            final others = _shares
                                .skip(1)
                                .fold<double>(0, (a, b) => a + b);
                            if (others > widget.principal + 0.01) {
                              setState(() => _err = '其他人的份额合计不能超过本金总额');
                              return;
                            }
                          }
                          Navigator.pop(
                            context,
                            AaSetupResult(
                              people: _people,
                              names: List<String>.from(_names),
                              custom: _custom,
                              shares:
                                  _custom ? List<double>.from(_shares) : null,
                              receivableId: recId,
                            ),
                          );
                        },
                        child: Text(tr('确定')),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  TextStyle get _sectionStyle => TextStyle(fontSize: 12, color: pal.secondary);

  Widget _sumRow(String label, String value,
      {bool bold = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Text(label, style: TextStyle(fontSize: 13, color: pal.secondary)),
          const Spacer(),
          Text(value,
              style: TextStyle(
                  fontSize: bold ? 18 : 14,
                  fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
                  color: color ?? pal.label,
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ),
    );
  }

  Widget _settingRow(String label, Widget trailing) {
    return Container(
      height: 50,
      decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: pal.separator, width: 0.5))),
      child: Row(
        children: [
          Text(label, style: TextStyle(fontSize: 14, color: pal.label)),
          const Spacer(),
          trailing,
        ],
      ),
    );
  }

  Widget _stepBtn(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
            color: pal.bg, borderRadius: BorderRadius.circular(8)),
        child: Icon(icon, size: 16, color: pal.label),
      ),
    );
  }

  Widget _segment(String label, bool on, VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? pal.tint : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: 12.5,
                fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                color: on ? Colors.white : pal.secondary)),
      ),
    );
  }

  Future<void> _editName(int i) async {
    final ctl = TextEditingController(text: _names[i]);
    final text = await showAppDialog<String>(
      context: context,
      builder: (ctx) => AppDialog(
        backgroundColor: pal.surface,
        title:
            Text(tr('参与人昵称'), style: TextStyle(fontSize: 16, color: pal.label)),
        icon: Icons.person_outline_rounded,
        content: TextField(
          controller: ctl,
          maxLength: 12,
          style: TextStyle(fontSize: 14, color: pal.label),
          decoration: const InputDecoration(hintText: '例如：小王'),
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
    if (text == null || !mounted) return;
    setState(() => _names[i] = text.isEmpty ? '好友${i + 1}' : text);
  }

  /// 参与人行：自定义模式下份额可编辑，均分模式只展示。
  Widget _personRow(int index, String name, double share, int? nameIndex) {
    final symbol = symbolOf(widget.currency);
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          CircleAvatar(
            radius: 13,
            backgroundColor: pal.bg,
            child: Text(index == 0 ? '我' : '${index + 1}',
                style: TextStyle(fontSize: 11, color: pal.secondary)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: nameIndex == null ? null : () => _editName(nameIndex),
              child: Row(
                children: [
                  Flexible(
                    child: Text(name.isEmpty ? '好友${index + 1}' : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, color: pal.label)),
                  ),
                  if (nameIndex != null) ...[
                    const SizedBox(width: 5),
                    Icon(Icons.edit_outlined, size: 13, color: pal.tertiary),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          // 我的份额由「本金总额 − 其他人」自动得出，只展示不直接编辑
          if (_custom && nameIndex != null)
            SizedBox(
              width: 112,
              height: 36,
              child: TextFormField(
                key: ValueKey('aa_share_$index'),
                initialValue: share == 0 ? '' : share.toStringAsFixed(2),
                textAlign: TextAlign.right,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: TextStyle(
                    fontSize: 14,
                    color: pal.label,
                    fontFeatures: const [FontFeature.tabularFigures()]),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: pal.bg,
                  prefixText: '$symbol ',
                  prefixStyle: TextStyle(fontSize: 12, color: pal.secondary),
                  hintText: '0.00',
                  hintStyle: TextStyle(fontSize: 13, color: pal.tertiary),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(9),
                      borderSide: BorderSide.none),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(9),
                      borderSide: BorderSide.none),
                  focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(9),
                      borderSide: BorderSide(color: pal.tint, width: 1)),
                ),
                onChanged: (v) {
                  final d = double.tryParse(v.trim().replaceAll(',', '')) ?? 0;
                  _shares[index] = d < 0 ? 0 : d;
                  setState(() => _err = '');
                },
              ),
            )
          else
            Text('$symbol${fmtMoney(share)}',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: pal.label,
                    fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ),
    );
  }
}

/// AA 详情：每人应摊 / 已收 / 待收，支持部分收款与整组删除。
class AaDetailPage extends StatefulWidget {
  final AppController controller;
  final String aaId;

  const AaDetailPage({super.key, required this.controller, required this.aaId});

  @override
  State<AaDetailPage> createState() => _AaDetailPageState();
}

class _AaDetailPageState extends State<AaDetailPage> {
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

  Future<void> _collect(int index, Map p) async {
    final bill = store.aaBill(widget.aaId);
    if (bill == null) return;
    final recAccId = '${bill['receivableAccountId'] ?? ''}';
    if (recAccId.isEmpty) {
      showAppToast(context, '这笔 AA 没有应收账户');
      return;
    }
    final list = store.state.accounts
        .where((a) =>
            !a.hidden &&
            a.type != 'rc' &&
            a.type != 'receivable' &&
            a.id != recAccId &&
            store.accountInLedger(a, store.state.ledger))
        .toList();
    if (list.isEmpty) {
      showAppToast(context, '还没有可收款的储蓄卡账户');
      return;
    }
    final toId = await showAccountPicker(
      context,
      title: '收款到',
      accounts: list,
    );
    if (toId == null || toId.isEmpty || !mounted) return;
    final share = (num.tryParse('${p['share'] ?? 0}') ?? 0).toDouble();
    final paid = (num.tryParse('${p['paid'] ?? 0}') ?? 0).toDouble();
    final remain = share - paid;
    if (remain <= 0) return;
    final amt = await appAskNumber(
      context,
      title: '收款金额',
      initial: remain,
      prefix: symbolOf('${bill['currency']}'),
    );
    if (amt == null || amt <= 0 || !mounted) return;
    final t = store.payAa(widget.aaId, index, amt, toId);
    if (t == null) return;
    widget.controller.commit();
    if (mounted) setState(() {});
  }

  Future<void> _delete() async {
    final bill = store.aaBill(widget.aaId);
    if (bill == null) return;
    final ok = await askConfirm(
        context, '删除 AA 账单？', '会同时删除手续费 / 优惠从属账单，以及代付和收款转账。',
        okText: '删除');
    if (ok != true || !mounted) return;
    store.deleteRecord('${bill['ownerRecordId'] ?? ''}');
    widget.controller.commit();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final bill = store.aaBill(widget.aaId);
    final symbol = symbolOf('${bill?['currency'] ?? store.baseCurrency()}');
    return IcosPage(
      title: 'AA 账单',
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: bill == null
          ? [
              Padding(
                padding: const EdgeInsets.only(top: 120),
                child: Center(
                    child: Text(tr('这笔 AA 账单已不存在'),
                        style: TextStyle(color: pal.secondary))),
              ),
            ]
          : [
              _summary(bill, symbol),
              const SizedBox(height: 14),
              Text(tr('参与人'),
                  style: TextStyle(fontSize: 13, color: pal.secondary)),
              const SizedBox(height: 8),
              ..._participants(bill, symbol),
              const SizedBox(height: 20),
              TextButton(
                onPressed: _delete,
                child: Text(tr('删除这笔 AA 账单'), style: TextStyle(color: pal.red)),
              ),
            ],
    );
  }

  Widget _summary(Map bill, String symbol) {
    final total = num.tryParse('${bill['total'] ?? 0}') ?? 0;
    final myShare = num.tryParse('${bill['myShare'] ?? 0}') ?? 0;
    final unpaid = store.aaUnpaid(bill);
    final settled = '${bill['status'] ?? ''}' == 'settled';
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
          color: pal.surface, borderRadius: BorderRadius.circular(kRadiusTile)),
      child: Column(
        children: [
          Row(
            children: [
              Text(tr('总额'),
                  style: TextStyle(fontSize: 13, color: pal.secondary)),
              const Spacer(),
              Text('$symbol${fmtMoney(total)}',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: pal.label)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(tr('我的份额'),
                  style: TextStyle(fontSize: 13, color: pal.secondary)),
              const Spacer(),
              Text('$symbol${fmtMoney(myShare)}',
                  style: TextStyle(fontSize: 14, color: pal.label)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(tr('待收'),
                  style: TextStyle(fontSize: 13, color: pal.secondary)),
              const Spacer(),
              Text(
                settled || unpaid <= 0 ? '已结清' : '$symbol${fmtMoney(unpaid)}',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: settled || unpaid <= 0 ? pal.posGreen : pal.orange),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _participants(Map bill, String symbol) {
    final parts = bill['participants'];
    if (parts is! List || parts.isEmpty) {
      return [
        Text(tr('没有其他参与人'),
            style: TextStyle(fontSize: 13, color: pal.secondary))
      ];
    }
    final out = <Widget>[];
    for (var i = 0; i < parts.length; i++) {
      final p = parts[i];
      if (p is! Map) continue;
      final share = (num.tryParse('${p['share'] ?? 0}') ?? 0).toDouble();
      final paid = (num.tryParse('${p['paid'] ?? 0}') ?? 0).toDouble();
      final remain = share - paid;
      out.add(Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: BorderRadius.circular(kRadiusTile)),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${p['name'] ?? '好友'}',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: pal.label)),
                  const SizedBox(height: 3),
                  Text(
                      '应摊 $symbol${fmtMoney(share)} · 已收 $symbol${fmtMoney(paid)}',
                      style: TextStyle(fontSize: 11.5, color: pal.secondary)),
                ],
              ),
            ),
            if (remain > 0.004)
              TextButton(
                onPressed: () => _collect(i, p),
                child: Text('收款 $symbol${fmtMoney(remain)}'),
              )
            else
              Text(tr('已收齐'),
                  style: TextStyle(fontSize: 12, color: pal.posGreen)),
          ],
        ),
      ));
    }
    return out;
  }
}
