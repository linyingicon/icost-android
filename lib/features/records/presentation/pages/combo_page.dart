import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 组合记账：一次录入多笔关联账单（如「周末出游」含餐饮 + 交通 + 门票）。
///
/// 数据结构沿用 state.combos：{id, name, items:[{type, amount, currency, catId, accountId, note}]}
class ComboPage extends StatefulWidget {
  final AppController controller;
  const ComboPage({super.key, required this.controller});

  @override
  State<ComboPage> createState() => _ComboPageState();
}

class _ComboPageState extends State<ComboPage> {
  AppController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_refresh);
  }

  @override
  void dispose() {
    c.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() => setState(() {});

  void _toast(String msg) {
    if (!mounted) return;
    showAppToast(context, msg);
  }

  @override
  Widget build(BuildContext context) {
    final store = c.store;
    if (store == null) return Scaffold(body: SizedBox.shrink());
    final combos = store.state.combos;

    return IcosPage(
      title: '组合记账',
      subtitle: '共 ${combos.length} 个组合 · 一次记多笔',
      actions: [
        IconButton(
          icon: Icon(Icons.add, color: pal.tint),
          tooltip: '新建组合',
          onPressed: () => _edit(null),
        ),
      ],
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            tr('常一起发生的消费存成组合（如「出差一天」「聚餐 AA」），一键入账。'),
            style: TextStyle(fontSize: 12, color: pal.secondary, height: 1.5),
          ),
        ),
        if (combos.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 60),
            child: emptyState(
              icon: Icons.graphic_eq,
              title: '还没有组合',
              text: '点右上角 ＋ 新建',
            ),
          )
        else
          card([
            for (final combo in combos) _comboRow(store, combo),
          ]),
        const SizedBox(height: 20),
        fieldHint('套用会一次写入多笔账单，之后可单独修改或删除。'),
      ],
    );
  }

  Widget _comboRow(Store store, Map<String, dynamic> combo) {
    final items = (combo['items'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final total = items.fold<double>(0.0, (sum, it) {
      return sum +
          store.toBase(
            (it['amount'] is num
                ? it['amount'] as num
                : num.tryParse('${it['amount'] ?? 0}') ?? 0),
            '${it['currency'] ?? store.baseCurrency()}',
          );
    });
    final symbol = symbolOf(store.baseCurrency());
    return optionRow(
      icon: Icons.graphic_eq,
      title: '${combo['name'] ?? '未命名组合'}',
      sub: '${items.length} 笔 · 合计 $symbol${fmtMoney(total)}',
      onTap: () => _apply(combo),
      right: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 30,
            child: IconButton(
              icon: Icon(Icons.edit_outlined, size: 18, color: pal.secondary),
              onPressed: () => _edit(combo),
              padding: EdgeInsets.zero,
            ),
          ),
        ],
      ),
    );
  }

  /// 套用组合：批量入账。
  Future<void> _apply(Map<String, dynamic> combo) async {
    final store = c.store;
    if (store == null) return;
    final items = (combo['items'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    if (items.isEmpty) {
      _toast('这个组合还没有账单项');
      return;
    }
    final total = items.fold<double>(0.0, (sum, it) {
      return sum +
          store.toBase(
            num.tryParse('${it['amount'] ?? 0}') ?? 0,
            '${it['currency'] ?? store.baseCurrency()}',
          );
    });
    final ok = await appConfirm(
      context,
      '套用组合',
      '将一次性记入 ${items.length} 笔账单，合计 ${symbolOf(store.baseCurrency())}${fmtMoney(total)}。确定吗？',
      okText: '记入',
      danger: false,
    );
    if (ok != true) return;

    final now = DateTime.now();
    String p(int v) => v.toString().padLeft(2, '0');
    final date =
        '${now.year}-${p(now.month)}-${p(now.day)}T${p(now.hour)}:${p(now.minute)}';
    int n = 0;
    for (final it in items) {
      final amount = num.tryParse('${it['amount'] ?? 0}') ?? 0;
      if (amount <= 0) continue;
      var catId = '${it['catId'] ?? ''}';
      if (store.category(catId) == null) catId = 'other';
      var accId = '${it['accountId'] ?? ''}';
      if (store.account(accId) == null) {
        accId = store.state.accounts.isNotEmpty
            ? store.state.accounts.first.id
            : '';
      }
      if (accId.isEmpty) continue;
      store.addRecord({
        'type': '${it['type'] ?? 'expense'}',
        'amount': amount,
        'currency': '${it['currency'] ?? store.baseCurrency()}',
        'catId': catId,
        'accountId': accId,
        'note': '${it['note'] ?? combo['name'] ?? '组合记账'}',
        'date': date,
      });
      n++;
    }
    c.commit();
    _toast('已记入 $n 笔账单');
  }

  /// 新建 / 编辑组合。
  Future<void> _edit(Map<String, dynamic>? combo) async {
    final store = c.store;
    if (store == null) return;
    final isEdit = combo != null;
    final nameCtl = TextEditingController(text: '${combo?['name'] ?? ''}');
    final items = <Map<String, dynamic>>[
      if (combo != null)
        ...(combo['items'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(
              (e) => Map<String, dynamic>.from(e),
            )
      else
        {
          'type': 'expense',
          'amount': '',
          'currency': store.baseCurrency(),
          'catId': store.state.categories.isNotEmpty
              ? store.state.categories.first.id
              : 'food',
          'accountId': store.state.accounts.isNotEmpty
              ? store.state.accounts.first.id
              : '',
          'note': '',
        },
    ];

    final saved = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AppDialog(
          title: Text(isEdit ? '编辑组合' : '新建组合',
              style: const TextStyle(fontSize: 16)),
          icon: Icons.account_tree_rounded,
          content: SizedBox(
            width: double.maxFinite,
            height: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: nameCtl,
                    decoration: appInputDecoration(hintText: '组合名，如：周末出游'),
                  ),
                  const SizedBox(height: 14),
                  Text(tr('账单项'),
                      style: TextStyle(fontSize: 13, color: pal.secondary)),
                  const SizedBox(height: 6),
                  for (int i = 0; i < items.length; i++) ...[
                    _itemCard(store, items[i], i, () {
                      setDlg(() => items.removeAt(i));
                    }),
                    const SizedBox(height: 8),
                  ],
                  TextButton.icon(
                    onPressed: () {
                      setDlg(() => items.add({
                            'type': 'expense',
                            'amount': '',
                            'currency': store.baseCurrency(),
                            'catId': store.state.categories.isNotEmpty
                                ? store.state.categories.first.id
                                : 'food',
                            'accountId': store.state.accounts.isNotEmpty
                                ? store.state.accounts.first.id
                                : '',
                            'note': '',
                          }));
                    },
                    icon: Icon(Icons.add, size: 16, color: pal.tint),
                    label: Text(tr('添加一笔'), style: TextStyle(color: pal.tint)),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('取消')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('保存')),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;

    final valid = items
        .where((it) => (num.tryParse('${it['amount'] ?? 0}') ?? 0) > 0)
        .toList();
    if (valid.isEmpty) {
      _toast('至少填写一笔有效金额');
      return;
    }
    final name = nameCtl.text.trim().isEmpty ? '未命名组合' : nameCtl.text.trim();
    if (isEdit) {
      combo['name'] = name;
      combo['items'] = valid;
    } else {
      c.store!.state.raw['combos'] = [
        ...c.store!.state.raw['combos'] ?? const [],
        {'id': _uid(), 'name': name, 'items': valid},
      ];
    }
    c.commit();
    _toast(isEdit ? '组合已更新' : '组合已创建');
  }

  Widget _itemCard(
    Store store,
    Map<String, dynamic> it,
    int index,
    VoidCallback onDelete,
  ) {
    final cats = store.state.categories
        .where((c) => c.type == '${it['type'] ?? 'expense'}')
        .toList();
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: BoxDecoration(
        color: pal.bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Text('第 ${index + 1} 笔',
                  style: TextStyle(fontSize: 12, color: pal.secondary)),
              const Spacer(),
              IconButton(
                icon: Icon(Icons.delete_outline, size: 16, color: pal.red),
                onPressed: onDelete,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: TextField(
                  controller:
                      TextEditingController(text: '${it['amount'] ?? ''}'),
                  keyboardType: TextInputType.numberWithOptions(decimal: true),
                  decoration: appInputDecoration(hintText: '金额'),
                  onChanged: (v) => it['amount'] = v,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: DropdownButton<String>(
                  value: '${it['catId']}',
                  isExpanded: true,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final cat in cats)
                      DropdownMenuItem<String>(
                        value: cat.id,
                        child: Text(cat.name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12)),
                      ),
                  ],
                  onChanged: (v) => it['catId'] = v,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            controller: TextEditingController(text: '${it['note'] ?? ''}'),
            decoration: appInputDecoration(hintText: '备注（选填）'),
            onChanged: (v) => it['note'] = v,
          ),
        ],
      ),
    );
  }

  String _uid() =>
      'combo_${DateTime.now().microsecondsSinceEpoch.toStringAsFixed(0)}';
}
