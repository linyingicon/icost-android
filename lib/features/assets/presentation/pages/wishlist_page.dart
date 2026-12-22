import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/assets/domain/entities/wishlist.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 愿望清单：想买的东西 + 目标金额 + 优先级 + 状态，可标记已购/放弃。
/// 作为存钱页「愿望清单」分段嵌入，不单独占一个页面。
/// 数据走 state.raw['wishlist']，随备份 / 云同步 / 导出走。
class WishlistPage extends StatefulWidget {
  final AppController controller;
  const WishlistPage({super.key, required this.controller});

  @override
  State<WishlistPage> createState() => _WishlistPageState();
}

class _WishlistPageState extends State<WishlistPage> {
  String _filter = 'want'; // want / bought / dropped / all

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

  void _refresh() => setState(() {});

  Store? get _store => widget.controller.store;

  void _toast(String msg) => showAppToast(context, msg);

  Future<void> _edit(WishItem? existing) async {
    final store = _store;
    if (store == null) return;
    final symbol = symbolOf(store.baseCurrency());
    final res = await showAppDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _WishEditor(existing: existing, symbol: symbol),
    );
    if (res == null || !mounted) return;
    final now = DateTime.now().toIso8601String();
    if (existing == null) {
      store.addWish({
        ...res,
        'id': 'w${DateTime.now().microsecondsSinceEpoch}',
        'status': 'want',
        'createdAt': now,
        'doneAt': '',
      });
    } else {
      store.updateWish(existing.id, res);
    }
    widget.controller.commit();
    _toast(existing == null ? '已加入愿望清单' : '已更新');
  }

  void _setStatus(WishItem w, String status) {
    final store = _store;
    if (store == null) return;
    if (status == 'bought') {
      _markBought(w);
      return;
    }
    store.setWishStatus(w.id, status);
    widget.controller.commit();
    _toast(status == 'want' ? '已移回想要' : '已放弃');
  }

  /// 标记已购：生成一笔支出账单（扣余额），选账户 + 金额，确认后关联回愿望。
  Future<void> _markBought(WishItem w) async {
    final store = _store;
    if (store == null || !mounted) return;
    // 可用于支出的账户：排除隐藏 / 不可选 / 净资产类（与存钱存入口径一致）
    final sources = store.state.accounts
        .where((a) =>
            !a.hidden &&
            a.selectable &&
            a.id != 'saving' &&
            a.type != 'rc' &&
            a.type != 'credit' &&
            a.type != 'payable' &&
            a.type != 'receivable')
        .toList();
    if (sources.isEmpty) {
      _toast('没有可用于支出的账户，请先在资产页添加');
      return;
    }
    final symbol = symbolOf(store.baseCurrency());
    // 若之前关联过账单，金额/账户预填上次的，避免重复输入
    var accId = w.boughtAccountId.isNotEmpty &&
            sources.any((a) => a.id == w.boughtAccountId)
        ? w.boughtAccountId
        : sources.first.id;
    final amountCtl = TextEditingController(
        text: '${w.boughtAmount > 0 ? w.boughtAmount : w.amount}');
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AppDialog(
          title: Text('买到「${w.title}」'),
          icon: Icons.shopping_bag_rounded,
          input: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('确认后将记一笔支出并扣减账户余额。'),
                  style: TextStyle(fontSize: 12, color: pal.secondary)),
              const SizedBox(height: 12),
              appNumberField(ctx,
                  label: '实付金额', ctl: amountCtl, onChanged: () => setSt(() {})),
              const SizedBox(height: 8),
              formPickerRow(
                label: '支出账户',
                value: sources
                        .where((a) => a.id == accId)
                        .map((a) => a.displayName)
                        .firstOrNull ??
                    sources.first.displayName,
                onTap: () async {
                  final picked = await showAppPickerSheet(
                    ctx,
                    title: '选择支出账户',
                    options: [for (final a in sources) (a.id, a.displayName)],
                    selected: accId,
                  );
                  if (picked != null) setSt(() => accId = picked);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('取消'))),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr('确认记账'))),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) {
      amountCtl.dispose();
      return;
    }
    final amount = num.tryParse(amountCtl.text) ?? 0;
    amountCtl.dispose();
    if (amount <= 0) {
      _toast('请输入有效金额');
      return;
    }
    final rec = store.markWishBoughtWithRecord(
      wishId: w.id,
      accountId: accId,
      amount: amount,
    );
    if (rec == null) return;
    widget.controller.commit();
    _toast('已记账 $symbol${fmtMoney(amount)}，愿望标记完成');
  }

  void _remove(WishItem w) {
    final store = _store;
    if (store == null) return;
    store.removeWish(w.id);
    widget.controller.commit();
    _toast('已删除');
  }

  @override
  Widget build(BuildContext context) {
    final store = _store;
    if (store == null) return const SizedBox.shrink();
    final symbol = symbolOf(store.baseCurrency());
    final all = store.sortedWishes();
    final sum = summarizeWishes(all);
    final shown =
        _filter == 'all' ? all : all.where((w) => w.status == _filter).toList();
    // 可支出账户余额之和，用于「可负担度」提示（与标记已购的账户口径一致）
    final available = store.state.accounts
        .where((a) =>
            !a.hidden &&
            a.selectable &&
            a.id != 'saving' &&
            a.type != 'rc' &&
            a.type != 'credit' &&
            a.type != 'payable' &&
            a.type != 'receivable')
        // 冻结押金（八达通 / 交通卡）不能当现金花，从可支出余额中扣除；
        // 押金仍计入总资产，只是不能用于「可买 / 还差」判断。
        .fold<num>(0, (s, a) => s + a.balance - a.deposit);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _hero(sum, symbol),
        const SizedBox(height: 10),
        _affordabilityBar(available.toDouble(), symbol),
        const SizedBox(height: 12),
        // 状态筛选 + 新建
        Row(
          children: [
            icosSegmented(
              [
                ('want', '想要'),
                ('bought', '已购'),
                ('dropped', '放弃'),
                ('all', '全部'),
              ],
              _filter,
              (v) => setState(() => _filter = v),
            ),
            const Spacer(),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _edit(null),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                decoration: BoxDecoration(
                  color: pal.tint.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add, size: 16, color: pal.tint),
                    const SizedBox(width: 4),
                    Text(tr('新建'),
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: pal.tint)),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (shown.isEmpty)
          emptyState(
            icon: Icons.card_giftcard_outlined,
            title: _filter == 'want' ? '还没有愿望' : '这里还没有内容',
            text: _filter == 'want' ? '点右上角「新建」添加想买的东西' : null,
          )
        else
          card([
            for (var i = 0; i < shown.length; i++) ...[
              if (i > 0) Divider(height: 0.5, color: pal.separator),
              _wishRow(shown[i], symbol, available.toDouble()),
            ],
          ]),
        const SizedBox(height: 10),
        fieldHint('标记「已购」会记支出并扣余额，与账单自动关联；清单随备份同步保存。'),
        const SizedBox(height: 72),
      ],
    );
  }

  Widget _hero(WishSummary sum, String symbol) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [pal.tint, pal.tintDeep],
        ),
        borderRadius: BorderRadius.circular(kRadiusCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.card_giftcard, color: Colors.white, size: 18),
              const SizedBox(width: 6),
              Text(tr('愿望总目标'),
                  style: TextStyle(
                      fontSize: 12.5,
                      color: Colors.white.withValues(alpha: 0.9))),
            ],
          ),
          const SizedBox(height: 6),
          Text('$symbol${fmtMoney(sum.total)}',
              style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  color: Colors.white)),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: sum.progress.clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: Colors.white.withValues(alpha: 0.25),
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text('已实现 ${(sum.progress * 100).round()}%',
                  style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withValues(alpha: 0.92))),
              const Spacer(),
              Text('待实现 $symbol${fmtMoney(sum.wantAmount)}',
                  style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withValues(alpha: 0.92))),
            ],
          ),
        ],
      ),
    );
  }

  /// 可用余额条：把资产侧的「可支出余额」带到愿望清单，消除割裂感。
  Widget _affordabilityBar(double available, String symbol) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: BorderRadius.circular(kRadiusCard),
      ),
      child: Row(
        children: [
          Icon(Icons.account_balance_wallet_outlined,
              size: 17, color: pal.tint),
          const SizedBox(width: 8),
          Text(tr('可用余额'),
              style: TextStyle(fontSize: 12.5, color: pal.secondary)),
          const Spacer(),
          Text('$symbol${fmtMoney(available)}',
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w700, color: pal.label)),
        ],
      ),
    );
  }

  /// 单个愿望的可负担度：够买显示绿色「可买」，否则显示「还差 ¥X」。
  Widget _affordChip(num amount, double available, String symbol) {
    final enough = available >= amount;
    final gap = amount - available;
    final color = enough ? pal.posGreen : pal.orange;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(enough ? '可买' : '还差 $symbol${fmtMoney(gap)}',
          style: TextStyle(fontSize: 9.5, color: color)),
    );
  }

  Widget _wishRow(WishItem w, String symbol, [double available = 0]) {
    final pr = _priorityLabel(w.priority);
    final prColor = _priorityColor(w.priority);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: w.isBought
                  ? pal.posGreen.withValues(alpha: 0.14)
                  : w.isDropped
                      ? pal.surfaceAlt
                      : pal.tint.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              w.isBought
                  ? Icons.check_circle_outline
                  : w.isDropped
                      ? Icons.remove_circle_outline
                      : Icons.card_giftcard_outlined,
              size: 20,
              color: w.isBought
                  ? pal.posGreen
                  : w.isDropped
                      ? pal.tertiary
                      : pal.tint,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(w.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: w.isDropped ? pal.tertiary : pal.label)),
                    ),
                    if (w.isWant) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: prColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(pr,
                            style: TextStyle(fontSize: 9.5, color: prColor)),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text('$symbol${fmtMoney(w.amount)}',
                        style: TextStyle(fontSize: 12, color: pal.secondary)),
                    if (w.isWant && available > 0 && w.amount > 0) ...[
                      const SizedBox(width: 8),
                      _affordChip(w.amount, available, symbol),
                    ],
                    if (w.note.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(w.note,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                TextStyle(fontSize: 10.5, color: pal.tertiary)),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          PopupMenuButton<String>(
            color: pal.surface,
            onSelected: (v) {
              if (v == 'edit') {
                _edit(w);
              } else if (v == 'bought') {
                _setStatus(w, 'bought');
              } else if (v == 'want') {
                _setStatus(w, 'want');
              } else if (v == 'dropped') {
                _setStatus(w, 'dropped');
              } else if (v == 'delete') {
                _remove(w);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'edit', child: Text(tr('编辑'))),
              if (!w.isBought)
                PopupMenuItem(value: 'bought', child: Text(tr('标记已购'))),
              if (!w.isWant)
                PopupMenuItem(value: 'want', child: Text(tr('移回想要'))),
              if (!w.isDropped)
                PopupMenuItem(value: 'dropped', child: Text(tr('标记放弃'))),
              PopupMenuItem(value: 'delete', child: Text(tr('删除'))),
            ],
          ),
        ],
      ),
    );
  }

  String _priorityLabel(String p) =>
      p == 'high' ? '高' : (p == 'low' ? '低' : '中');

  Color _priorityColor(String p) =>
      p == 'high' ? pal.red : (p == 'low' ? pal.tertiary : pal.orange);
}

