import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/features/accounts/presentation/widgets/account_picker.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 应收 / 应付明细页（对齐 Web openReceivablePage）：
/// 上方「应收/应付」并排卡点击后进入，集中展示该类型账户，
/// 每行可收款/付款结算 + 进详情，右上角 + 新增应收/应付账户。
class ReceivablePage extends StatefulWidget {
  final AppController controller;

  /// 'receivable' = 应收，'payable' = 应付
  final String type;

  const ReceivablePage({
    super.key,
    required this.controller,
    required this.type,
  });

  @override
  State<ReceivablePage> createState() => _ReceivablePageState();
}

class _ReceivablePageState extends State<ReceivablePage> {
  bool get _isR => widget.type == 'receivable';
  String get _label => _isR ? '应收' : '应付';
  Store get _store => widget.controller.store!;

  List<Account> get _list => _store.state.accounts
      .where((a) => !a.hidden && a.type == widget.type)
      // AA 组全部收齐后，待收记录自动结束，不再占着「应收」列表
      .where((a) => !(_isR && _store.aaReceivableDone(a)))
      // 已结清（余额为 0）的账户不再显示，避免出现无金额可收 / 可付的空记录
      .where((a) => _store.accTotalBase(a).abs() > 0.005)
      .toList();

  bool _overdue(Account a) {
    final due = a.dueDate;
    return due != null &&
        due.isNotEmpty &&
        due.compareTo(todayDateKey()) < 0 &&
        _store.accTotalBase(a).abs() > 0.005;
  }

  Future<void> _openDetail(Account a) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) =>
          AccountDetailPage(controller: widget.controller, account: a),
    ));
    if (mounted) setState(() {});
  }

  Future<void> _add() async {
    final added = await createAccountFlow(context, widget.controller);
    if (added && mounted) setState(() {});
  }

  /// 收款/付款结算弹层（对齐 Web openSettleSheet，真实生成转账）
  Future<void> _settle(Account acc) async {
    final base = _store.baseCurrency();
    final cur = acc.currency.isEmpty ? base : acc.currency;
    final bal = _store.accTotalIn(acc).abs();
    final sym = symbolOf(cur);
    final amountCtrl = TextEditingController(text: bal.toStringAsFixed(2));

    // 可选现金账户：非信用 / 非应收应付 / 未隐藏
    final candidates = _store.state.accounts
        .where((a) =>
            !a.hidden &&
            a.type != 'rc' &&
            a.type != 'credit' &&
            a.type != 'payable' &&
            a.type != 'receivable' &&
            a.id != acc.id)
        .toList();
    String? cashId;
    // 优先账户（对齐 Web priorityIncomeAccount / priorityExpenseAccount）
    final pref = _isR
        ? _store.state.settings.priorityIncomeAccount
        : _store.state.settings.priorityExpenseAccount;
    Account? picked;
    picked = candidates.where((a) => a.id == pref).firstOrNull ??
        candidates.where((a) => a.currency == cur).firstOrNull ??
        (candidates.isNotEmpty ? candidates.first : null);
    cashId = picked?.id;

    final err = await showAppSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(
              builder: (ctx, setSheet) => Padding(
                padding: EdgeInsets.fromLTRB(
                    18, 16, 18, 18 + MediaQuery.of(ctx).viewInsets.bottom),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${_label}结算',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text('待${_isR ? '收' : '付'} $sym${fmtMoney(bal)}',
                        style: TextStyle(fontSize: 12, color: pal.secondary)),
                    const SizedBox(height: 16),
                    TextField(
                      key: const Key('settle-amount'),
                      controller: amountCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: '本次${_label}金额',
                        prefixText: sym,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    InkWell(
                      onTap: () async {
                        final id = await showAccountPicker(
                          ctx,
                          title: '${_isR ? '收款' : '付款'}账户',
                          accounts: candidates,
                          selectedId: cashId,
                          subtitle: (a) =>
                              '${symbolOf(a.currency)} ${fmtMoney(_store.accTotalIn(a))}',
                        );
                        if (id != null && id.isNotEmpty) {
                          setSheet(() => cashId = id);
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            vertical: 13, horizontal: 12),
                        decoration: BoxDecoration(
                            color: pal.bg,
                            borderRadius: BorderRadius.circular(10)),
                        child: Row(
                          children: [
                            Icon(Icons.wallet_outlined,
                                size: 18, color: pal.secondary),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _store.account(cashId)?.displayName ?? '请选择账户',
                                style: TextStyle(fontSize: 14),
                              ),
                            ),
                            Icon(Icons.chevron_right,
                                size: 18, color: pal.tertiary),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(tr('结算会生成一笔账户转账，不计入收入或支出。'),
                        style: TextStyle(fontSize: 11, color: pal.tertiary)),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: primaryButton('确认结算', () {
                        final n = inputNumber(amountCtrl.text.trim());
                        if (cashId == null) {
                          Navigator.pop(ctx, '请选择${_isR ? '收款' : '付款'}账户');
                          return;
                        }
                        final error =
                            _store.settleReceivable(acc.id, n, cashId!);
                        if (error == null) widget.controller.commit();
                        Navigator.pop(ctx, error);
                      }),
                    ),
                  ],
                ),
              ),
            ));
    if (err != null && mounted) {
      showAppToast(context, err);
    } else if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final symbol = symbolOf(_store.baseCurrency());
    final list = _list;
    return Scaffold(
      backgroundColor: pal.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.of(context).maybePop(),
                    behavior: HitTestBehavior.opaque,
                    child: Container(
                      width: 32,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                          color: pal.surface,
                          borderRadius: BorderRadius.circular(16)),
                      child: Icon(Icons.chevron_left,
                          size: 21, color: pal.secondary),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_label,
                            style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.4,
                                color: pal.label)),
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            _isR ? '借出与待收都放这里' : '借入与待付都放这里',
                            style:
                                TextStyle(fontSize: 11, color: pal.secondary),
                          ),
                        ),
                      ],
                    ),
                  ),
                  pageAction(icon: Icons.add, onTap: _add),
                ],
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? emptyState(
                      icon: _isR ? Icons.call_received : Icons.call_made,
                      title: '还没有$_label',
                      text: _isR ? '添加一个「借出」账户开始记录' : '添加一个「借入」账户开始记录')
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 24),
                      children: [
                        for (final a in list) _row(a, symbol),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(Account a, String symbol) {
    final overdue = _overdue(a);
    final bal = _store.accTotalIn(a).abs();
    final cur = a.currency.isEmpty ? _store.baseCurrency() : a.currency;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
          color: pal.surface, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _isR ? Icons.call_received : Icons.call_made,
                size: 16,
                color: _isR ? pal.green : pal.red,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(a.displayName,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: pal.label)),
              ),
              if (overdue)
                Text(tr('已逾期'), style: TextStyle(fontSize: 10, color: pal.red)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _store.state.hideAmounts
                ? '****'
                : '${_isR ? '+' : '-'}${symbolOf(cur)}${fmtMoney(bal)}',
            style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: _isR ? pal.green : pal.red),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: primaryButton(_isR ? '收款' : '付款', () => _settle(a)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 40,
                  child: OutlinedButton(
                    onPressed: () => _openDetail(a),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: pal.separator),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text(tr('详情'),
                        style: TextStyle(fontSize: 14, color: pal.label)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
