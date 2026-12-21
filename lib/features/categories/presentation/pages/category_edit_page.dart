import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/category_icons.dart'
    show autoCategoryIconFor;
import 'package:youshu_app/features/categories/domain/usecases/category_suggestions.dart'
    show iconKeyOf;
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/features/categories/presentation/pages/icon_picker_page.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

/// 分类编辑（对齐 Web `openCategoryEditor`）
/// 预览图标 + 名称 + 调色板（系统配色 / 预设色块）+ 图标库（项目内 cat_*.webp）
class CategoryEditPage extends StatefulWidget {
  final AppController controller;

  /// 为空表示新建
  final String? categoryId;
  final String type;
  final String? parentId;

  const CategoryEditPage({
    super.key,
    required this.controller,
    this.categoryId,
    this.type = 'expense',
    this.parentId,
  });

  @override
  State<CategoryEditPage> createState() => _CategoryEditPageState();
}

class _CategoryEditPageState extends State<CategoryEditPage> {
  /// Web CAT_COLORS
  static const colors = [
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

  late final TextEditingController _name;
  String _icon = autoCategoryIconFor('其他');
  String _color = '';

  /// 图标选择器里当前选中的项，顶部保存时统一应用为图标。
  IconPickResult? _pickedResult;

  AppController get c => widget.controller;
  Store get store => c.store!;

  bool get isNew => widget.categoryId == null;

  @override
  void initState() {
    super.initState();
    final cat = isNew ? null : store.category(widget.categoryId);
    _name = TextEditingController(text: cat?.name ?? '');
    if (cat != null) {
      _icon = cat.icon.isEmpty ? autoCategoryIconFor(cat.name) : cat.icon;
      _color = cat.color;
    } else {
      _icon = autoCategoryIconFor('其他');
      _color = colors.first;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// 未自定义颜色时按分类默认色（与图标同一套色阶）
  String get _effectiveColor {
    if (_color.isNotEmpty) return _color;
    final cat = isNew ? null : store.category(widget.categoryId);
    final hex = (cat?.color ?? '').replaceAll('#', '');
    return hex.length == 6 ? '#$hex' : '#7C8DB5';
  }

  Color _hex(String hex) => parseHexColor(hex, fallback: 0x7C8DB5);

  @override
  Widget build(BuildContext context) {
    final tint = _hex(_effectiveColor);
    final name = _name.text.trim();
    return IcosPage(
      title: isNew ? '新建分类' : '编辑分类',
      subtitle: isNew ? (widget.parentId == null ? '一级分类' : '子分类') : null,
      // 保存改到右上角标题栏，底部不再放大按钮
      actions: [
        pageAction(icon: Icons.check, label: isNew ? '创建' : '保存', onTap: _save),
      ],
      children: [
        // 预览（紧凑单行）
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(16)),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                    color: tint.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12)),
                child: icoGlyph(_icon, size: 22, color: tint),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _name,
                  maxLength: 8,
                  onChanged: (_) => setState(() {
                    // 新建分类时按名称自动生成图标；用户手动选过图标后不再覆盖。
                    if (isNew && _pickedResult == null) {
                      final auto = autoCategoryIconFor(_name.text.trim());
                      if (auto.isNotEmpty) _icon = auto;
                    }
                  }),
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: pal.label),
                  decoration: InputDecoration(
                    hintText: '分类名称',
                    counterText: '',
                    isDense: true,
                    border: InputBorder.none,
                    hintStyle: TextStyle(fontSize: 14, color: pal.tertiary),
                  ),
                ),
              ),
              if (name.isNotEmpty)
                GestureDetector(
                  onTap: () => setState(() => _name.clear()),
                  child: Icon(Icons.cancel, size: 16, color: pal.tertiary),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 颜色：单行可滑动
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(16)),
          child: SizedBox(
            height: 30,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: colors.length + 1,
              itemBuilder: (ctx, i) => Padding(
                padding: const EdgeInsets.only(right: 12),
                child: i == 0 ? _sysSwatch(tint) : _colorSwatch(colors[i - 1]),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),

        // 图标：内嵌完整选择器
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(16)),
          child: IconPickerBody(
            initialGroupKey: iconKeyOf(_icon),
            onChanged: (r) => setState(() => _pickedResult = r),
          ),
        ),

        const SizedBox(height: 8),
      ],
    );
  }

  Widget _colorSwatch(String hex) {
    final on = _color.toLowerCase() == hex.toLowerCase();
    final c = _hex(hex);
    return GestureDetector(
      onTap: () => setState(() => _color = hex),
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: c,
          shape: BoxShape.circle,
          border:
              Border.all(color: on ? pal.label : Colors.transparent, width: 2),
        ),
        child:
            on ? const Icon(Icons.check, size: 15, color: Colors.white) : null,
      ),
    );
  }

  /// 系统配色：跟随分类自己的默认色（Web 的 rainbow/sys 里的 sys）
  Widget _sysSwatch(Color tint) {
    final on = _color.isEmpty;
    return GestureDetector(
      onTap: () => setState(() => _color = ''),
      child: Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: tint.withValues(alpha: 0.16),
          shape: BoxShape.circle,
          border: Border.all(color: on ? tint : Colors.transparent, width: 2),
        ),
        child: Icon(Icons.auto_awesome, size: 14, color: tint),
      ),
    );
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      showAppToast(context, '分类名称不能为空');
      return;
    }
    // 图标选择器里选中的项，保存时统一应用为当前分类图标；
    // 新建且未手动选过时按分类名称自动生成。
    if (_pickedResult != null) {
      _icon = _pickedResult!.iconValue;
    } else if (isNew) {
      final auto = autoCategoryIconFor(name);
      if (auto.isNotEmpty) _icon = auto;
    }
    if (isNew) {
      final cat = store.addCategory(
        name: name,
        parentId: widget.parentId,
        type: widget.parentId == null ? widget.type : null,
        color: _color.isEmpty ? null : _color,
      );
      if (cat != null) store.updateCategory(cat.id, icon: _icon, color: _color);
    } else {
      store.updateCategory(widget.categoryId!,
          name: name, icon: _icon, color: _color);
    }
    c.commit();
    Navigator.of(context).pop(true);
  }
}
