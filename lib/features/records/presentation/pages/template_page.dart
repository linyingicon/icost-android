import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/features/records/presentation/pages/combo_page.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 记账模板：常用一笔的快捷配置（分类 + 账户 + 金额）
class TemplatePage extends StatefulWidget {
  final AppController controller;
  const TemplatePage({super.key, required this.controller});

  @override
  State<TemplatePage> createState() => _TemplatePageState();
}

class _TemplatePageState extends State<TemplatePage> {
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

  @override
  Widget build(BuildContext context) {
    final store = c.store;
    if (store == null) return SizedBox.shrink();
    final tpls = store.state.templates;
    final symbol = symbolOf(store.baseCurrency());

    return IcosPage(
      title: '记账模板',
      subtitle: '共 ${tpls.length} 个模板',
      actions: [pageAction(icon: Icons.add, onTap: () => _add(store))],
      children: [
        card([
          optionRow(
            icon: Icons.graphic_eq,
            title: '组合记账',
            sub: '一次录入多笔关联账单，如「周末出游」',
            iconColor: pal.tint,
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => ComboPage(controller: c),
            )),
          ),
        ]),
        groupTitle('单个模板'),
        if (tpls.isEmpty)
          emptyState(
            icon: Icons.receipt_long_outlined,
            title: '还没有记账模板',
            text: '在账单详情中点击「模板」即可保存',
            pad: 26,
          )
        else
          card([
            for (final t in tpls)
              optionRow(
                iconChild: iconTile(
                  icon: '${t['icon'] ?? ''}',
                  fallback: '${store.category('${t['catId']}')?.name ?? ''}',
                  color: store.category('${t['catId']}')?.color ?? '#7C8DB5',
                  size: 30,
                  radius: 9,
                ),
                title: '${t['name'] ?? '模板'}',
                sub:
                    '${store.category('${t['catId']}')?.name ?? ''} · ${store.account('${t['accountId']}')?.displayName ?? '无账户'}',
                right: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(
                      '$symbol${fmtMoney(t['amount'] is num ? t['amount'] as num : 0)}',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: pal.label)),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () => _actions(store, t),
                    behavior: HitTestBehavior.opaque,
                    child: Container(
                      width: 22,
                      height: 22,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                          color: pal.bg,
                          borderRadius: BorderRadius.circular(11)),
                      child: Icon(Icons.close, size: 13, color: pal.secondary),
                    ),
                  ),
                ]),
                onTap: () => _use(t),
              ),
          ]),
      ],
    );
  }

  /// 套用模板：带着预填内容打开记账页，用户确认后才落账
  void _use(Map<String, dynamic> t) {
    Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => EditorPage(
        controller: c,
        defaultMonth: nowMonth(),
        preset: t,
      ),
    ));
  }

  void _actions(Store store, Map<String, dynamic> t) {
    showAppSheet<void>(
        context: context,
        builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
                    child: Row(children: [
                      Text('${t['name'] ?? '模板'}',
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              color: pal.label)),
                      const SizedBox(width: 8),
                      Text(
                          '${store.category('${t['catId']}')?.name ?? ''} · ${store.account('${t['accountId']}')?.displayName ?? '无账户'}',
                          style: TextStyle(fontSize: 11, color: pal.secondary)),
                    ]),
                  ),
                  pickRow(
                    icon: Icons.delete_outline,
                    iconColor: pal.red,
                    title: '删除模板',
                    titleColor: pal.red,
                    selected: false,
                    onTap: () async {
                      Navigator.pop(ctx);
                      store.removeTemplate('${t['id']}');
                      c.commit();
                    },
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ));
  }

  Future<void> _add(Store store) async {
    final nameCtl = TextEditingController();
    final amountCtl = TextEditingController();
    final cats = store.state.categories
        .where((x) =>
            x.type == 'expense' && (x.parentId == null || x.parentId!.isEmpty))
        .toList();
    final accounts = store.state.accounts.where((a) => !a.hidden).toList();
    var catId = cats.isEmpty ? '' : cats.first.id;
    var accountId = accounts.isEmpty ? '' : accounts.first.id;

    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AppDialog(
          title: Text(tr('新增模板'), style: TextStyle(fontSize: 16)),
          icon: Icons.dashboard_customize_rounded,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: nameCtl,
                  decoration: const InputDecoration(
                      hintText: '模板名，例如：早餐', isDense: true)),
              const SizedBox(height: 8),
              TextField(
                controller: amountCtl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                    hintText: '金额',
                    prefixText: symbolOf(store.baseCurrency()),
                    isDense: true),
              ),
              const SizedBox(height: 12),
              GestureDetector(
                onTap: () async {
                  final picked = await showCategoryPicker(context, store,
                      selected: catId.isEmpty ? null : catId);
                  if (picked != null) setSt(() => catId = picked);
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                      color: pal.surfaceAlt,
                      borderRadius: BorderRadius.circular(10)),
                  child: Row(
                    children: [
                      iconTile(
                        icon: store.category(catId)?.icon ?? '',
                        fallback: store.category(catId)?.name ?? '分',
                        color: store.category(catId)?.color ?? '#0A84FF',
                        size: 28,
                        radius: 8,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(store.category(catId)?.name ?? '请选择分类',
                            style: const TextStyle(fontSize: 13)),
                      ),
                      Icon(Icons.chevron_right, size: 16, color: pal.tertiary),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              formPickerRow(
                label: '账户',
                value: store.account(accountId)?.displayName ?? '请选择',
                onTap: () async {
                  final picked = await showAppPickerSheet(
                    ctx,
                    title: '选择账户',
                    options: [for (final a in accounts) (a.id, a.displayName)],
                    selected: accountId,
                  );
                  if (picked != null) setSt(() => accountId = picked);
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
                child: Text(tr('保存'))),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final amount = inputNumber(amountCtl.text.trim());
    final name = nameCtl.text.trim();
    if (amount <= 0 || catId.isEmpty || accountId.isEmpty) return;
    store.addTemplate({
      'id': 'tpl${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
      'name': name.isEmpty ? (store.category(catId)?.name ?? '模板') : name,
      'amount': amount,
      'currency': store.baseCurrency(),
      'type': 'expense',
      'catId': catId,
      'accountId': accountId,
      'note': name,
    });
    c.commit();
  }
}
