import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/automation/domain/entities/automation_rule.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/common.dart';

/// P2 F1 / F2：自动化规则管理与执行日志。
///
/// 规则按优先级从高到低依次执行，可新增 / 编辑 / 启停 / 上移下移 / 删除；
/// 每次记账命中规则都会落入持久化执行日志，可在此查看与清空。
class RuleEditorPage extends StatefulWidget {
  final AppController controller;
  const RuleEditorPage({super.key, required this.controller});

  @override
  State<RuleEditorPage> createState() => _RuleEditorPageState();
}

class _RuleEditorPageState extends State<RuleEditorPage> {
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

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _toast(String msg) => showAppToast(context, msg);

  @override
  Widget build(BuildContext context) {
    final store = c.store;
    if (store == null) {
      return Scaffold(backgroundColor: pal.bg, body: const SizedBox.shrink());
    }
    final rules = store.automationRules();
    final runs = store.automationRuns();

    return IcosPage(
      title: '自动化规则',
      subtitle: '${rules.length} 条规则 · ${runs.length} 条执行日志',
      actions: [
        pageAction(
          icon: Icons.add,
          onTap: () => _editRule(store, null),
        ),
      ],
      children: [
        groupTitle('规则（按优先级从高到低执行）'),
        if (rules.isEmpty)
          emptyState(
            icon: Icons.auto_fix_high_outlined,
            title: '还没有自动化规则',
            text: '例如：备注包含「咖啡」→ 分类设为餐饮、自动打上「咖啡」标签；'
                '或金额大于 1000 的支出 → 排除统计。记账时自动执行。',
            pad: 36,
          )
        else
          card([
            for (var i = 0; i < rules.length; i++) ...[
              if (i > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(height: 0.5, color: pal.separator),
                ),
              _ruleRow(store, rules[i], i, rules.length),
            ],
          ]),
        if (rules.isNotEmpty)
          fieldHint('记账后自动执行；多条命中时按优先级依次叠加，结果写入下方执行日志。'),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: groupTitle('执行日志（最近 ${runs.length} 条）'),
            ),
            if (runs.isNotEmpty)
              TextButton(
                onPressed: () async {
                  final ok = await askConfirm(
                      context, '清空执行日志？', '只清空日志记录，不影响已入账账单和规则。',
                      okText: '清空');
                  if (ok != true) return;
                  store.clearAutomationRuns();
                  c.commit();
                  _refresh();
                },
                child: Text(tr('清空'),
                    style: TextStyle(fontSize: 12.5, color: pal.red)),
              ),
          ],
        ),
        if (runs.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
            child: Text(tr('暂无执行记录，记账命中规则后会出现在这里'),
                style: TextStyle(fontSize: 12, color: pal.tertiary)),
          )
        else
          card([
            for (var i = 0; i < runs.length && i < 50; i++) ...[
              if (i > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(height: 0.5, color: pal.separator),
                ),
              _runRow(store, runs[i]),
            ],
          ]),
      ],
    );
  }

  Widget _ruleRow(Store store, AutomationRule rule, int idx, int total) {
    final cond = rule.conditions;
    final condParts = <String>[];
    final type = '${cond['type'] ?? ''}';
    if (type == 'expense') condParts.add('支出');
    if (type == 'income') condParts.add('收入');
    if (type == 'transfer') condParts.add('转账');
    final kw = '${cond['noteKeywords'] ?? ''}'.trim();
    if (kw.isNotEmpty) condParts.add('备注含「$kw」');
    final minV = '${cond['minAmount'] ?? ''}'.trim();
    final maxV = '${cond['maxAmount'] ?? ''}'.trim();
    if (minV.isNotEmpty) condParts.add('≥$minV');
    if (maxV.isNotEmpty) condParts.add('≤$maxV');
    final accId = '${cond['accountId'] ?? ''}'.trim();
    if (accId.isNotEmpty) {
      final name = store.account(accId)?.displayName ?? accId;
      condParts.add('账户:$name');
    }
    final catId = '${cond['categoryId'] ?? ''}'.trim();
    if (catId.isNotEmpty) {
      final name = store.category(catId)?.name ?? catId;
      condParts.add('分类:$name');
    }
    final condText = condParts.isEmpty ? '所有账单' : condParts.join(' · ');

    final actionParts = <String>[];
    final a = rule.actions;
    final setCat = '${a['setCategoryId'] ?? ''}'.trim();
    if (setCat.isNotEmpty) {
      actionParts.add('分类→${store.category(setCat)?.name ?? setCat}');
    }
    final tags = <String>[];
    if (a['addTagIds'] is List) {
      for (final t in a['addTagIds'] as List) {
        tags.add(store.tag('$t')?.name ?? '$t');
      }
    }
    final singleTag = '${a['tagId'] ?? ''}'.trim();
    if (singleTag.isNotEmpty) tags.add(store.tag(singleTag)?.name ?? singleTag);
    if (tags.isNotEmpty) actionParts.add('加标签:${tags.join('/')}');
    if (a['excludeFromStats'] is bool) {
      actionParts.add(a['excludeFromStats'] == true ? '排除统计' : '计入统计');
    }
    if (a['excludeFromBudget'] is bool) {
      actionParts.add(a['excludeFromBudget'] == true ? '排除预算' : '计入预算');
    }
    final actText = actionParts.isEmpty ? '无动作' : actionParts.join(' · ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.drag_indicator, size: 16, color: pal.tertiary),
              const SizedBox(width: 4),
              Expanded(
                child: InkWell(
                  onTap: () => _editRule(store, rule),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(rule.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: rule.enabled ? pal.label : pal.tertiary)),
                      const SizedBox(height: 2),
                      Text('条件：$condText', style: TextStyle(fontSize: 11, color: pal.secondary)),
                      const SizedBox(height: 1),
                      Text('动作：$actText', style: TextStyle(fontSize: 11, color: pal.secondary)),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: '上移',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.keyboard_arrow_up,
                    size: 19,
                    color: idx == 0 ? pal.tertiary.withValues(alpha: 0.3) : pal.secondary),
                onPressed: idx == 0
                    ? null
                    : () {
                        store.moveAutomationRule(rule.id, up: true);
                        c.commit();
                        _refresh();
                      },
              ),
              IconButton(
                tooltip: '下移',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.keyboard_arrow_down,
                    size: 19,
                    color: idx == total - 1
                        ? pal.tertiary.withValues(alpha: 0.3)
                        : pal.secondary),
                onPressed: idx == total - 1
                    ? null
                    : () {
                        store.moveAutomationRule(rule.id, up: false);
                        c.commit();
                        _refresh();
                      },
              ),
              icosSwitch(rule.enabled, (v) {
                store.setAutomationRuleEnabled(rule.id, v);
                c.commit();
                _refresh();
              }),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => _editRule(store, rule),
                child: Text(tr('编辑'), style: TextStyle(fontSize: 12)),
              ),
              TextButton(
                onPressed: () async {
                  final ok = await askConfirm(
                      context, '删除规则「${rule.name}」？', '只删除规则，不删除已入账账单与历史日志。',
                      okText: '删除');
                  if (ok != true) return;
                  store.removeAutomationRule(rule.id);
                  c.commit();
                  _refresh();
                },
                child: Text(tr('删除'),
                    style: TextStyle(fontSize: 12, color: pal.red)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _runRow(Store store, Map<String, dynamic> run) {
    final note = '${run['note'] ?? ''}'.trim();
    final amount = run['amount'] is num
        ? (run['amount'] as num).toDouble()
        : num.tryParse('${run['amount'] ?? 0}')?.toDouble() ?? 0;
    final type = '${run['type'] ?? 'expense'}';
    final sign = type == 'income' ? '+' : (type == 'expense' ? '-' : '');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.bolt_outlined, size: 16, color: pal.tint),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${run['ruleName'] ?? '规则'} · ${run['actions'] ?? ''}',
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: pal.label)),
                const SizedBox(height: 2),
                Text(
                    '${run['at'] ?? ''} · ${note.isEmpty ? '（无备注）' : note} '
                    '$sign${amount.toStringAsFixed(2)}',
                    style: TextStyle(fontSize: 11, color: pal.secondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 新增 / 编辑规则弹层。
  void _editRule(Store store, AutomationRule? rule) {
    final nameCtl = TextEditingController(text: rule?.name ?? '');
    final kwCtl =
        TextEditingController(text: '${rule?.conditions['noteKeywords'] ?? ''}');
    final minCtl =
        TextEditingController(text: '${rule?.conditions['minAmount'] ?? ''}');
    final maxCtl =
        TextEditingController(text: '${rule?.conditions['maxAmount'] ?? ''}');
    var type = '${rule?.conditions['type'] ?? ''}';
    var accountId = '${rule?.conditions['accountId'] ?? ''}';
    var categoryCond = '${rule?.conditions['categoryId'] ?? ''}';
    var setCat = '${rule?.actions['setCategoryId'] ?? ''}';
    final addTags = <String>{};
    if (rule?.actions['addTagIds'] is List) {
      for (final t in rule!.actions['addTagIds'] as List) {
        addTags.add('$t');
      }
    }
    final singleTag = '${rule?.actions['tagId'] ?? ''}'.trim();
    if (singleTag.isNotEmpty) addTags.add(singleTag);
    var statsMode = rule?.actions['excludeFromStats'] == true
        ? 'exclude'
        : (rule?.actions['excludeFromStats'] == false ? 'include' : 'keep');
    var budgetMode = rule?.actions['excludeFromBudget'] == true
        ? 'exclude'
        : (rule?.actions['excludeFromBudget'] == false ? 'include' : 'keep');
    var enabled = rule?.enabled ?? true;

    showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          Future<void> pickCategory(
              {required bool forAction}) async {
            final picked = await showAppSheet<String>(
              context: context,
              builder: (sctx) => SafeArea(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(sctx).height * 0.7),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      pickerHeader(title: forAction ? '选择要设置的分类' : '选择条件分类'),
                      ListTile(
                        dense: true,
                        title: Text(forAction ? '不改分类' : '不限分类',
                            style: TextStyle(fontSize: 13)),
                        onTap: () => Navigator.pop(sctx, ''),
                      ),
                      Flexible(
                        child: ListView(
                          shrinkWrap: true,
                          children: [
                            for (final cat in store.state.categories)
                              ListTile(
                                dense: true,
                                title: Text(cat.name,
                                    style: TextStyle(
                                        fontSize: 13, color: pal.label)),
                                onTap: () => Navigator.pop(sctx, cat.id),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
            if (picked == null) return;
            setSheet(() {
              if (forAction) {
                setCat = picked;
              } else {
                categoryCond = picked;
              }
            });
          }

          Future<void> pickTags() async {
            final temp = <String>{...addTags};
            final picked = await showAppSheet<Set<String>>(
              context: context,
              builder: (sctx) => StatefulBuilder(
                builder: (sctx, setPick) => SafeArea(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(sctx).height * 0.7),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        pickerHeader(title: '选择要自动添加的标签'),
                        Flexible(
                          child: ListView(
                            shrinkWrap: true,
                            children: [
                              for (final t in store.state.tags)
                                ListTile(
                                  dense: true,
                                  leading: Icon(
                                    temp.contains(t.id)
                                        ? Icons.check_circle
                                        : Icons.radio_button_unchecked,
                                    size: 20,
                                    color: temp.contains(t.id)
                                        ? pal.tint
                                        : pal.tertiary,
                                  ),
                                  title: Text(t.name,
                                      style: TextStyle(fontSize: 13)),
                                  onTap: () => setPick(() {
                                    if (!temp.add(t.id)) temp.remove(t.id);
                                  }),
                                ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              onPressed: () => Navigator.pop(sctx, temp),
                              style: ElevatedButton.styleFrom(
                                  backgroundColor: pal.tint,
                                  foregroundColor: Colors.white),
                              child: Text(tr('确定')),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
            if (picked == null) return;
            setSheet(() {
              addTags
                ..clear()
                ..addAll(picked);
            });
          }

          Future<void> pickAccount() async {
            final picked = await showAppSheet<String>(
              context: context,
              builder: (sctx) => SafeArea(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(sctx).height * 0.7),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      pickerHeader(title: '选择条件账户'),
                      ListTile(
                        dense: true,
                        title: Text('不限账户', style: TextStyle(fontSize: 13)),
                        onTap: () => Navigator.pop(sctx, ''),
                      ),
                      Flexible(
                        child: ListView(
                          shrinkWrap: true,
                          children: [
                            for (final a in store.state.accounts)
                              ListTile(
                                dense: true,
                                title: Text(a.displayName,
                                    style: TextStyle(fontSize: 13)),
                                onTap: () => Navigator.pop(sctx, a.id),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
            if (picked == null) return;
            setSheet(() => accountId = picked);
          }

          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.9),
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                    16, 14, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(rule == null ? '新增自动化规则' : '编辑自动化规则',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: pal.label)),
                    const SizedBox(height: 12),
                    TextField(
                      controller: nameCtl,
                      decoration: const InputDecoration(
                          labelText: '规则名称', hintText: '例如：咖啡自动归类'),
                    ),
                    const SizedBox(height: 12),
                    Text('条件',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: pal.secondary)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final e in const [
                          ('', '不限'),
                          ('expense', '支出'),
                          ('income', '收入'),
                          ('transfer', '转账')
                        ])
                          ChoiceChip(
                            label: Text(e.$2,
                                style: const TextStyle(fontSize: 12)),
                            selected: type == e.$1,
                            onSelected: (_) => setSheet(() => type = e.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: kwCtl,
                      decoration: const InputDecoration(
                          labelText: '备注包含关键词（逗号分隔，任意一个命中）',
                          hintText: '咖啡,星巴克,瑞幸'),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: minCtl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration:
                                const InputDecoration(labelText: '金额 ≥（可选）'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: maxCtl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration:
                                const InputDecoration(labelText: '金额 ≤（可选）'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    optionRow(
                      icon: Icons.account_balance_wallet_outlined,
                      title: '账户条件',
                      sub: accountId.isEmpty
                          ? '不限账户'
                          : (store.account(accountId)?.displayName ?? accountId),
                      right: Icon(Icons.chevron_right,
                          size: 18, color: pal.tertiary),
                      onTap: pickAccount,
                    ),
                    optionRow(
                      icon: Icons.grid_view_outlined,
                      title: '分类条件',
                      sub: categoryCond.isEmpty
                          ? '不限分类'
                          : (store.category(categoryCond)?.name ?? categoryCond),
                      right: Icon(Icons.chevron_right,
                          size: 18, color: pal.tertiary),
                      onTap: () => pickCategory(forAction: false),
                    ),
                    const SizedBox(height: 12),
                    Text('动作',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: pal.secondary)),
                    const SizedBox(height: 6),
                    optionRow(
                      icon: Icons.category_outlined,
                      title: '设为分类',
                      sub: setCat.isEmpty
                          ? '不修改分类'
                          : (store.category(setCat)?.name ?? setCat),
                      right: Icon(Icons.chevron_right,
                          size: 18, color: pal.tertiary),
                      onTap: () => pickCategory(forAction: true),
                    ),
                    optionRow(
                      icon: Icons.sell_outlined,
                      title: '添加标签',
                      sub: addTags.isEmpty
                          ? '不添加标签'
                          : addTags
                              .map((t) => store.tag(t)?.name ?? t)
                              .join('、'),
                      right: Icon(Icons.chevron_right,
                          size: 18, color: pal.tertiary),
                      onTap: pickTags,
                    ),
                    const SizedBox(height: 6),
                    Text('统计口径',
                        style: TextStyle(fontSize: 11, color: pal.secondary)),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final e in const [
                          ('keep', '不修改统计'),
                          ('exclude', '排除统计'),
                          ('include', '计入统计')
                        ])
                          ChoiceChip(
                            label: Text(e.$2,
                                style: const TextStyle(fontSize: 12)),
                            selected: statsMode == e.$1,
                            onSelected: (_) =>
                                setSheet(() => statsMode = e.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final e in const [
                          ('keep', '不修改预算'),
                          ('exclude', '排除预算'),
                          ('include', '计入预算')
                        ])
                          ChoiceChip(
                            label: Text(e.$2,
                                style: const TextStyle(fontSize: 12)),
                            selected: budgetMode == e.$1,
                            onSelected: (_) =>
                                setSheet(() => budgetMode = e.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    optionRow(
                      icon: Icons.power_settings_new,
                      title: '启用规则',
                      sub: '关闭后记账时不执行此规则',
                      right: icosSwitch(enabled, (v) {
                        setSheet(() => enabled = v);
                      }),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: Text(tr('取消')),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () {
                              final name = nameCtl.text.trim();
                              if (name.isEmpty) {
                                _toast('请填写规则名称');
                                return;
                              }
                              final cond = <String, dynamic>{};
                              if (type.isNotEmpty) cond['type'] = type;
                              if (kwCtl.text.trim().isNotEmpty) {
                                cond['noteKeywords'] = kwCtl.text.trim();
                              }
                              if (minCtl.text.trim().isNotEmpty) {
                                cond['minAmount'] = minCtl.text.trim();
                              }
                              if (maxCtl.text.trim().isNotEmpty) {
                                cond['maxAmount'] = maxCtl.text.trim();
                              }
                              if (accountId.isNotEmpty) {
                                cond['accountId'] = accountId;
                              }
                              if (categoryCond.isNotEmpty) {
                                cond['categoryId'] = categoryCond;
                              }
                              final acts = <String, dynamic>{};
                              if (setCat.isNotEmpty) {
                                acts['setCategoryId'] = setCat;
                              }
                              if (addTags.isNotEmpty) {
                                acts['addTagIds'] = addTags.toList();
                              }
                              if (statsMode == 'exclude') {
                                acts['excludeFromStats'] = true;
                              } else if (statsMode == 'include') {
                                acts['excludeFromStats'] = false;
                              }
                              if (budgetMode == 'exclude') {
                                acts['excludeFromBudget'] = true;
                              } else if (budgetMode == 'include') {
                                acts['excludeFromBudget'] = false;
                              }
                              if (acts.isEmpty) {
                                _toast('请至少设置一个动作');
                                return;
                              }
                              store.setAutomationRule(<String, dynamic>{
                                if (rule != null) 'id': rule.id,
                                if (rule != null) 'priority': rule.priority,
                                'name': name,
                                'enabled': enabled,
                                'conditions': cond,
                                'actions': acts,
                              });
                              c.commit();
                              Navigator.pop(ctx);
                              _refresh();
                              _toast(rule == null ? '已添加规则' : '已保存规则');
                            },
                            style: ElevatedButton.styleFrom(
                                backgroundColor: pal.tint,
                                foregroundColor: Colors.white),
                            child: Text(tr('保存规则')),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
