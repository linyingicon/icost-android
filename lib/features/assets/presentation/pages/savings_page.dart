import 'package:flutter/material.dart';

import 'package:youshu_app/shared/theme/app_colors.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/features/assets/presentation/pages/saving_plan_form_page.dart';
import 'package:youshu_app/features/reminders/presentation/pages/todo_page.dart';
import 'package:youshu_app/features/assets/presentation/pages/wishlist_page.dart';
import 'package:youshu_app/features/assets/presentation/widgets/savings_finance_section.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/widgets/visible_tab.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

class SavingsPage extends StatefulWidget {
  final AppController controller;
  SavingsPage({super.key, required this.controller});

  @override
  State<SavingsPage> createState() => _SavingsPageState();
}

class _SavingsPageState extends State<SavingsPage>
    with VisibleTabMixin<SavingsPage> {
  /// 综合页分段：存钱计划 / 待办清单 / 愿望清单。
  /// 财务概览与高频工具直接融入存钱计划页，不单独增加分段。
  String _seg = 'plan';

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

  void _refresh() => refreshIfVisible();

  Store? get _store => widget.controller.store;

  @override
  Widget build(BuildContext context) {
    final store = _store;
    if (store == null)
      return Scaffold(
          body: Center(
              child: appStateView(
                  state: AppViewState.loading, message: '正在载入账本…')));
    final plans =
        store.state.savingPlans.where((p) => p['archived'] != true).toList();
    final archived =
        store.state.savingPlans.where((p) => p['archived'] == true).toList();
    final symbol = symbolOf(store.baseCurrency());

    return Scaffold(
      backgroundColor: pal.bg,
      body: SafeArea(
        bottom: false,
        child: TabLargeTitlePage(
          title: '存钱',
          collapseAt: 56,
          header: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 与其它 Tab 对齐的顶部操作行（本页没有右上角按钮，只占高度）
                const SizedBox(height: 48),
                const SizedBox(height: 8),
                Text(tr('存钱'),
                    style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                        color: pal.label)),
                const SizedBox(height: 12),
                // 存钱计划 / 待办清单 / 愿望清单 分段
                icosSegmented(
                  [
                    ('plan', '存钱计划'),
                    ('todo', '待办清单'),
                    ('wish', '愿望清单'),
                  ],
                  _seg,
                  (v) => setState(() => _seg = v),
                ),
                const SizedBox(height: 14),
              ],
            ),
          ),
          children: [
            if (_seg == 'plan') ...[
              SavingsFinanceSection(controller: widget.controller),
              _templateGrid(),
              SizedBox(height: 18),
              // 我的计划标题 + 数量 + 已归档入口（对齐 Web）
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  children: [
                    Text('我的计划 · ${plans.length}',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: pal.secondary)),
                    const Spacer(),
                    GestureDetector(
                      onTap: () => _showArchived(archived),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('已归档计划（${archived.length}）',
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: pal.tint)),
                          Icon(Icons.chevron_right, size: 14, color: pal.tint),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              for (final p in plans) _planCard(symbol, p),
              if (plans.isEmpty)
                Padding(
                  padding: EdgeInsets.only(top: 40),
                  child: emptyState(
                      icon: Icons.savings_outlined,
                      title: '还没有存钱计划',
                      text: '点上方模板新建',
                      pad: 30),
                ),
            ] else if (_seg == 'todo')
              TodoPage(controller: widget.controller)
            else
              WishlistPage(controller: widget.controller),
          ],
        ),
      ),
    );
  }

  /// Web 版「新建计划」模板：点击即用默认参数创建对应存钱计划。
  Widget _templateGrid() {
    // (名称, 说明, 方法 id, 图标资源路径, 颜色) —— 图标资源与「我的计划」卡片共用同一套
    final tpls = [
      (
        '365天存钱法',
        '每天递增 1 元，一年存下 66,795',
        'daily365',
        'assets/icons/ui_save_365.webp',
        pal.tint
      ),
      (
        '52周存钱法',
        '每周递增 10 元，52 周存 13,780',
        'week52',
        'assets/icons/ui_save_52.webp',
        Color(0xFF7C8DB5)
      ),
      (
        '12存单法',
        '每月一笔定期，12 个月攒 12,000',
        'month12',
        'assets/icons/ui_save_calendar.webp',
        Color(0xFF5AC8FA)
      ),
      (
        '每日定额',
        '每天固定存一笔，积少成多',
        'fixedDaily',
        'assets/icons/ui_save_drop.webp',
        pal.tint
      ),
      (
        '目标存钱',
        '设定目标金额，平均分摊到每天',
        'target',
        'assets/icons/ui_set_save.webp',
        Color(0xFF7C8DB5)
      ),
      ('目标池', '旅行、家电这类一次性开销，攒够就用', 'pool', 'svg:archive', pal.orange),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(tr('新建计划'),
              style: TextStyle(fontSize: 13, color: pal.secondary)),
        ),
        LayoutBuilder(
          builder: (ctx, constraints) {
            final w = (constraints.maxWidth - 10) / 2;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final (name, note, method, iconAsset, color) in tpls)
                  SizedBox(
                    width: w,
                    child: GestureDetector(
                      onTap: () => _openNewPlan(name, method, iconAsset),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                            color: pal.surface,
                            borderRadius: BorderRadius.circular(kRadiusTile)),
                        child: Row(
                          children: [
                            // 与「我的计划」卡片用同一套图标资源，保持一致
                            iconTile(
                              icon: iconAsset,
                              fallback: name,
                              color: _hexOf(color),
                              size: 34,
                              radius: 10,
                              glyphScale: 0.62,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w500)),
                                  const SizedBox(height: 2),
                                  Text(note,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 11, color: pal.secondary)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  /// 点存钱方法 → 进入新建计划表单（对齐 Web openNewPlan），配置后创建并存入记录。
  Future<void> _openNewPlan(
      String name, String method, String iconAsset) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => SavingPlanFormPage(
        controller: widget.controller,
        method: method,
        name: name,
        icon: iconAsset,
      ),
    ));
    if (ok == true && mounted) setState(() {});
  }

  double _numv(dynamic v) =>
      v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

  /// Color → '#RRGGBB'，供 iconTile 计算图标底色
  String _hexOf(Color c) =>
      '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  Widget _planCard(String symbol, Map<String, dynamic> p) {
    final name = '${p['name'] ?? '存钱计划'}';
    final target = _numv(p['target']);
    final saved = _numv(p['saved']);
    final pct = target == 0 ? 0.0 : (saved / target).clamp(0.0, 1.0);
    final done = pct >= 1.0;
    final meta = const {
          'daily365': '365天存钱法',
          'week52': '52周存钱法',
          'month12': '12存单法',
          'fixedDaily': '每日定额',
          'pool': '目标池',
        }['${p['method']}'] ??
        '目标存钱';
    final note = '${p['note'] ?? ''}';
    final suggest = _suggest(p, symbol);
    final hide = _store?.state.hideAmounts ?? false;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
          color: pal.surface, borderRadius: BorderRadius.circular(kRadiusCard)),
      child: InkWell(
        onTap: () => _planActions(p),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                iconTile(
                  icon: '${p['icon'] ?? ''}'.isEmpty
                      ? 'svg:saving'
                      : '${p['icon']}',
                  fallback: name,
                  color: '#0A84FF',
                  size: 40,
                  radius: 12,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w600),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 2),
                      Text(note.isEmpty ? meta : '$meta · $note',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: pal.secondary)),
                    ],
                  ),
                ),
                if (!done)
                  GestureDetector(
                    onTap: () => _deposit(p),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(
                          color: pal.tint,
                          borderRadius: BorderRadius.circular(14)),
                      child: Text(tr('存入'),
                          style: TextStyle(
                              fontSize: 12.5,
                              color: Colors.white,
                              fontWeight: FontWeight.w600)),
                    ),
                  )
                else
                  Text(tr('已达成'),
                      style: TextStyle(fontSize: 11.5, color: pal.green)),
              ],
            ),
            const SizedBox(height: 10),
            Text(hide ? '建议金额已隐藏' : suggest,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: pal.secondary)),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: pct,
                minHeight: 7,
                backgroundColor: pal.bg,
                valueColor:
                    AlwaysStoppedAnimation(done ? pal.posGreen : pal.tint),
              ),
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                Flexible(
                  child: Text.rich(
                      TextSpan(children: [
                        TextSpan(
                            text: '已存 ',
                            style:
                                TextStyle(fontSize: 11, color: pal.secondary)),
                        TextSpan(
                            text: hide ? '****' : '$symbol${fmtMoney(saved)}',
                            style: TextStyle(
                                fontSize: 11.5,
                                color: pal.label,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ])),
                      ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                      '目标 ${hide ? '****' : '$symbol${fmtMoney(target)}'} · ${(pct * 100).round()}%',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                          fontSize: 11,
                          color: pal.secondary,
                          fontFeatures: const [FontFeature.tabularFigures()])),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 对齐 Web suggestedDeposit：按存钱方法给出每日/每周建议金额
  String _suggest(Map<String, dynamic> p, String symbol) {
    final method = '${p['method'] ?? 'target'}';
    final target = _numv(p['target']);
    final saved = _numv(p['saved']);
    final days = _numv(p['days']);
    final base = _numv(p['base']);
    final start = DateTime.tryParse('${p['start'] ?? ''}') ?? DateTime.now();
    final today = DateTime.now();
    final elapsed = today
        .difference(DateTime(start.year, start.month, start.day))
        .inDays
        .clamp(0, 10000);
    switch (method) {
      case 'daily365':
      case '365':
        final day = (elapsed + 1).clamp(1, 365);
        final amt = (base == 0 ? 1 : base) * day;
        return '第 $day 天 · 建议存 $symbol${fmtMoney(amt, decimals: 0)}';
      case 'week52':
      case '52':
        final week = (elapsed ~/ 7 + 1).clamp(1, 52);
        final amt = (base == 0 ? 10 : base) * week;
        return '第 $week 周 · 建议存 $symbol${fmtMoney(amt, decimals: 0)}';
      case 'month12':
      case '12':
        final amt = base == 0 ? (target / 12).round() : base.round();
        return '每月建议存 $symbol${fmtMoney(amt, decimals: 0)}';
      case 'fixedDaily':
      case 'daily':
        final amt = base == 0
            ? (target / (days == 0 ? 365 : days)).ceil()
            : base.round();
        return '每天建议存 $symbol${fmtMoney(amt, decimals: 0)}';
      case 'pool':
        final remain = target - saved;
        final left = (days - elapsed).clamp(1, 100000);
        return '还差 $symbol${fmtMoney(remain, decimals: 0)} · 还剩 ${left.toInt()} 天攒够';
      default:
        final remain = target - saved;
        final left = (days - elapsed).clamp(1, 100000);
        final amt = (remain / left).ceil();
        return '还剩 ${left.toInt()} 天 · 建议每天存 $symbol${fmtMoney(amt, decimals: 0)}';
    }
  }

  void _planActions(Map<String, dynamic> p) {
    final symbol = symbolOf(_store?.baseCurrency() ?? 'CNY');
    final target = _numv(p['target']);
    final saved = _numv(p['saved']);
    final pct = target == 0 ? 0.0 : (saved / target).clamp(0.0, 1.0);
    final deposits = p['deposits'] is List
        ? (p['deposits'] as List).cast<Map<String, dynamic>>()
        : <Map<String, dynamic>>[];
    final remain = target - saved;
    showAppSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 8),
                    Text('${p['name']}',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 12),
                    // 圆环 + 三栏统计（对齐 Web plan detail）
                    // 窄屏下三块金额可能很长：圆环缩到 64，统计块等分剩余宽度并省略超长文本。
                    Row(
                      children: [
                        SizedBox(
                          width: 64,
                          height: 64,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              SizedBox(
                                width: 64,
                                height: 64,
                                child: CircularProgressIndicator(
                                  value: pct,
                                  strokeWidth: 5,
                                  backgroundColor: pal.bg,
                                  valueColor: AlwaysStoppedAnimation(
                                      pct >= 1 ? pal.posGreen : pal.tint),
                                ),
                              ),
                              Text('${(pct * 100).round()}%',
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: _statMini('已存', '$symbol${fmtMoney(saved)}')),
                        const SizedBox(width: 6),
                        Expanded(child: _statMini('目标', '$symbol${fmtMoney(target)}')),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _statMini('剩余',
                              remain > 0 ? '$symbol${fmtMoney(remain)}' : '已达成'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Divider(height: 1),
                    pickRow(
                      icon: Icons.add_circle_outline,
                      title: '存入一笔',
                      selected: false,
                      onTap: () {
                        Navigator.pop(ctx);
                        _deposit(p);
                      },
                    ),
                    // 存入时间轴
                    if (deposits.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                        child: Row(
                          children: [
                            Text(tr('存入记录'),
                                style: TextStyle(
                                    fontSize: 12, color: pal.secondary)),
                            const Spacer(),
                            Text('共 ${deposits.length} 笔',
                                style: TextStyle(
                                    fontSize: 11, color: pal.tertiary)),
                          ],
                        ),
                      ),
                      for (final d in deposits.take(6))
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 5),
                          child: Row(
                            children: [
                              Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                      color: pal.tint, shape: BoxShape.circle)),
                              const SizedBox(width: 10),
                              Text('${d['date'] ?? ''}',
                                  style: TextStyle(
                                      fontSize: 12, color: pal.secondary)),
                              const Spacer(),
                              Text('+$symbol${fmtMoney(d['amount'] ?? 0)}',
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: pal.green)),
                            ],
                          ),
                        ),
                    ],
                    const Divider(height: 1),
                    pickRow(
                      icon: Icons.edit_outlined,
                      iconColor: pal.secondary,
                      title: '重命名 / 改目标',
                      selected: false,
                      onTap: () async {
                        Navigator.pop(ctx);
                        await _editPlan(p);
                      },
                    ),
                    pickRow(
                      icon: Icons.archive_outlined,
                      iconColor: pal.orange,
                      title: '归档计划',
                      selected: false,
                      onTap: () {
                        _store?.setPlanArchived('${p['id']}', true);
                        widget.controller.commit();
                        Navigator.pop(ctx);
                        showAppToast(context, '已归档');
                      },
                    ),
                    pickRow(
                      icon: Icons.delete_outline,
                      iconColor: pal.red,
                      title: '删除计划',
                      titleColor: pal.red,
                      selected: false,
                      onTap: () async {
                        final ok = await askConfirm(
                            context, '删除存钱计划', '删除计划及其存入记录，对应转账账单也会一并移除。确定吗？');
                        if (ok == true) {
                          _store!.removePlan('${p['id']}');
                          widget.controller.commit();
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                    ),
                  ],
                ),
              ),
            ));
  }

  Widget _statMini(String label, String value) => Column(
        children: [
          Text(label, style: TextStyle(fontSize: 10, color: pal.secondary)),
          const SizedBox(height: 3),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      );

  /// 已归档计划：查看并恢复
  void _showArchived(List<dynamic> archived) {
    final symbol = symbolOf(_store?.baseCurrency() ?? 'CNY');
    showAppSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.78),
        builder: (ctx) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 标题 + 数量 + 关闭（拖拽手柄由全局 BottomSheetTheme 提供）
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 12, 10),
                child: Row(
                  children: [
                    Text(tr('已归档计划'),
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: pal.label)),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                          color: pal.surfaceAlt,
                          borderRadius: BorderRadius.circular(10)),
                      child: Text('${archived.length}',
                          style: TextStyle(fontSize: 11, color: pal.secondary)),
                    ),
                    const Spacer(),
                    GestureDetector(
                      onTap: () => Navigator.pop(ctx),
                      behavior: HitTestBehavior.opaque,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child:
                            Icon(Icons.close, size: 20, color: pal.secondary),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: pal.separator),
              // 内容：空状态 or 列表
              Flexible(
                child: archived.isEmpty
                    ? emptyState(
                        icon: Icons.archive_outlined,
                        title: '还没有归档的计划',
                        text: '归档的计划会保存在这里，可随时恢复',
                        pad: 44)
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
                        itemCount: archived.length,
                        separatorBuilder: (_, __) => SizedBox(height: 10),
                        itemBuilder: (_, i) {
                          final p = archived[i];
                          final target = (p['target'] is num)
                              ? (p['target'] as num).toDouble()
                              : 0.0;
                          final saved = (p['saved'] is num)
                              ? (p['saved'] as num).toDouble()
                              : 0.0;
                          final pct = target > 0
                              ? (saved / target).clamp(0.0, 1.0)
                              : 0.0;
                          return Container(
                            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                            decoration: BoxDecoration(
                                color: pal.surfaceAlt,
                                borderRadius: BorderRadius.circular(14)),
                            child: Row(
                              children: [
                                Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                      color: pal.tint.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(11)),
                                  child: Icon(Icons.savings_outlined,
                                      size: 20, color: pal.tint),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text('${p['name'] ?? '存钱计划'}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w600,
                                              color: pal.label)),
                                      const SizedBox(height: 4),
                                      Text(
                                          '目标 $symbol${fmtMoney(target)} · 已存 $symbol${fmtMoney(saved)}',
                                          style: TextStyle(
                                              fontSize: 11,
                                              color: pal.secondary)),
                                      const SizedBox(height: 6),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(3),
                                        child: LinearProgressIndicator(
                                          value: pct,
                                          minHeight: 4,
                                          backgroundColor: pal.bg,
                                          valueColor:
                                              AlwaysStoppedAnimation<Color>(
                                                  pal.tint),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                TextButton(
                                  onPressed: () {
                                    _store?.setPlanArchived(
                                        '${p['id']}', false);
                                    widget.controller.commit();
                                    Navigator.pop(ctx);
                                  },
                                  child: Text(tr('恢复'),
                                      style: TextStyle(color: pal.tint)),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        });
  }

  String _accountName(List<Account> accounts, String? id) {
    for (final a in accounts) {
      if (a.id == id) return a.displayName;
    }
    return '请选择';
  }

  Future<void> _deposit(Map<String, dynamic> p) async {
    final store = _store;
    if (store == null) return;
    final sources = store.state.accounts
        .where((a) =>
            !a.hidden &&
            a.id != 'saving' &&
            a.type != 'rc' &&
            a.type != 'credit' &&
            a.type != 'payable' &&
            a.type != 'receivable')
        .toList();
    if (sources.isEmpty) {
      showAppToast(context, '没有可用于存入的账户');
      return;
    }
    final amountCtl = TextEditingController();
    String? accId = sources.first.id;
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AppDialog(
          title: Text('存入 · ${p['name']}', style: TextStyle(fontSize: 17)),
          icon: Icons.savings_rounded,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              appNumberField(context,
                  label: '金额', ctl: amountCtl, onChanged: () => setSt(() {})),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  for (final v in [10, 50, 100, 500])
                    pillChip(
                      label: '+$v',
                      selected: true,
                      onTap: () => setSt(() => amountCtl.text = '$v'),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              formPickerRow(
                label: '从账户存入',
                value: _accountName(sources, accId),
                onTap: () async {
                  final picked = await showAppPickerSheet(
                    ctx,
                    title: '选择存入账户',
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
                child: Text(tr('确定'))),
          ],
        ),
      ),
    );
    if (ok != true || accId == null) return;
    final sourceId = accId!; // 闭包内会改写 accId，流分析不会提升，这里显式断言
    final amount = num.tryParse(amountCtl.text) ?? 0;
    if (amount <= 0) return;
    store.deposit('${p['id']}', amount, sourceId);
    widget.controller.commit();
  }

  Future<void> _editPlan(Map<String, dynamic> p) async {
    final nameCtl = TextEditingController(text: '${p['name'] ?? ''}');
    final targetCtl = TextEditingController(text: '${p['target'] ?? ''}');
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AppDialog(
          title: Text(tr('编辑存钱计划'), style: TextStyle(fontSize: 17)),
          icon: Icons.flag_rounded,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: nameCtl,
                  decoration: const InputDecoration(labelText: '名称')),
              appNumberField(ctx,
                  label: '目标金额', ctl: targetCtl, onChanged: () => setSt(() {})),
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
    final target = num.tryParse(targetCtl.text) ?? 0;
    _store?.updatePlan(
        '${p['id']}', {'name': nameCtl.text.trim(), 'target': target});
    widget.controller.commit();
  }
}
