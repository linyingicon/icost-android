import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 可用于该信用卡还款的储蓄卡：
/// 内地卡只能用内地储蓄卡，香港卡只能用香港同币种储蓄卡。
List<Account> repayAccountCandidates(Store store, Account card, String cur) {
  final region = store.regionOf(card);
  return store.state.accounts.where((a) {
    if (a.hidden || a.id == card.id) return false;
    if (a.type != 'fund' && a.type != 'recharge') return false;
    if (store.regionOf(a) != region) return false;
    for (final s in store.accSubs(a)) {
      if (s.code == cur) return true;
    }
    return false;
  }).toList();
}

/// 信用卡快速还款：直接打开「记一笔」的转账界面。
/// · 转入账户固定为当前信用卡；
/// · 转出账户只能在该卡可用的储蓄卡（地区 / 币种匹配）中选择；
/// · 金额默认取「本期应还」，不包含账单日之后的未出账消费，可自行修改。
Future<bool> showQuickRepay(
    BuildContext context, AppController controller, Account card) async {
  final store = controller.store;
  if (store == null) return false;

  final subs = store.accSubs(card);
  num debtOf(String code) {
    for (final s in subs) {
      if (s.code == code) {
        final v = -s.balance;
        return v > 0 ? v : 0;
      }
    }
    return 0;
  }

  CreditStatement? statementOf(String code) =>
      store.creditStatement(card, currency: code);

  /// 本期应还（已扣掉账单日后的还款）；没有账单日时退回总欠款
  num repayOf(String code) => statementOf(code)?.amount ?? debtOf(code);

  final codes = <String>[];
  for (final s in subs) {
    if (s.code.isNotEmpty && !codes.contains(s.code)) codes.add(s.code);
  }
  if (codes.isEmpty) codes.add(store.accMain(card));

  // 多币种卡：默认选欠款最多的币种，也允许用户切换
  var cur = codes.first;
  for (final c in codes) {
    if (debtOf(c) > debtOf(cur)) cur = c;
  }
  if (codes.length > 1) {
    final picked = await showAppSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                    child: Row(children: [
                      Text(tr('用哪个币种还款'),
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w600)),
                    ]),
                  ),
                  for (final c in codes)
                    pickRow(
                      title: '${currencyName(c)}  $c',
                      sub: '本期应还 ${symbolOf(c)}${fmtMoney(repayOf(c))}'
                          '${(statementOf(c)?.unbilled ?? 0) > 0 ? ' · 未出账 ${symbolOf(c)}${fmtMoney(statementOf(c)!.unbilled)}' : ''}',
                      selected: c == cur,
                      onTap: () => Navigator.pop(ctx, c),
                    ),
                  const SizedBox(height: 8),
                ],
              ),
            ));
    if (picked == null) return false;
    cur = picked;
  }

  // 跨 await 之后再用 context 前先确认组件还在，避免对已销毁的页面弹窗
  if (!context.mounted) return false;

  final region = store.regionOf(card);
  final candidates = repayAccountCandidates(store, card, cur);

  if (candidates.isEmpty) {
    showAppToast(
        context,
        region == 'hk'
            ? '没有可用的香港${currencyName(cur)}储蓄卡，请先添加香港储蓄卡'
            : '没有可用的内地储蓄卡，请先添加内地储蓄卡');
    return false;
  }

  // 转出账户不预选，由用户在记账页手动选择（候选范围已按地区/币种限制）
  await Navigator.of(context).push(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => EditorPage(
      controller: controller,
      defaultMonth: nowMonth(),
      preset: {
        'type': 'transfer',
        'toAccountId': card.id,
        'currency': cur,
        // 必须显式指定到账币种：否则编辑器会回落到转入账户主币种，
        // 多币种信用卡选港币还款时会入账到人民币子账户。
        'toCurrency': cur,
        'amount': repayOf(cur),
        'note': '信用卡还款',
        // 还款标记：creditRepayments / 还款记录列表靠它识别，缺了就是空列表
        'extra': {'repayment': true, 'creditAccountId': card.id},
      },
      fromAccountIds: [for (final a in candidates) a.id],
      toAccountIds: [card.id],
    ),
  ));
  return true;
}
