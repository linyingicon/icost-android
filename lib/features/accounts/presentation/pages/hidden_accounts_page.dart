import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 已隐藏资产页（对齐 Web openHiddenAccounts）：
/// 资产页「已隐藏 N 个账户」点击后进入，列出所有隐藏账户，
/// 可查看 / 编辑 / 取消隐藏（恢复显示并重新计入净资产）。
class HiddenAccountsPage extends StatefulWidget {
  final AppController controller;
  final bool archived;

  const HiddenAccountsPage(
      {super.key, required this.controller, this.archived = false});

  @override
  State<HiddenAccountsPage> createState() => _HiddenAccountsPageState();
}

class _HiddenAccountsPageState extends State<HiddenAccountsPage> {
  Store get _store => widget.controller.store!;

  List<Account> get _list => _store.state.accounts
      .where((a) => widget.archived ? a.archived : (a.hidden && !a.archived))
      .toList();

  Future<void> _openDetail(Account a) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) =>
          AccountDetailPage(controller: widget.controller, account: a),
    ));
    if (mounted) setState(() {});
  }

  Future<void> _edit(Account a) async {
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => AccountFormSheet(
            controller: widget.controller, account: a, fullPage: true),
      ),
    );
    if (result == null || !mounted) return;
    if (result['delete'] == true) {
      final deleted = await deleteAccountFlow(context, widget.controller, a);
      if (deleted && mounted) setState(() {});
      return;
    }
    // 余额改动必须走留痕路径（差额生成「余额调整」账单），
    // 不能直接 updateAccount 覆盖，否则统计与流水对不上。
    _store.updateAccountWithBalanceTrace(a.id, result);
    widget.controller.commit();
    setState(() {});
  }

  void _restore(Account a) {
    if (widget.archived) {
      _store.updateAccount(a.id, {'archived': false});
    } else {
      _store.setAccountHidden(a.id, false);
    }
    widget.controller.commit();
    setState(() {});
    showAppToast(context, '已恢复「${a.name}」');
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return Scaffold(
      backgroundColor: pal.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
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
                    child: Text(
                      widget.archived ? '已归档账户' : '已隐藏资产',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                          color: pal.label),
                    ),
                  ),
                  const SizedBox(width: 32),
                ],
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? emptyState(
                      icon: Icons.visibility_off_outlined,
                      title: widget.archived ? '没有归档的账户' : '没有隐藏的账户',
                      text: widget.archived
                          ? '归档账户会出现在这里，可随时恢复'
                          : '隐藏的账户会出现在这里，可随时恢复')
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
                          child: Text(
                            widget.archived
                                ? '归档账户不计入总资产及净资产，不可用于新记账。'
                                : '隐藏的账户不计入净资产，也不会出现在记账的账户选择里。',
                            style: TextStyle(fontSize: 11, color: pal.tertiary),
                          ),
                        ),
                        groupTitle(
                            '${widget.archived ? '已归档' : '已隐藏'} · ${list.length}'),
                        for (final a in list) _card(a),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card(Account a) {
    final subs = _store.accSubs(a);
    final subText = subs.length > 1
        ? subs.map((s) => '${s.code} ${fmtMoney(s.balance)}').join(' · ')
        : '${a.currency} ${fmtMoney(_store.accTotalIn(a))}';
    return Container(
      key: ValueKey('hidden-acc-${a.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: BoxDecoration(
          color: pal.surface, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => _openDetail(a),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: pal.surfaceAlt,
                      borderRadius: BorderRadius.circular(10)),
                  child: Icon(Icons.visibility_off_outlined,
                      size: 17, color: pal.secondary),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(a.displayName,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: pal.label)),
                      const SizedBox(height: 2),
                      Text(subText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: pal.secondary)),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  _store.state.hideAmounts
                      ? '****'
                      : '${symbolOf(a.currency)}${fmtMoney(_store.accTotalIn(a))}',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: _store.accTotalIn(a) < 0 ? pal.red : pal.label),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 36,
                  child: OutlinedButton(
                    onPressed: () => _edit(a),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: pal.separator),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    child: Text(tr('编辑'),
                        style: TextStyle(fontSize: 13, color: pal.label)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 36,
                  child: primaryButton('取消隐藏', () => _restore(a)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
