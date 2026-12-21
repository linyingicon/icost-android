import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/records/presentation/pages/category_bills_page.dart';
import 'package:youshu_app/features/categories/presentation/pages/category_edit_page.dart';
import 'package:youshu_app/features/categories/presentation/pages/category_move_page.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 分类管理：对齐 Web 版——支出/收入切换 + 彩色图标 + 本月金额 + 可展开子分类网格
class CategoriesPage extends StatefulWidget {
  final AppController controller;
  const CategoriesPage({super.key, required this.controller});

  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  AppController get c => widget.controller;
  String _type = 'expense';
  final Set<String> _expanded = {};

  /// Web CAT_COLORS（与分类编辑页一致）
  static const _colors = [
    '#FF3B30',
    '#FF6B5E',
    '#FF9500',
    '#FFCC00',
    '#34C759',
    '#00C7BE',
    '#0A84FF',
    '#5856D6',
    '#AF52DE',
    '#FF2D55',
    '#8E8E93',
    '#7C8DB5',
  ];

  @override
  void initState() {
    super.initState();
    c.addListener(_refresh);
    // 有子分类的一级分类默认展开（对齐 Web ensureExpanded）
    _expandWithKids();
  }

  @override
  void dispose() {
    c.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() => setState(() {});
  void _expandWithKids() {
    final store = c.store;
    if (store == null) return;
    for (final cat in store.state.categories) {
      if (cat.type == _type &&
          (cat.parentId == null || cat.parentId!.isEmpty)) {
        if (store.state.categories.any((k) => k.parentId == cat.id))
          _expanded.add(cat.id);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = c.store;
    if (store == null) return SizedBox.shrink();
    final cats = store.state.categories;
    final roots = cats
        .where((x) =>
            (x.parentId == null || x.parentId!.isEmpty) && x.type == _type)
        .toList();
    final symbol = symbolOf(store.baseCurrency());

    return IcosPage(
      title: '分类管理',
      actions: [
        pageAction(icon: Icons.add, onTap: () => _create(parent: null))
      ],
      center: icosSegmented(
        const [('expense', '支出'), ('income', '收入')],
        _type,
        (t) => setState(() {
          _type = t;
          _expanded.clear();
          _expandWithKids();
        }),
      ),
      children: [
        Container(
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(14)),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < roots.length; i++) ...[
                if (i > 0)
                  Padding(
                      padding: const EdgeInsets.only(left: 16),
                      child: Container(height: 0.5, color: pal.separator)),
                _rootRow(store, roots[i], symbol, cats),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 12, 6, 0),
          child: Text(tr('删除一级分类会连同子类一起删，相关账单自动挂到「其他」。'),
              style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6)),
        ),
      ],
    );
  }

