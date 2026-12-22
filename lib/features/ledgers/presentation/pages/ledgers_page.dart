import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 账本管理（对齐 Web openLedgerSheet(manage:true)）：
/// 多账本开关 + 账本列表卡 + 底部「关闭 / 新建账本」
class LedgersPage extends StatefulWidget {
  final AppController controller;
  const LedgersPage({super.key, required this.controller});

  @override
  State<LedgersPage> createState() => _LedgersPageState();
}

class _LedgersPageState extends State<LedgersPage> {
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

  static const _glyphs = [
    Icons.menu_book_outlined,
    Icons.flight_takeoff,
    Icons.work_outline,
    Icons.home_outlined
  ];

  @override
  Widget build(BuildContext context) {
    final store = c.store;
    if (store == null) return SizedBox.shrink();
    final state = store.state;
    final ledgers = state.ledgers;
    final current = state.ledger;
    final multiOn = state.settings.ledgerEnabled;

    return IcosPage(
      title: '账本管理',
      children: [
        card([
          optionRow(
            icon: Icons.sync,
            iconColor: pal.tint,
            title: '多账本切换',
            sub: '关闭后底部只保留当前账本',
            onTap: () {
              state.settings.raw['ledgerEnabled'] = !multiOn;
              c.commit();
              _toast(!multiOn ? '已开启多账本' : '已关闭多账本');
            },
            right: icosSwitch(multiOn, (v) {
              state.settings.raw['ledgerEnabled'] = v;
              c.commit();
              _toast(v ? '已开启多账本' : '已关闭多账本');
            }),
          ),
          for (final l in ledgers)
            optionRow(
              icon: _glyphs[l.name.hashCode.abs() % _glyphs.length],
              iconColor: pal.tint,
              title: l.name,
              sub: '${store.ledgerCount(l.name)} 笔记录'
                  '${l.name == current ? ' · 当前账本' : ''}'
                  '${l.closed == true ? ' · 已封账' : ''}',
              onTap: () {
                if (l.name == current) return;
                store.setLedger(l.name);
                c.commit();
                _toast('已切换到「${l.name}」');
              },
              right: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _actions(store, l, l.name == current),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 6, left: 4),
                      child:
                          Icon(Icons.more_horiz, size: 18, color: pal.tertiary),
                    ),
                  ),
                  if (l.name == current)
                    Icon(Icons.check_circle, size: 18, color: pal.tint),
                ],
              ),
            ),
        ]),
      ],
      footer: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () => Navigator.of(context).maybePop(),
              child: Container(
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: pal.surfaceAlt,
                    borderRadius: BorderRadius.circular(14)),
                child: Text(tr('关闭'),
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: pal.label)),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: primaryButton('新建账本', () => _add(store))),
        ],
      ),
    );
  }

  void _toast(String text) {
    if (!mounted) return;
    showAppToast(context, text);
  }

  void _actions(Store store, Ledger l, bool isCurrent) {
    showAppSheet<void>(
        context: context,
        builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                    child: Row(
                      children: [
                        Text(l.name,
                            style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                color: pal.label)),
                        const SizedBox(width: 6),
                        if (isCurrent)
                          Text(tr('当前账本'),
                              style: TextStyle(fontSize: 11, color: pal.tint)),
                      ],
                    ),
                  ),
                  optionRow(
                    icon: Icons.edit_outlined,
                    title: '重命名',
                    onTap: () async {
                      Navigator.pop(ctx);
                      final v = await askText(context, '重命名账本', l.name,
                          maxLength: 12);
                      if (v == null || v.trim().isEmpty) return;
                      store.renameLedger(l.id, v.trim());
                      c.commit();
                      _toast('账本已重命名');
                    },
                  ),
                  optionRow(
                    icon:
                        l.closed == true ? Icons.lock_open : Icons.lock_outline,
                    title: l.closed == true ? '解封账本' : '封账（设为只读）',
                    sub: l.closed == true
                        ? '解封后可以继续记账'
                        : '封账后该账本账单不可新增或修改，切过去仍可查看',
                    onTap: () {
                      Navigator.pop(ctx);
                      final ok = store.setLedgerClosed(l.id, l.closed != true);
                      c.commit();
                      _toast(ok
                          ? (l.closed == true
                              ? '已解封：${l.name}'
                              : '已封账：${l.name}')
                          : '至少保留一个未封账的账本');
                    },
                  ),
                  optionRow(
                    icon: Icons.delete_outline,
                    iconColor: pal.red,
                    title: '删除账本',
                    sub: '账单将迁移至其他账本',
                    onTap: () async {
                      Navigator.pop(ctx);
                      final ok = await askConfirm(context, '删除「${l.name}」？',
                          '该账本中的 ${store.ledgerCount(l.name)} 笔账单将迁移至其他账本，账单数据不会删除。',
                          okText: '删除');
                      if (ok != true) return;
                      final done = store.deleteLedger(l.id);
                      c.commit();
                      if (!done) _toast('至少要保留一个账本');
                    },
                  ),
                  const SizedBox(height: 10),
                ],
              ),
            ));
  }

  Future<void> _add(Store store) async {
    final v =
        await askText(context, '新建账本', '', hint: '例如：旅行账本', maxLength: 12);
    if (v == null || v.trim().isEmpty) return;
    final l = store.addLedger(v);
    if (l == null) {
      _toast('账本已存在或名称为空');
      return;
    }
    // 对齐 Web createLedger：建完不自动切换，继续使用当前账本
    c.commit();
    _toast('已新建「${l.name}」，当前仍使用原账本');
  }
}
