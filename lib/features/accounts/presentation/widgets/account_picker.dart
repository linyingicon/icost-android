import 'package:flutter/material.dart';

import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/account_name_text.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 统一账户选择弹层：品牌图标 + 名称 + 类型/还款提示 + 金额 + 选中态。
///
/// 返回值：选中账户 id；选择「不选择 / 不关联」返回空串；取消返回 null。
/// 各业务页只需传入账户列表与可选的副标题/金额回调，保证全 App 观感一致。
Future<String?> showAccountPicker(
  BuildContext context, {
  required String title,
  required List<Account> accounts,
  String? selectedId,
  bool allowNone = false,
  String noneLabel = '不选择账户',
  String? noneSub,
  IconData noneIcon = Icons.wallet_outlined,
  String? emptyText,
  String Function(Account a)? subtitle,
  String Function(Account a)? trailing,
  String? priorityId,
  // Reward+ 积分账户默认剔除：收支/收付款/到账/存入等场景只能走「改积分」。
  // 仅「转账」场景显式传 true 时放行（RC 可用转账记积分往来）。
  bool allowRc = false,
}) {
  // 兜底：Reward+ 积分账户（type='rc'）默认不作为记账 / 收付款 / 到账 / 存入
  // 目标，积分通常走「改积分」入口。仅转账（allowRc=true）时放行，用于
  // 记积分转入 / 转出的往来。这里统一兜底，防止调用方漏过滤而误记。
  final list = accounts.where((a) => allowRc || a.type != 'rc').toList()
    ..sort((a, b) {
      final pa = a.id == priorityId ? 0 : 1;
      final pb = b.id == priorityId ? 0 : 1;
      if (pa != pb) return pa - pb;
      // 用户自定义排序（accounts[].ord）优先，未设置的账户回退原规则
      final c = StoreAccounts.compareAccounts(a, b);
      return c;
    });

  final search = TextEditingController();
  String query = '';

  // 账户行在弹层生命周期内不变：副标题 / 余额 / 图标 widget 只算一次。
  // 否则搜索每次按键触发 setSheetState 整树重建时，会为每个账户重新跑
  // _dueHint（DateTime 计算）、fmtMoney、accountTypeIcon（构造 Image.asset），
  // 这是点开/搜索时卡顿的主要来源。
  final rows = list.map((a) {
    final sub = subtitle?.call(a) ?? _defaultSubtitle(a);
    final trail = trailing?.call(a);
    return _AccountRow(
      account: a,
      subtitle: sub,
      trailing: trail,
      leading: accountTypeIcon(a.type, a.icon, size: 42),
      // 搜索匹配用的小写串一次算好，避免过滤时反复 toLowerCase
      haystack:
          '${a.displayName.toLowerCase()} ${a.cardNo.toLowerCase()} ${accountTypeLabel(a.type).toLowerCase()} '
          '${sub.toLowerCase()}',
    );
  }).toList();

  return showAppSheet<String>(
      context: context,
      isScrollControlled: true,
      animationStyle: kFastSheetAnimation,
      builder: (ctx) => SafeArea(
            child: Padding(
              // 搜索框聚焦时系统键盘弹出：让弹层内容整体上移键盘高度，
              // 避免账户列表 / 搜索结果被键盘盖住（bottom sheet 默认不让位）。
              padding:
                  EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(ctx).height * 0.72),
                child: StatefulBuilder(
                  builder: (ctx, setSheetState) {
                    // 支持按名称 / 账户类型 / 副标题搜索，中文大小写无关。
                    // haystack 已在弹层打开前算好，这里只做字符串匹配。
                    final q = query.trim().toLowerCase();
                    final filtered = q.isEmpty
                        ? rows
                        : rows.where((r) => r.haystack.contains(q)).toList();
                    // 未搜索时按账户类型插入分组小标题；搜索结果保持紧凑。
                    String? lastGroup;
                    final widgets = <Widget>[];
                    for (final r in filtered) {
                      // 账户少时不再插分组标题，避免把末尾账户挤出可视区；
                      // 账户多（如 30+）时才用分组帮助快速定位。
                      if (q.isEmpty && list.length > 12) {
                        final label = accountTypeLabel(r.account.type);
                        if (label != lastGroup) {
                          widgets.add(pickerSectionLabel(label));
                          lastGroup = label;
                        }
                      }
                      widgets.add(AccountPickTile(
                        title: AccountNameText(
                          account: r.account,
                          style: pickerAccountNameStyle,
                        ),
                        subtitle: r.subtitle,
                        leading: r.leading,
                        trailing: r.trailing,
                        hidden: r.account.hidden,
                        selected: r.account.id == selectedId,
                        onTap: () => Navigator.pop(ctx, r.account.id),
                      ));
                    }

                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        pickerHeader(
                          title: title,
                          trailing:
                              '${q.isEmpty ? list.length : filtered.length} 个账户',
                        ),
                        // 搜索框：账户较多时按名称 / 类型 / 币种快速定位
                        if (list.isNotEmpty)
                          pickerSearchField(
                            controller: search,
                            onChanged: (v) => setSheetState(() => query = v),
                            hint: '搜索账户名称 / 类型 / 币种',
                            onClear: query.isEmpty
                                ? null
                                : () {
                                    search.clear();
                                    setSheetState(() => query = '');
                                  },
                          ),
                        Flexible(
                          child: ListView(
                            shrinkWrap: true,
                            padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
                            children: [
                              if (allowNone && q.isEmpty)
                                AccountPickTile(
                                  title: Text(noneLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: pickerAccountNameStyle),
                                  subtitle: noneSub,
                                  leading: Container(
                                    width: 42,
                                    height: 42,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                        color: pal.surfaceAlt,
                                        borderRadius:
                                            BorderRadius.circular(13)),
                                    child: Icon(noneIcon,
                                        size: 20, color: pal.secondary),
                                  ),
                                  selected: (selectedId ?? '').isEmpty,
                                  onTap: () => Navigator.pop(ctx, ''),
                                ),
                              if (q.isNotEmpty && filtered.isEmpty)
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(10, 18, 10, 20),
                                  child: Center(
                                    child: Text(tr('没有找到匹配的账户'),
                                        style: TextStyle(
                                            fontSize: 12.5,
                                            color: pal.secondary)),
                                  ),
                                ),
                              if (q.isEmpty &&
                                  list.isEmpty &&
                                  emptyText != null)
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(10, 10, 10, 20),
                                  child: Text(emptyText,
                                      style: TextStyle(
                                          fontSize: 12.5,
                                          height: 1.5,
                                          color: pal.secondary)),
                                ),
                              ...widgets,
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ));
}

/// 默认副标题：账户类型 + 主币种，信用卡再带还款倒计时。
/// 同名不同币种的账户（如中信银行国际储蓄卡 CNY/HKD）在列表里能直接区分。
String _defaultSubtitle(Account a) {
  final label = '${accountTypeLabel(a.type)} · ${currencyName(a.currency)}';
  if (a.type == 'credit') {
    final hint = creditDueHint(a.dueDay.toInt());
    return hint.isEmpty ? label : '$label · $hint';
  }
  return label;
}

/// 账户类型中文名（全 App 账户选择共用）
String accountTypeLabel(String type) {
  switch (type) {
    case 'credit':
    case 'huabei':
      return '信用卡';
    case 'recharge':
      return '充值账户';
    case 'invest':
    case 'investChart':
    case 'safe':
      return '理财账户';
    case 'rc':
      return '积分账户';
    case 'receivable':
      return '应收账户';
    case 'payable':
      return '应付账户';
    default:
      return '资金账户';
  }
}

/// 弹层内不变的账户行数据：副标题 / 余额 / 图标 / 搜索串只算一次。
class _AccountRow {
  final Account account;
  final String subtitle;
  final String? trailing;
  final Widget leading;
  final String haystack;

  const _AccountRow({
    required this.account,
    required this.subtitle,
    required this.trailing,
    required this.leading,
    required this.haystack,
  });
}

/// 选择器账户名的统一样式（与「不选择账户」行共用）。
final TextStyle pickerAccountNameStyle = TextStyle(
    fontSize: 14.5,
    fontWeight: FontWeight.w600,
    height: 1.25,
    color: pal.label);

/// 全 App 账户选择弹层共用的账户行：图标 + 名称/尾号 + 副标题/金额 + 圆形对勾。
/// 详情页原地改账户弹层与 [showAccountPicker] 共用此组件，保证视觉统一。
class AccountPickTile extends StatelessWidget {
  /// 名称区：银行卡用 [AccountNameText]，尾号单独排版保证不被省略。
  final Widget title;
  final String? subtitle;
  final Widget leading;
  final String? trailing;
  final bool hidden;
  final bool selected;
  final VoidCallback onTap;
  final bool showTopDivider;

  const AccountPickTile({
    required this.title,
    required this.leading,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.trailing,
    this.hidden = false,
    this.showTopDivider = false,
  });

  @override
  Widget build(BuildContext context) {
    // 行内容在弹层生命周期内不变：隔离重绘，搜索/键盘弹出时不连带重绘每行。
    return RepaintBoundary(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showTopDivider)
            Container(height: 0.5, color: pal.separator),
          Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          decoration: BoxDecoration(
            color: selected
                ? pal.tint.withValues(alpha: 0.10)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: selected
                  ? pal.tint.withValues(alpha: 0.32)
                  : Colors.transparent,
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(15),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 9, 12, 9),
                child: Row(
                  children: [
                    leading,
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(child: title),
                              if (hidden) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                      color: pal.surfaceAlt,
                                      borderRadius: BorderRadius.circular(5)),
                                  child: Text(tr('已隐藏'),
                                      style: TextStyle(
                                          fontSize: 9.5, color: pal.tertiary)),
                                ),
                              ],
                            ],
                          ),
                          // 类型/还款提示与金额同处第二行：名称独占一行宽度，
                          // 长银行名 + 尾号不再被右侧金额挤成省略号。
                          if ((subtitle != null && subtitle!.isNotEmpty) ||
                              (trailing != null && trailing!.isNotEmpty)) ...[
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                if (subtitle != null && subtitle!.isNotEmpty)
                                  Expanded(
                                    child: Text(subtitle!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 11.5,
                                            color: pal.secondary)),
                                  )
                                else
                                  const Spacer(),
                                if (trailing != null && trailing!.isNotEmpty) ...[
                                  const SizedBox(width: 8),
                                  ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 150),
                                    child: Text(trailing!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.right,
                                        style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: pal.secondary)),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (selected)
                      checkMark(size: 20)
                    else
                      Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: pal.separator, width: 1.6),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
          ),
        ],
      ),
    );
  }
}
