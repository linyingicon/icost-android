import 'package:flutter/material.dart';

import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/widgets/account_picker.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

String _ymd(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 统一「延迟到账」入口：先选退款或报销，再设置预计到账时间。
/// 报销还可选到账卡片，退款默认回到原账户。
Future<bool> showArrivalSetup(
  BuildContext context, {
  required Store store,
  required Record record,
}) async {
  if (record.type != 'expense' ||
      record.refunded ||
      record.claimStatus == 'done') {
    return false;
  }
  final refundOn = store.state.settings.refundEnabled;
  final kind = await showOptionDialog<String>(
      context: context,
      bare: true,
      builder: (ctx) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    children: [
                      if (refundOn)
                        SheetOptionCard(
                          title: '退款',
                          fullWidth: true,
                          solid: true,
                          onTap: () => Navigator.pop(ctx, 'refund'),
                        ),
                      if (refundOn) const SizedBox(height: 6),
                      SheetOptionCard(
                        title: '报销',
                        fullWidth: true,
                        solid: true,
                        onTap: () => Navigator.pop(ctx, 'claim'),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
                  child: SheetCancelButton(
                      solid: true, onTap: () => Navigator.pop(ctx)),
                ),
              ],
            ),
          ));
  if (kind == null || !context.mounted) return false;
  if (kind == 'refund') {
    final initial =
        DateTime.tryParse('${record.raw['refundExpectedAt'] ?? ''}') ??
            DateTime.now().add(const Duration(days: 7));
    final picked = await showAppDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null) return false;
    if (!context.mounted) return false;
    // 设了到期日即自动到账：确认后到期当天按原金额记一笔退款收入，无需手动登记。
    final confirmed = await showOptionDialog<bool>(
        context: context,
        builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
                    child: Row(
                      children: [
                        Text(tr('退款到账'),
                            style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: pal.label)),
                        const Spacer(),
                        closeButton(() => Navigator.pop(ctx)),
                      ],
                    ),
                  ),
                  settingRow(
                    icon: Icons.auto_awesome_outlined,
                    iconColor: pal.orange,
                    label: '到期自动入账',
                    value: '已开启',
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                    child: Text(tr('到期自动按原金额记一笔「退款」收入到原账户，无需手动登记。'),
                        style: TextStyle(
                            fontSize: 10.5, color: pal.tertiary, height: 1.5)),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                    child: primaryButton('确定', () => Navigator.pop(ctx, true)),
                  ),
                ],
              ),
            ));
    if (confirmed != true) return false;
    store.setRefundTracking(record.id,
        expectedAt: _ymd(picked), target: '原账户', autoArrive: true);
    return true;
  }
  final res = await showClaimSetup(
    context,
    store: store,
    initialAccountId: '${record.raw['claimAccountId'] ?? ''}',
    initialCurrency:
        '${record.raw['claimCurrency'] ?? record.currency}',
    sourceCurrency: record.currency,
    initialDate: '${record.raw['claimExpectedAt'] ?? ''}',
    initialAutoArrive: record.raw['autoArrive'] == true,
  );
  if (res == null) return false;
  store.setClaimTracking(
    record.id,
    expectedAt: res.date,
    accountId: res.accountId,
    currency: res.currency,
    target: store.account(res.accountId)?.name ?? '',
    autoArrive: res.autoArrive,
  );
  return true;
}