  Widget _rootRow(
      Store store, Category cat, String symbol, List<Category> allCats) {
    final kids = allCats.where((k) => k.parentId == cat.id).toList();
    final amount = store.catMonthSpend(cat.id, nowMonth());
    final open = _expanded.contains(cat.id);
    final sub = amount > 0
        ? '本月 ${cat.type == 'income' ? '+' : ''}$symbol${fmtMoney(amount)}'
        : '本月还没有记录';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          onTap: () => setState(() {
            if (open)
              _expanded.remove(cat.id);
            else
              _expanded.add(cat.id);
          }),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Row(
              children: [
                // 对齐 Web：点图标 = 展开/收缩（与整行一致），有无二级分类都一样；
                // 无二级分类时展开会出现「添加」按钮，让用户就地添加子分类
                GestureDetector(
                  key: ValueKey('cat-icon-${cat.id}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() {
                    if (open)
                      _expanded.remove(cat.id);
                    else
                      _expanded.add(cat.id);
                  }),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      iconTile(
                          icon: cat.icon,
                          fallback: cat.name,
                          color: cat.color,
                          size: 38,
                          radius: 11),
                      // 有二级分类时右下角显示「...」角标（对齐 Web .arc-bite）
                      if (kids.isNotEmpty)
                        Positioned(
                          right: -2,
                          bottom: -2,
                          child: Container(
                            width: 13,
                            height: 13,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: hexColor(cat.color),
                              shape: BoxShape.circle,
                              border:
                                  Border.all(color: pal.surface, width: 1.5),
                            ),
                            child: const Icon(Icons.more_horiz,
                                size: 9, color: Colors.white),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(cat.name,
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              color: pal.label)),
                      const SizedBox(height: 2),
                      Text(sub,
                          style: TextStyle(fontSize: 11, color: pal.secondary)),
                    ],
                  ),
                ),
                GestureDetector(
                  key: ValueKey('cat-more-${cat.id}'),
                  onTap: () => _openMore(store, cat, kids),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child:
                        Icon(Icons.more_horiz, size: 18, color: pal.secondary),
                  ),
                ),
              ],
            ),
          ),
        ),
        // 展开区：对齐 Web buildSub——即使没有二级分类也显示「添加」按钮，
        // 点一级图标展开后即可就地添加子分类
        if (open) Container(height: 0.5, color: pal.separator),
        if (open)
          Padding(
            key: ValueKey('cat-sub-${cat.id}'),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: LayoutBuilder(
              builder: (ctx, cons) {
                final cell = (cons.maxWidth - 6 * 4) / 5;
                return Wrap(
                  spacing: 6,
                  runSpacing: 10,
                  children: [
                    for (final kid in kids)
                      SizedBox(
                        width: cell,
                        child: GestureDetector(
                          onTap: () => _edit(kid),
                          child: Column(
                            children: [
                              // 二级分类：去掉右下角的「...」角标（用户要求），
                              // 二级的升级/排序等操作仍可在编辑页完成
                              iconTile(
                                icon: kid.icon,
                                fallback: kid.name,
                                color:
                                    kid.color.isEmpty ? '#7C8DB5' : kid.color,
                                size: 38,
                                radius: 11,
                                glyphScale: 0.56,
                              ),
                              const SizedBox(height: 5),
                              Text(kid.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 10.5, color: pal.label)),
                            ],
                          ),
                        ),
                      ),
                    SizedBox(
                      width: cell,
                      child: GestureDetector(
                        onTap: () => _create(parent: cat),
                        child: Column(
                          children: [
                            dashedTile(
                              size: 38,
                              radius: 11,
                              child: Icon(Icons.add,
                                  size: 18, color: pal.secondary),
                            ),
                            const SizedBox(height: 5),
                            Text(tr('添加'),
                                style: TextStyle(
                                    fontSize: 10.5, color: pal.secondary)),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }

  void _openMore(Store store, Category cat, List<Category> kids) {
    final isSub = cat.parentId != null && cat.parentId!.isNotEmpty;
    showOptionDialog<void>(
        context: context,
        bare: true,
        builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 对齐 Web openCatMore：修改 / 排序 / 查看账单 / 迁移数据 /
                  // 降级为二级分类（一级）或升级为一级分类（二级）/ 批量修改颜色 / 删除分类
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      children: [
                        SheetOptionCard(
                            title: '修改',
                            fullWidth: true,
                            solid: true,
                            onTap: () {
                              Navigator.pop(ctx);
                              _edit(cat);
                            }),
                        const SizedBox(height: 6),
                        SheetOptionCard(
                            title: '排序',
                            fullWidth: true,
                            solid: true,
                            onTap: () {
                              Navigator.pop(ctx);
                              _sort(store, cat);
                            }),
                        const SizedBox(height: 6),
                        SheetOptionCard(
                            title: '查看账单',
                            fullWidth: true,
                            solid: true,
                            onTap: () {
                              Navigator.pop(ctx);
                              _viewBills(store, cat);
                            }),
                        const SizedBox(height: 6),
                        SheetOptionCard(
                            title: '迁移数据',
                            fullWidth: true,
                            solid: true,
                            onTap: () {
                              Navigator.pop(ctx);
                              _migrate(store, cat);
                            }),
                        const SizedBox(height: 6),
                        if (!isSub)
                          SheetOptionCard(
                              title: '降级为二级分类',
                              fullWidth: true,
                              solid: true,
                              onTap: () {
                                Navigator.pop(ctx);
                                _demote(store, cat);
                              })
                        else
                          SheetOptionCard(
                              title: '升级为一级分类',
                              fullWidth: true,
                              solid: true,
                              onTap: () {
                                Navigator.pop(ctx);
                                store.promoteCategory(cat.id);
                                c.commit();
                                if (mounted) setState(() {});
                              }),
                        const SizedBox(height: 6),
                        SheetOptionCard(
                            title: '批量修改颜色',
                            fullWidth: true,
                            solid: true,
                            onTap: () {
                              Navigator.pop(ctx);
                              _batchColor(store, cat);
                            }),
                        const SizedBox(height: 6),
                        SheetOptionCard(
                            title: '删除分类',
                            danger: true,
                            fullWidth: true,
                            solid: true,
                            onTap: () {
                              Navigator.pop(ctx);
                              _delete(store, cat);
                            }),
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
  }

  /// 排序：同级同类内上下移动（对齐 Web openSortPage 的上下箭头）
  void _sort(Store store, Category cat) {
    // 拖拽排序：按住整行上下拖动即可换位，松手即保存（不再用上下箭头）
    final sibs = store.state.categories
        .where((x) =>
            x.type == cat.type && (x.parentId ?? '') == (cat.parentId ?? ''))
        .toList();
    showAppSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
                    child: Text(tr('调整分类顺序'),
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w700)),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: Text(tr('长按拖动，排在最前的显示在最上面'),
                        style: TextStyle(fontSize: 11.5, color: pal.secondary)),
                  ),
                  ReorderableListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: sibs.length,
                    buildDefaultDragHandles: false,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    onReorder: (oldIndex, newIndex) {
                      // Flutter 约定：向下拖时 newIndex 会 +1，需减回
                      var target = newIndex;
                      if (oldIndex < target) target -= 1;
                      if (target == oldIndex) return;
                      if (store.reorderCategoryTo(sibs[oldIndex].id, target)) {
                        c.commit();
                      }
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    itemBuilder: (_, i) {
                      final s = sibs[i];
                      return _dragSortRow(ctx, s, i);
                    },
                  ),
                  const SizedBox(height: 14),
                ],
              ),
            ));
  }

  Widget _dragSortRow(BuildContext ctx, Category s, int index) =>
      ReorderableDelayedDragStartListener(
        key: ValueKey('sort-${s.id}'),
        index: index,
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: pal.surfaceAlt,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: pal.separator, width: 0.6),
          ),
          child: Material(
            color: Colors.transparent,
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Icon(Icons.drag_handle, size: 20, color: pal.tertiary),
                ),
                iconTile(
                    icon: s.icon,
                    fallback: s.name,
                    color: s.color,
                    size: 30,
                    radius: 9),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(s.name,
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: pal.label)),
                ),
                Icon(Icons.drag_indicator, size: 18, color: pal.tertiary),
                const SizedBox(width: 6),
              ],
            ),
          ),
        ),
      );

  /// 查看账单：以整页打开，支持切换任意月份（含该分类及其二级）
  void _viewBills(Store store, Category cat) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CategoryBillsPage(
        controller: c,
        catId: cat.id,
        catName: cat.name,
      ),
    ));
  }

  /// 迁移数据：把该分类（含二级）账单改挂到另一分类（对齐 Web openCatMore move）
  /// 全页方案③：顶部返回 + 标题「迁移到」+ 目标分类列表，点击即完成。
  void _migrate(Store store, Category cat) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CategoryMovePage(
        controller: c,
        catId: cat.id,
        catName: cat.name,
        migrate: true,
      ),
    ));
  }

  /// 降级为二级分类：选一个一级分类挂靠，自身二级一并挂过去（对齐 Web demote）
  /// 全页方案③：和迁移共用一套界面。
  void _demote(Store store, Category cat) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CategoryMovePage(
        controller: c,
        catId: cat.id,
        catName: cat.name,
        migrate: false,
      ),
    ));
  }

  /// 批量修改颜色：目标分类及其二级统一颜色（对齐 Web openColorBatch）
  void _batchColor(Store store, Category cat) {
    showAppSheet<void>(
        context: context,
        builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                    child: Text(tr('批量修改颜色'),
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w600)),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final hex in _colors)
                          GestureDetector(
                            onTap: () {
                              store.setCategoryColor(cat.id, hex);
                              c.commit();
                              Navigator.pop(ctx);
                              if (mounted) setState(() {});
                            },
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: hexColor(hex),
                                shape: BoxShape.circle,
                                border:
                                    Border.all(color: pal.separator, width: 1),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ));
  }

  /// 新建分类：整页可选颜色与图标（对齐 Web openCategoryEditor isNew）
  Future<void> _create({Category? parent}) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => CategoryEditPage(
        controller: c,
        type: parent?.type ?? _type,
        parentId: parent?.id,
      ),
    ));
    if (parent != null) _expanded.add(parent.id);
    if (ok == true && mounted) setState(() {});
  }

  /// 编辑分类：点击二级分类直接进调色板
  Future<void> _edit(Category cat) async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => CategoryEditPage(controller: c, categoryId: cat.id),
    ));
    if (mounted) setState(() {});
  }

  Future<void> _delete(Store store, Category cat) async {
    final ok = await askConfirm(
        context, '删除「${cat.name}」？', '子分类会一起删除，相关账单改挂到兜底分类。',
        okText: '删除');
    if (ok != true) return;
    final done = store.deleteCategory(cat.id);
    c.commit();
    if (!done && mounted) {
      showAppToast(context, '该类型至少要保留一个分类');
    }
  }
}
