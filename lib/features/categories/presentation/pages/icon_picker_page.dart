import 'package:flutter/material.dart';

import 'package:youshu_app/data/models/icon_library.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 图标选择器返回结果：被选中的名称 + 图标值 + 用户选择的动作。
class IconPickResult {
  final String name;
  final String iconValue;
  final bool asSubcategory;

  const IconPickResult({
    required this.name,
    required this.iconValue,
    required this.asSubcategory,
  });
}

/// 图标选择器主体：搜索框 + 三 Tab（线性图标 / Emoji / 彩色图标(PRO)）
/// + 左一级分类 + 右细分图标网格。
///
/// 点图标只做高亮选中并回调 [onChanged]；由外层「保存 / 完成」统一提交，
/// 底部不再放操作按钮。既能独立成页（[IconPickerPage]），也能内嵌到编辑页。
class IconPickerBody extends StatefulWidget {
  /// 进入时预选的一级分类 key（来自当前分类图标）
  final String? initialGroupKey;

  /// 选中某个图标时通知外层（取消选中时回调 null）
  final ValueChanged<IconPickResult?>? onChanged;

  const IconPickerBody({
    super.key,
    this.initialGroupKey,
    this.onChanged,
  });

  @override
  State<IconPickerBody> createState() => _IconPickerBodyState();
}

class _IconPickerBodyState extends State<IconPickerBody> {
  static const tabs = ['线性图标', 'Emoji', '彩色图标(PRO)'];

  late final TextEditingController _search;
  int _tab = 0;
  int _group = 0;
  int? _selected; // 当前选中的网格项下标

  final List<IconGroup> _groups = kIconLibrary;

  @override
  void initState() {
    super.initState();
    _search = TextEditingController();
    if (widget.initialGroupKey != null) {
      final i = _groups.indexWhere((g) => g.key == widget.initialGroupKey);
      if (i >= 0) _group = i;
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<IconItem> get _items {
    final base = _groups[_group].items;
    final q = _search.text.trim();
    if (q.isEmpty) return base;
    return base.where((e) => e.name.contains(q)).toList();
  }

  /// 点图标只做高亮选中并回调外层，由外层保存时统一提交。
  void _select(int index) {
    setState(() => _selected = index);
    final items = _items;
    if (index < 0 || index >= items.length) {
      widget.onChanged?.call(null);
      return;
    }
    final item = items[index];
    widget.onChanged?.call(IconPickResult(
      name: item.name,
      iconValue: item.iconValue(_tab),
      asSubcategory: false,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 搜索框（紧凑：文字/图标/内边距收紧，避免占据过多纵向空间）
        Container(
          decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: BorderRadius.circular(10),
          ),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() => _selected = null),
            style: TextStyle(fontSize: 13, color: pal.label),
            decoration: InputDecoration(
              hintText: '输入关键词',
              hintStyle: TextStyle(fontSize: 12, color: pal.tertiary),
              prefixIcon: Icon(Icons.search, size: 15, color: pal.tertiary),
              border: InputBorder.none,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 4),
            ),
          ),
        ),
        const SizedBox(height: 6),
        // 三 Tab 切换
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: pal.surfaceAlt,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              for (var i = 0; i < tabs.length; i++)
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() {
                      _tab = i;
                      _selected = null;
                    }),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: _tab == i ? pal.surface : Colors.transparent,
                        borderRadius: BorderRadius.circular(9),
                        boxShadow: _tab == i
                            ? [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.06),
                                  blurRadius: 6,
                                )
                              ]
                            : null,
                      ),
                      child: Text(
                        tabs[i],
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight:
                              _tab == i ? FontWeight.w600 : FontWeight.w400,
                          color: _tab == i ? pal.tint : pal.secondary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // 左分类 + 右网格
        SizedBox(
          height: 380,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 左：一级分类标签
              Container(
                width: 76,
                decoration: BoxDecoration(
                  color: pal.surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  itemCount: _groups.length,
                  itemBuilder: (ctx, i) {
                    final g = _groups[i];
                    final on = i == _group;
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() {
                        _group = i;
                        _selected = null;
                      }),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: on ? pal.tint.withValues(alpha: 0.10) : null,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        margin: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1),
                        child: Text(
                          g.label,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                            color: on ? pal.tint : pal.secondary,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              // 右：细分图标网格
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: pal.surface,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: items.isEmpty
                      ? Center(
                          child: Text(tr('没有匹配的图标'),
                              style:
                                  TextStyle(fontSize: 13, color: pal.tertiary)),
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.all(10),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 4,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 6,
                            childAspectRatio: 0.70,
                          ),
                          itemCount: items.length,
                          itemBuilder: (ctx, i) => _iconCell(items[i], i),
                        ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _iconCell(IconItem item, int i) {
    final on = i == _selected;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _select(i),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 50,
            height: 50,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? pal.tint.withValues(alpha: 0.14) : pal.surfaceAlt,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: on ? pal.tint : Colors.transparent,
                width: 1.5,
              ),
            ),
            child: icoGlyph(item.iconValue(_tab), size: 27, color: pal.tint),
          ),
          const SizedBox(height: 5),
          Text(
            item.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 10.5,
              color: on ? pal.tint : pal.secondary,
              fontWeight: on ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

/// 独立图标选择页：复用 [IconPickerBody]，顶部「完成」把选中项弹栈返回。
class IconPickerPage extends StatefulWidget {
  /// 进入时预选的一级分类 key（来自当前分类图标）
  final String? initialGroupKey;

  const IconPickerPage({super.key, this.initialGroupKey});

  @override
  State<IconPickerPage> createState() => _IconPickerPageState();
}

class _IconPickerPageState extends State<IconPickerPage> {
  IconPickResult? _picked;

  void _done() {
    if (_picked == null) {
      showAppToast(context, '请先选择一个图标');
      return;
    }
    Navigator.of(context).pop(_picked);
  }

  @override
  Widget build(BuildContext context) {
    return IcosPage(
      title: '选择图标',
      subtitle: '选好后点右上角完成',
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      actions: [pageAction(icon: Icons.check, label: '完成', onTap: _done)],
      children: [
        IconPickerBody(
          initialGroupKey: widget.initialGroupKey,
          onChanged: (r) => setState(() => _picked = r),
        ),
      ],
    );
  }
}
