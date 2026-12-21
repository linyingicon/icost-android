import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 标签管理：增改（名称 + 颜色）、删除，附使用次数
/// 对齐 Web openTagForm：新建/编辑都可选名称与对应颜色
class TagsPage extends StatefulWidget {
  final AppController controller;
  const TagsPage({super.key, required this.controller});

  @override
  State<TagsPage> createState() => _TagsPageState();
}

class _TagsPageState extends State<TagsPage> {
  AppController get c => widget.controller;

  /// Web TAG_COLORS
  static const tagColors = [
    '#0A84FF',
    '#5856D6',
    '#AF52DE',
    '#FF2D55',
    '#FF9500',
    '#34C759',
    '#00C7BE',
    '#8E8E93',
  ];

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
    final tags = store.state.tags;
    final usage = <String, int>{};
    for (final r in store.records) {
      final ids = r.raw['tagIds'];
      if (ids is List) {
        for (final id in ids) {
          usage['$id'] = (usage['$id'] ?? 0) + 1;
        }
      }
    }

    return IcosPage(
      title: '标签管理',
      actions: [pageAction(icon: Icons.add, onTap: () => _add(store))],
      children: [
        chartCard(
          title: '全部标签',
          right: '${tags.length} 个标签',
          note: '标签可用于筛选、统计和跨分类标记；不参与预算口径。',
          noteIcon: Icons.sell_outlined,
        ),
        // P2 F3：自动标签规则入口
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
          child: settingRow(
            icon: Icons.auto_awesome_outlined,
            label: '自动标签规则',
            value: '${store.autoTagRules().length} 条',
            onTap: () => _autoTagRules(store),
          ),
        ),
        if (tags.isEmpty)
          emptyState(
              icon: Icons.sell_outlined,
              title: '还没有标签',
              text: '点右上角 + 建一个，例如“可报销”“家庭”“大额”')
        else
          Container(
            margin: const EdgeInsets.only(top: 12),
            decoration: BoxDecoration(
                color: pal.surface, borderRadius: BorderRadius.circular(18)),
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              for (var i = 0; i < tags.length; i++) ...[
                if (i > 0)
                  Container(
                      height: 0.5,
                      margin: const EdgeInsets.only(left: 13),
                      color: pal.separator),
                optionRow(
                  // 对齐 Web：30x30 淡彩底 + 彩色图标（.tag-ic）
                  iconChild:
                      tagIcon(tags[i].color, size: 30, radius: 9, iconSize: 17),
                  title: tags[i].name,
                  onTap: () => _actions(store, tags[i]),
                ),
              ],
            ]),
          ),
        fieldHint('删除标签会同时从所有账单上摘掉，不会删除账单本身。'),
      ],
    );
  }

  void _actions(Store store, Tag t) {
    showAppSheet<void>(
        context: context,
        builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
                    child: Row(children: [
                      dot(t.color, size: 12),
                      const SizedBox(width: 8),
                      Text(t.name,
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              color: pal.label)),
                    ]),
                  ),
                  pickRow(
                    icon: Icons.edit_outlined,
                    title: '修改名称与颜色',
                    selected: false,
                    onTap: () {
                      Navigator.pop(ctx);
                      _tagForm(store, existing: t);
                    },
                  ),
                  pickRow(
                    icon: Icons.delete_outline,
                    iconColor: pal.red,
                    title: '删除标签',
                    titleColor: pal.red,
                    selected: false,
                    onTap: () async {
                      Navigator.pop(ctx);
                      final ok = await askConfirm(
                          context, '删除「${t.name}」？', '会从所有账单上摘掉这个标签。',
                          okText: '删除');
                      if (ok != true) return;
                      store.removeTag(t.id);
                      c.commit();
                    },
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ));
  }

  Future<void> _add(Store store) async {
    _tagForm(store);
  }

  /// 新建 / 编辑标签：名称 + 颜色色板（对齐 Web openTagForm）
  void _tagForm(Store store, {Tag? existing}) {
    final isEdit = existing != null;
    final nameCtl = TextEditingController(text: isEdit ? existing.name : '');
    var color = isEdit &&
            tagColors
                .any((c) => c.toLowerCase() == existing.color.toLowerCase())
        ? existing.color
        : tagColors.first;

    showAppSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(
              builder: (ctx, setSheet) => SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      20, 16, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(isEdit ? '编辑标签' : '新建标签',
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              color: pal.label)),
                      const SizedBox(height: 4),
                      Text(tr('填名字并选一个颜色，标签可用于筛选与统计'),
                          style: TextStyle(fontSize: 11, color: pal.secondary)),
                      const SizedBox(height: 16),
                      TextField(
                        controller: nameCtl,
                        autofocus: !isEdit,
                        maxLength: 12,
                        decoration: const InputDecoration(
                          labelText: '标签名称',
                          hintText: '例如：可报销、家庭、大额',
                          prefixIcon: Icon(Icons.sell_outlined),
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(tr('颜色'),
                          style: TextStyle(
                              fontSize: 13,
                              color: pal.secondary,
                              fontWeight: FontWeight.w600)),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final cc in tagColors)
                            GestureDetector(
                              onTap: () => setSheet(() => color = cc),
                              child: Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: hexColor(cc),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color:
                                        color.toLowerCase() == cc.toLowerCase()
                                            ? pal.label
                                            : Colors.transparent,
                                    width: 2,
                                  ),
                                ),
                                child: color.toLowerCase() == cc.toLowerCase()
                                    ? const Icon(Icons.check,
                                        size: 18, color: Colors.white)
                                    : null,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: () {
                          final name = nameCtl.text.trim();
                          if (name.isEmpty) {
                            showAppToast(context, '请输入标签名称');
                            return;
                          }
                          if (isEdit) {
                            store.updateTag(existing.id,
                                name: name, color: color);
                          } else {
                            final tag = store.addTag(name, color: color);
                            if (tag == null) {
                              showAppToast(context, '标签已存在或名称过长');
                              return;
                            }
                          }
                          c.commit();
                          Navigator.pop(ctx);
                        },
                        child: Text(isEdit ? '保存' : '创建'),
                      ),
                    ],
                  ),
                ),
              ),
            ));
  }

  /// P2 F3：自动标签规则管理——关键词命中备注时自动打标签。
  void _autoTagRules(Store store) {
    final kwCtl = TextEditingController();
    String? selectedTag =
        store.state.tags.isNotEmpty ? store.state.tags.first.id : null;
    showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                20, 16, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                pickerHeader(title: '自动标签规则', trailing: '备注命中关键词自动打标'),
                const SizedBox(height: 10),
                if (store.state.tags.isEmpty)
                  Text('请先创建一个标签再添加规则',
                      style: TextStyle(fontSize: 12, color: pal.secondary))
                else ...[
                  TextField(
                    controller: kwCtl,
                    decoration:
                        const InputDecoration(hintText: '关键词（逗号分隔，如：午餐,外卖）'),
                  ),
                  const SizedBox(height: 8),
                  DropdownButton<String>(
                    value: selectedTag,
                    isExpanded: true,
                    hint: const Text('选择要打上的标签'),
                    items: [
                      for (final t in store.state.tags)
                        DropdownMenuItem(value: t.id, child: Text(t.name)),
                    ],
                    onChanged: (v) => setSheet(() => selectedTag = v),
                  ),
                  const SizedBox(height: 8),
                  primaryButton('添加规则', () {
                    final kw = kwCtl.text.trim();
                    if (kw.isEmpty || selectedTag == null) return;
                    store.setAutoTagRule({
                      'keywords': kw,
                      'tagId': selectedTag,
                      'enabled': true,
                    });
                    c.commit();
                    kwCtl.clear();
                    setSheet(() {});
                  }),
                ],
                const SizedBox(height: 12),
                if (store.autoTagRules().isNotEmpty)
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final rule in store.autoTagRules())
                          ListTile(
                            dense: true,
                            title: Text('${rule['keywords']}',
                                style:
                                    TextStyle(fontSize: 13, color: pal.label)),
                            subtitle: Text(
                                '→ ${store.state.tagById['${rule['tagId']}']?.name ?? '未知标签'}',
                                style: TextStyle(
                                    fontSize: 11, color: pal.secondary)),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Switch(
                                  value: rule['enabled'] != false,
                                  onChanged: (v) {
                                    store.setAutoTagRule({
                                      ...rule,
                                      'enabled': v,
                                    });
                                    c.commit();
                                    setSheet(() {});
                                  },
                                ),
                                IconButton(
                                  icon: Icon(Icons.delete_outline,
                                      size: 18, color: pal.red),
                                  onPressed: () {
                                    store.removeAutoTagRule('${rule['id']}');
                                    c.commit();
                                    setSheet(() {});
                                  },
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