/// 报销到账设置：选到账卡片 + 到账币种 + 预计到账日期。
/// 统一「报销」与「待到账」入口，到账后收入进入所选卡片对应币种子账户。
Future<
    ({
      String accountId,
      String currency,
      String date,
      bool autoArrive
    })?> showClaimSetup(
  BuildContext context, {
  required Store store,
  String initialAccountId = '',
  String initialCurrency = '',
  String sourceCurrency = '',
  String initialDate = '',
  bool initialAutoArrive = false,
}) {
  // 报销到账账户：Reward+ 是积分账户，不能作为到账/收付款目标
  final accounts =
      store.state.accounts.where((a) => !a.hidden && a.type != 'rc').toList();
  var accountId = initialAccountId;
  // 设了到期日即自动到账：不再提供手动开关，始终按自动入账处理。
  const autoArrive = true;
  // 到账卡片不预设成付款卡：优先上次报销用的卡，其次优先收入账户
  if (store.account(accountId) == null) {
    accountId = '${store.state.settings.raw['claimAccountId'] ?? ''}';
  }
  if (store.account(accountId) == null) {
    accountId = store.state.settings.priorityIncomeAccount;
  }
  if (store.account(accountId) == null && accounts.isNotEmpty) {
    final funds = accounts.where(
        (a) => a.type == 'fund' || a.type == 'recharge' || a.type == 'safe');
    accountId = (funds.isNotEmpty ? funds.first : accounts.first).id;
  }
  var date = DateTime.tryParse(initialDate) ??
      DateTime.now().add(const Duration(days: 7));

  // 到账币种：多币种卡可选择人民币等子币种；默认沿用报销支出币种。
  var currency = initialCurrency.isNotEmpty
      ? initialCurrency
      : (sourceCurrency.isNotEmpty
          ? sourceCurrency
          : store.baseCurrency());
  List<String> currenciesOf(String accId) {
    final a = store.account(accId);
    if (a == null) return [currency];
    final codes = store.accSubs(a).map((s) => s.code).toList();
    if (codes.isEmpty) return [a.currency];
    if (!codes.contains(currency)) {
      currency = codes.contains(sourceCurrency)
          ? sourceCurrency
          : (codes.contains(store.baseCurrency())
              ? store.baseCurrency()
              : codes.first);
    }
    return codes;
  }

  currenciesOf(accountId);

  return showAppSheet<
      ({String accountId, String currency, String date, bool autoArrive})>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
            builder: (ctx, setSheet) {
              final account = store.account(accountId);
              final currencies = currenciesOf(accountId);
              final crossCur =
                  sourceCurrency.isNotEmpty && currency != sourceCurrency;
              return SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('报销到账设置'),
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: pal.label)),
                      const SizedBox(height: 4),
                      Text(tr('选好到账卡片和预计日期，到账后再入账'),
                          style: TextStyle(fontSize: 12, color: pal.secondary)),
                      const SizedBox(height: 14),
                      card([
                        settingRow(
                          icon: Icons.credit_card,
                          label: '到账卡片',
                          value: account?.displayName ?? '请选择',
                          onTap: () async {
                            final id = await showAccountPicker(
                              ctx,
                              title: '报销款到账卡片',
                              accounts: accounts,
                              selectedId: accountId,
                              subtitle: (a) =>
                                  a.type == 'credit' || a.type == 'huabei'
                                      ? '信用卡 · 到账后抵扣欠款'
                                      : '资金账户',
                            );
                            if (id != null && id.isNotEmpty) {
                              setSheet(() {
                                accountId = id;
                                currenciesOf(id);
                              });
                            }
                          },
                        ),
                        if (currencies.length > 1)
                          Padding(
                            padding:
                                const EdgeInsets.fromLTRB(14, 2, 14, 10),
                            child: Wrap(
                              spacing: 8,
                              children: currencies.map((c) {
                                return ChoiceChip(
                                  label: Text(c),
                                  selected: c == currency,
                                  onSelected: (_) =>
                                      setSheet(() => currency = c),
                                );
                              }).toList(),
                            ),
                          ),
                        settingRow(
                          icon: Icons.event_outlined,
                          label: '预计到账',
                          value: _ymd(date),
                          onTap: () async {
                            final picked = await showAppDatePicker(
                              context: ctx,
                              initialDate: date,
                              firstDate: DateTime(2020),
                              lastDate: DateTime(2100),
                            );
                            if (picked != null) setSheet(() => date = picked);
                          },
                        ),
                        settingRow(
                          icon: Icons.auto_awesome_outlined,
                          iconColor: pal.orange,
                          label: '到期自动入账',
                          value: '已开启',
                        ),
                      ]),
                      const SizedBox(height: 12),
                      Text(
                          crossCur
                              ? '到期按$currency实际到账金额记报销收入；与$sourceCurrency本金的折算差额自动记「汇兑损益」，不重复扣余额。'
                              : '到期自动按原金额记一笔「报销」收入到所选卡片，无需手动登记。',
                          style: TextStyle(
                              fontSize: 10.5,
                              color: pal.tertiary,
                              height: 1.5)),
                      const SizedBox(height: 16),
                      primaryButton('确定', () {
                        // 记住这次选的卡和币种，下次报销默认使用
                        store.state.settings.raw['claimAccountId'] = accountId;
                        store.state.settings.raw['claimCurrency'] = currency;
                        Navigator.pop(ctx, (
                          accountId: accountId,
                          currency: currency,
                          date: _ymd(date),
                          autoArrive: autoArrive
                        ));
                      }),
                    ],
                  ),
                ),
              );
            },
          ));
}
