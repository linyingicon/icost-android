import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/common.dart';

/// 账户排序：上下拖动调整自定义顺序，保存后写入 `accounts[].ord`。
/// 记账选择器等列表按该顺序展示，未参与排序的账户回退「类型 → 名称」。
class AccountOrderPage extends StatefulWidget {
  const AccountOrderPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<AccountOrderPage> createState() => _AccountOrderPageState();
}

class _AccountOrderPageState extends State<AccountOrderPage> {
  late List<Account> _items;

  Store get store => widget.controller.store!;

  @override
  void initState() {
    super.initState();
    // 有自定义顺序的在前（按 ord），其余保持当前展示顺序
    final all = List<Account>.of(store.state.accounts);
    all.sort(StoreAccounts.compareAccounts);
    _items = all;
  }

  void _save() {
    store.reorderAccounts([for (final a in _items) a.id]);
    widget.controller.commit();
    if (mounted) Navigator.pop(context);
    if (mounted) showAppToast(context, '账户排序已保存');
  }

  @override
  Widget build(BuildContext context) {
    return IcosPage(
      title: '账户排序',
      actions: [
        TextButton(onPressed: _save, child: const Text('保存')),
      ],
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
          child: Text(
            '拖动调整顺序，保存后记账选账户、资产列表都按此顺序展示。',
            style: TextStyle(fontSize: 12, color: pal.tertiary),
          ),
        ),
        card([
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: _items.length,
            onReorder: (oldIndex, newIndex) {
              setState(() {
                if (newIndex > oldIndex) newIndex--;
                final item = _items.removeAt(oldIndex);
                _items.insert(newIndex, item);
              });
            },
            itemBuilder: (_, i) {
              final a = _items[i];
              return ListTile(
                key: ValueKey(a.id),
                dense: true,
                leading: Icon(Icons.drag_handle, color: pal.tertiary),
                title: Text(a.displayName,
                    style: TextStyle(fontSize: 14, color: pal.label)),
                subtitle: a.hidden
                    ? Text('已隐藏',
                        style: TextStyle(fontSize: 11, color: pal.tertiary))
                    : null,
                trailing: Icon(Icons.unfold_more, color: pal.chevron),
              );
            },
          ),
        ]),
        const SizedBox(height: 24),
      ],
    );
  }
}