/// 新增 / 编辑愿望弹窗
class _WishEditor extends StatefulWidget {
  final WishItem? existing;
  final String symbol;
  const _WishEditor({this.existing, required this.symbol});

  @override
  State<_WishEditor> createState() => _WishEditorState();
}

class _WishEditorState extends State<_WishEditor> {
  late TextEditingController _title;
  late TextEditingController _note;
  late TextEditingController _amount;
  String _priority = 'mid';

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _title = TextEditingController(text: e?.title ?? '');
    _note = TextEditingController(text: e?.note ?? '');
    _amount = TextEditingController(
        text: e != null && e.amount > 0 ? '${e.amount}' : '');
    _priority = e?.priority ?? 'mid';
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    Navigator.pop(context, <String, dynamic>{
      'title': title,
      'note': _note.text.trim(),
      'amount': inputNumber(_amount.text.trim()),
      'priority': _priority,
    });
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: Text(widget.existing == null ? '新建愿望' : '编辑愿望'),
      icon: Icons.card_giftcard_rounded,
      input: true,
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _title,
                decoration: const InputDecoration(
                    labelText: '想买什么', hintText: '例如：一台新相机'),
              ),
              TextField(
                controller: _note,
                decoration: const InputDecoration(labelText: '备注（可选）'),
              ),
              TextField(
                controller: _amount,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                    labelText: '目标金额（可选）', prefixText: widget.symbol),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text(tr('优先级'),
                      style: TextStyle(fontSize: 14, color: pal.label)),
                  const Spacer(),
                  icosSegmented(
                    [
                      ('low', '低'),
                      ('mid', '中'),
                      ('high', '高'),
                    ],
                    _priority,
                    (v) => setState(() => _priority = v),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: Text(tr('取消'))),
        TextButton(onPressed: _save, child: Text(tr('保存'))),
      ],
    );
  }
}
