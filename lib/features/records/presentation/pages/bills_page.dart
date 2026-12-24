import 'dart:async';

import 'package:flutter/material.dart';

import 'package:youshu_app/shared/theme/app_colors.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/datasources/cloudbase.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/automation/presentation/pages/arrivals_page.dart';
import 'package:youshu_app/features/budgets/presentation/pages/budget_page.dart';
import 'package:youshu_app/features/automation/presentation/pages/claim_setup.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/features/records/presentation/pages/record_detail_page.dart';
import 'package:youshu_app/features/records/presentation/widgets/record_face.dart';
import 'package:youshu_app/features/credit_cards/presentation/widgets/rc_bill_actions.dart';
import 'package:youshu_app/shared/widgets/lists/swipe_actions.dart';
import 'package:youshu_app/shared/widgets/visible_tab.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

class BillsPage extends StatefulWidget {
  final AppController controller;
  BillsPage({super.key, required this.controller});

  @override
  State<BillsPage> createState() => _BillsPageState();
}

/// 高级筛选条件（对齐 Web 版 ui.billAdv）
class _AdvFilter {
  String accountId = '';
  String catId = '';
  String tagId = '';
  String min = '';
  String max = '';

  int get count {
    var n = 0;
    if (accountId.isNotEmpty) n++;
    if (catId.isNotEmpty) n++;
    if (tagId.isNotEmpty) n++;
    if (min.isNotEmpty) n++;
    if (max.isNotEmpty) n++;
    return n;
  }

  void clear() {
    accountId = '';
    catId = '';
    tagId = '';
    min = '';
    max = '';
  }
}

class _BillsPageState extends State<BillsPage> with VisibleTabMixin<BillsPage> {
  late String _month = nowMonth();
  String? _filter; // 类型筛选：null 全部 / expense / income / transfer
  final TextEditingController _queryCtl = TextEditingController();
  // 搜索防抖：每敲一个字符就全量过滤+重建账单列表，连续输入时会连环重建。
  // 停顿 150ms 后只刷新一次（测试里 enterText 后 pump 200ms 仍能拿到结果）。
  Timer? _queryDebounce;
  final _AdvFilter _adv = _AdvFilter();

  bool _calendar = false; // 收支日历视图开关
  String? _selectedDay; // 日历里选中的某天
  int _sumMetric = 0; // 汇总卡片：0 总支出 / 1 月结余
  int _sumPage = 0; // 汇总卡片当前页：0 指标 / 1 总预算
  final PageController _sumPageCtl = PageController();
  final Set<String> _collapsedDays = <String>{};

  /// 折叠状态持久化：写入 settings.raw 并 commit 落盘；读取时兼容老数据。
  void _restoreCollapsedDays() {
    _collapsedDays
      ..clear()
      ..addAll(widget.controller.store?.state.settings.billsCollapsedDays ??
          const <String>[]);
  }

  void _persistCollapsedDays() {
    widget.controller.store?.state.settings.billsCollapsedDays =
        _collapsedDays.toList();
    widget.controller.commit();
  }

  // 多选删除：长按任一账单或点右上角「多选」进入
  bool _selectMode = false;
  final Set<String> _selected = <String>{};

  // 列表分页：超大账本同月账单极多时只先构建前 N 笔，底部「加载更多」按页追加，
  // 避免一次构建上千个行 Widget 阻塞首帧（数据仍在内存索引，切页无额外 IO）。
  static const int _recordPageSize = 200;
  int _visibleLimit = _recordPageSize;

  void _enterSelect(Record r) => setState(() {
        _selectMode = true;
        _selected
          ..clear()
          ..add(r.id);
      });

  void _exitSelect() => setState(() {
        _selectMode = false;
        _selected.clear();
      });

  void _toggleSelect(String id) => setState(() {
        if (!_selected.remove(id)) _selected.add(id);
      });

  @override
  void initState() {
    super.initState();
    _restoreCollapsedDays();
    widget.controller.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    _queryDebounce?.cancel();
    _queryCtl.dispose();
    _sumPageCtl.dispose();
    super.dispose();
  }

  void _refresh() => refreshIfVisible();

  List<Record> _records(Store store, {bool applyDay = true}) {
    final q = _queryCtl.text.trim();
    // 搜索必须限定在当前月份：否则会返回全账本结果，但标题/汇总仍按月渲染，
    // 出现「月份标签与金额对不上」。
    final records = q.isEmpty
        ? store.recordsForMonth(_month)
        : store.searchRecords(q, month: _month);
    // 所有筛选条件合成一次遍历：原先每个条件都 .where().toList() 各扫一遍、
    // 各复制一份列表，7 个条件最坏要 7 次全量拷贝。
    final type = _filter;
    final day = (applyDay && _selectedDay != null) ? _selectedDay : null;
    final accId = _adv.accountId;
    final catId = _adv.catId;
    final tagId = _adv.tagId;
    final min = double.tryParse(_adv.min);
    final max = double.tryParse(_adv.max);
    // 分类筛选要包含子分类：选中一级分类时二级分类的账单也应命中。
    final catIds = catId.isEmpty
        ? const <String>{}
        : <String>{
            catId,
            for (final c in store.state.categories)
              if (c.parentId == catId) c.id
          };
    final needFilter = type != null ||
        day != null ||
        accId.isNotEmpty ||
        catId.isNotEmpty ||
        tagId.isNotEmpty ||
        min != null ||
        max != null;
    if (!needFilter) return records;
    return records.where((r) {
      // 余额调整 / 账户创建不属于支出、收入、转账，不参与类型筛选
      if (type != null && (store.isSystemRecord(r) || r.type != type)) {
        return false;
      }
      if (day != null &&
          (r.date.length < 10 || r.date.substring(0, 10) != day)) {
        return false;
      }
      if (accId.isNotEmpty && r.accountId != accId) return false;
      if (catIds.isNotEmpty && !catIds.contains(r.catId)) return false;
      if (tagId.isNotEmpty && !r.tagIds.contains(tagId)) return false;
      if (min != null && store.baseOf(r) < min) return false;
      if (max != null && store.baseOf(r) > max) return false;
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) {
      return Scaffold(
          body: Center(
              child: appStateView(
                  state: AppViewState.loading, message: '正在载入账本…')));
    }
    // 日历与「当天账单」都需要完整的当月数据，不能用选中日期过滤后的结果，
    // 否则选中某天后，日历里其它日期上的收支金额会全部消失。
    final monthRecords = _records(store, applyDay: false);
    final records = _selectedDay == null
        ? monthRecords
        : monthRecords
            .where((r) =>
                r.date.length >= 10 && r.date.substring(0, 10) == _selectedDay)
            .toList();
    // summaryOf 内部会再跑一遍 statRecords；这里已经过滤过，直接求和
    final statRecords = store.statRecords(records);
    final summary = store.summary(statRecords);
    final symbol = symbolOf(store.baseCurrency());
    final ledgerName = store.state.ledger.isEmpty ? '默认账本' : store.state.ledger;

    // 非日历模式的列表分页：只渲染前 _visibleLimit 笔，其余由底部「加载更多」追加。
    final shownRecords = (!_calendar && records.length > _visibleLimit)
        ? records.sublist(0, _visibleLimit)
        : records;
    // 非日历模式且选中了某天时，日期分组必须基于过滤后的 records，
    // 否则列表会列出整月所有日期，与顶部「选中日期」筛选条对不上。
    final groupedRecords = _calendar ? monthRecords : shownRecords;
    final byDay = <String, List<Record>>{};
    for (final r in groupedRecords) {
      final day = r.date.length >= 10 ? r.date.substring(0, 10) : r.date;
      byDay.putIfAbsent(day, () => []).add(r);
    }
    // 同一天内按日期倒序排列
    for (final key in byDay.keys) {
      byDay[key]!.sort((a, b) => b.date.compareTo(a.date));
    }
    final days = byDay.keys.toList()..sort((a, b) => b.compareTo(a));

    // 性能：账单列表逐行渲染，若每行都全量扫描 records/tags 找从属关系，
    // N 行 × O(N) 会退化成 O(N²)，千条账单滑动时明显卡顿。
    // 两个集合都由 RecordIndex 建索引时顺带算好，这里零成本取用。
    final pendingParentIds = store.index.pendingParentIds;
    final hasCompanionIds = store.index.companionIds;
    final listTags = store.state.tags;

    final hasFilter = _filter != null ||
        _adv.count > 0 ||
        _selectedDay != null ||
        _queryCtl.text.trim().isNotEmpty;

    return PopScope(
      // 多选状态下返回手势只退出多选，不直接退出应用
      canPop: !_selectMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selectMode) _exitSelect();
      },
      child: Scaffold(
        backgroundColor: pal.bg,
        body: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            // 首页下拉刷新：触发云开发 / WebDAV 双向同步（各强制一次），结果用 toast 提示
            onRefresh: _onRefresh,
            child: TabLargeTitlePage(
              title: ledgerName,
              collapseAt: 120,
              header: _header(store, symbol, summary, records),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 96),
              children: [
                if (hasFilter) _filterChips(store),
                if (_calendar)
                  // 未选日期时 records 就是 monthRecords，statRecords 复用刚算过的
                  _calendarView(
                      store,
                      identical(records, monthRecords)
                          ? statRecords
                          : store.statRecords(monthRecords),
                      symbol),
                // 日历里点选日期后，直接在下方列出当天账单（含当日支出/收入汇总）
                if (_calendar && _selectedDay != null)
                  if (byDay[_selectedDay!] == null ||
                      byDay[_selectedDay!]!.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 18, bottom: 8),
                      child: Center(
                        child: Text(tr('这天没有账单'),
                            style: TextStyle(color: pal.secondary)),
                      ),
                    )
                  else
                    _dayBlock(
                        store, symbol, _selectedDay!, byDay[_selectedDay!]!,
                        pendingParentIds: pendingParentIds,
                        hasCompanionIds: hasCompanionIds,
                        tags: listTags),
                if (days.isEmpty)
                  emptyState(
                    icon: Icons.receipt_long_outlined,
                    title: _queryCtl.text.trim().isEmpty && !hasFilter
                        ? '这个月还没有账单'
                        : '没有匹配的账单',
                    text: _queryCtl.text.trim().isEmpty && !hasFilter
                        ? '点底栏中间的「记账」开始记录'
                        : '试试调整筛选条件或搜索关键词',
                    pad: 48,
                  ),
                if (!_calendar)
                  for (final day in days)
                    _dayBlock(store, symbol, day, byDay[day]!,
                        pendingParentIds: pendingParentIds,
                        hasCompanionIds: hasCompanionIds,
                        tags: listTags),
                if (!_calendar && records.length > shownRecords.length)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Center(
                      child: TextButton(
                        key: const Key('bills-load-more'),
                        onPressed: () => setState(() {
                          _visibleLimit += _recordPageSize;
                        }),
                        child: Text(
                          tr('加载更多（已显示 ${shownRecords.length}/${records.length} 笔）'),
                          style: TextStyle(
                              fontSize: 12.5,
                              color: pal.tint,
                              fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 首页下拉刷新：触发双向云同步。未开启云同步时引导去设置；
  /// 同步结果（拉取云端 / 上传本机 / 失败）用 toast 反馈。
  Future<void> _onRefresh() async {
    final c = widget.controller;
    if (c.state == null) return;
    final hasCloud = c.autoSyncEnabled;
    final hasDav = c.webdavAutoSyncEnabled;
    if (!hasCloud && !hasDav) {
      _toast(
        kCloudBaseEnabled
            ? '未开启云同步，去「我的 → 云同步」开启后即可下拉同步'
            : '云同步已暂时停用；如需跨设备同步，可在「备份与同步」里配置 WebDAV',
        ok: false,
      );
      return;
    }
    final msg = await c.manualSyncNow();
    if (!mounted) return;
    final failed = msg == null || msg.contains('失败');
    _toast(msg == null || msg.isEmpty ? '未开启云同步' : msg, ok: !failed);
    if (mounted) setState(() {});
  }

  Widget _header(Store store, String symbol, Summary s, List<Record> visible) {
    final ledgerName = store.state.ledger.isEmpty ? '默认账本' : store.state.ledger;
    return Container(
      padding: EdgeInsets.fromLTRB(16, 10, 16, 10),
      color: pal.bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_selectMode)
            _selectBar(store, visible)
          else
            // 顶部留白与其它 Tab 对齐：页名小标签已去掉，右侧由全局悬浮头像占据。
            // 保留等高占位，保证 34 号大标题与其它四页齐平。
            const SizedBox(height: 48),
          const SizedBox(height: 8),
          Row(
            children: [
              Flexible(
                child: Text(ledgerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                        color: pal.label)),
              ),
              const SizedBox(width: 2),
              // 点标题旁的切换按钮打开账本选择（对齐 iOS 标题附属控件）
              GestureDetector(
                key: const Key('ledger-switch'),
                onTap: _switchLedger,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Icon(Icons.swap_horiz, size: 19, color: pal.secondary),
                ),
              ),
              // 待到账入口：标题右侧，带在途笔数角标
              _arrivalsPill(),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _queryCtl,
            onChanged: (_) {
              _queryDebounce?.cancel();
              _queryDebounce = Timer(const Duration(milliseconds: 150), () {
                _queryDebounce = null;
                _visibleLimit = _recordPageSize;
                if (mounted) setState(() {});
              });
            },
            decoration: InputDecoration(
              hintText: '搜索账单、备注',
              prefixIcon: Icon(Icons.search, size: 18, color: pal.secondary),
              isDense: true,
              filled: true,
              fillColor: pal.surfaceAlt,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              // 月份导航：左箭头 + 月份 + 右箭头做成一个紧凑整体（对齐 Web .month-title）
              // 整组吃掉剩余空间并等比缩小，两个箭头始终紧贴在月份文字两侧
              Expanded(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: FittedBox(
                        alignment: Alignment.centerLeft,
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            _monthArrow(
                                Icons.chevron_left,
                                () => setState(() {
                                      _month = shiftMonth(_month, -1);
                                      _selectedDay = null;
                                      _visibleLimit = _recordPageSize;
                                    })),
                            const SizedBox(width: 2),
                            Text(monthLabel(_month),
                                maxLines: 1,
                                softWrap: false,
                                style: const TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.w700)),
                            const SizedBox(width: 2),
                            _monthArrow(
                                Icons.chevron_right,
                                () => setState(() {
                                      _month = shiftMonth(_month, 1);
                                      _selectedDay = null;
                                      _visibleLimit = _recordPageSize;
                                    })),
                          ],
                        ),
                      ),
                    ),
                    // 「本月」快捷按钮：对齐 Web（month !== currentMonth 才显示）——
                    // 当月隐藏、非当月显示；隐藏时仍保留等宽占位，筛选/收支日历位置不跳动。
                    const SizedBox(width: 6),
                    Visibility(
                      key: const Key('today-chip'),
                      visible: _month != nowMonth(),
                      maintainSize: true,
                      maintainAnimation: true,
                      maintainState: true,
                      child: GestureDetector(
                        onTap: () => setState(() {
                          _month = nowMonth();
                          _selectedDay = null;
                          _visibleLimit = _recordPageSize;
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: pal.tint.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: pal.tint),
                          ),
                          child: Text(tr('本月'),
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: pal.tint)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // 右侧按钮组：筛选 + 收支日历固定贴右，位置/大小不随月份变化
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _pill(Icons.filter_list, '筛选', _openFilter,
                      active: _filter != null || _adv.count > 0),
                  const SizedBox(width: 6),
                  _pill(Icons.calendar_month_outlined, '收支日历', () {
                    setState(() {
                      _calendar = !_calendar;
                      // 关闭日历时清掉选中的日期：否则普通列表顶部会残留
                      // 「xx-xx 清除」筛选条，而列表仍是整月数据，二者对不上。
                      if (!_calendar) _selectedDay = null;
                    });
                  }, active: _calendar),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          _summaryCard(store, symbol, s),
          const SizedBox(height: 12),
          _typeFilters(),
        ],
      ),
    );
  }

  Widget _typeFilters() {
    const options = <(String, String?)>[
      ('全部', null),
      ('支出', 'expense'),
      ('收入', 'income'),
      ('转账', 'transfer'),
    ];
    // iOS 分段控件：等宽整行贴合汇总卡，未选中项不再各自悬浮成白色胶囊；
    // 选中项用白色滑块 + 极淡投影，深色模式用系统浅灰滑块。
    final dark = isDarkPalette;
    final thumb = dark ? const Color(0xFF636366) : pal.surface;
    return Container(
      height: 36,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: pal.track,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          for (final option in options)
            Expanded(
              child: Semantics(
                button: true,
                selected: _filter == option.$2,
                label: '筛选${option.$1}',
                child: GestureDetector(
                  key: ValueKey('bill-type-${option.$2 ?? 'all'}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _filter = option.$2),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOut,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _filter == option.$2 ? thumb : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: _filter == option.$2 && !dark
                          ? const [
                              BoxShadow(
                                color: Color(0x14000000),
                                blurRadius: 4,
                                offset: Offset(0, 1),
                              ),
                            ]
                          : null,
                    ),
                    child: Text(option.$1,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: _filter == option.$2
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: _filter == option.$2
                              ? (dark ? Colors.white : pal.label)
                              : pal.secondary,
                        )),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 多选工具条：已选数量 / 全选 / 删除 / 取消
  Widget _selectBar(Store store, List<Record> visible) {
    final allSelected =
        visible.isNotEmpty && visible.every((r) => _selected.contains(r.id));
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          GestureDetector(
            onTap: _exitSelect,
            behavior: HitTestBehavior.opaque,
            child: Icon(Icons.close, size: 21, color: pal.secondary),
          ),
          const SizedBox(width: 10),
          Text('已选 ${_selected.length} 项',
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w600, color: pal.label)),
          const Spacer(),
          _miniAction(allSelected ? '取消全选' : '全选', () {
            setState(() {
              if (allSelected) {
                _selected.clear();
              } else {
                _selected
                  ..clear()
                  ..addAll(visible.map((r) => r.id));
              }
            });
          }),
          const SizedBox(width: 8),
          _miniAction('编辑', () => _editSelected(store)),
          const SizedBox(width: 8),
          _miniAction('删除', () => _deleteSelected(store), danger: true),
          // 右上角悬浮头像的避让位
          const SizedBox(width: 46),
        ],
      ),
    );
  }

  Widget _miniAction(String label, VoidCallback onTap, {bool danger = false}) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: danger ? pal.redSoft : pal.surface,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: danger ? pal.red : pal.tint)),
      ),
    );
  }

  Future<void> _deleteSelected(Store store) async {
    final visible = _records(store);
    final targets = visible.where((r) => _selected.contains(r.id)).toList();
    // 自动生成的退款/报销收入不能单独删除，需在原账单里撤销
    final deletable = targets
        .where((r) =>
            (r.linkId ?? '').isEmpty &&
            r.raw['stockPnl'] != true &&
            r.extra['stockPnl'] != true)
        .toList();
    final skipped = targets.length - deletable.length;
    if (deletable.isEmpty) {
      _toast('选中的是自动生成的退款收入，请到原账单里撤销', ok: false);
      return;
    }
    final purchaseCount =
        deletable.where((r) => r.benefitRole == 'purchase').length;
    final ok = await askConfirm(
      context,
      '删除 ${deletable.length} 笔账单？',
      skipped > 0
          ? '其中 $skipped 笔自动生成的退款收入无法删除，会跳过。删除后不可恢复。'
          : (purchaseCount > 0
              ? '包含 $purchaseCount 笔券包购买账单：删除后账户余额同步退回，券包保留但购买登记解除。'
              : '删除后不可恢复；账户余额同步还原。'),
      okText: '删除',
    );
    if (ok != true) return;
    var deleted = 0;
    final failed = <String>[];
    final removed = <Map<String, dynamic>>[];
    for (final r in deletable) {
      // 删除前留一份 raw 快照，供 SnackBar 即时撤销还原
      final raw = Map<String, dynamic>.from(r.raw);
      // deleteRecord 在封账账本返回 false：必须如实统计，不能一律提示「已删除」。
      if (store.deleteRecord(r.id)) {
        deleted++;
        removed.add(raw);
      } else {
        failed.add(r.id);
      }
    }
    widget.controller.commit();
    resetAllSwipes();
    if (!mounted) return;
    setState(() {
      _selectMode = failed.isNotEmpty;
      _selected
        ..clear()
        ..addAll(failed);
    });
    if (failed.isEmpty) {
      _showUndo('已删除 $deleted 笔', removed);
    } else {
      _toast('已删除 $deleted 笔，$failed.length 笔位于已封账账本未删除', ok: false);
    }
  }

  /// 删除后的即时撤销条：把原始账单放回并恢复余额影响。
  void _showUndo(String msg, List<Map<String, dynamic>> raws) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) {
      _toast(msg);
      return;
    }
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(msg),
      duration: const Duration(seconds: 6),
      action: SnackBarAction(
        label: '撤销',
        onPressed: () {
          final store = widget.controller.store;
          if (store == null) return;
          var n = 0;
          for (final raw in raws) {
            if (store.restoreDeletedRecord(raw)) n++;
          }
          widget.controller.commit();
          if (mounted) setState(() {});
          _toast('已撤销删除 $n 笔');
        },
      ),
    ));
  }

  Widget _summaryCard(Store store, String symbol, Summary s) {
    final monthlyBudget = store.state.budget.monthly;
    // 与预算管理页 / 我的页 / 预算提醒共用同一口径
    final budgetUsed = store.monthBudgetSpend(_month);
    final hide = store.state.hideAmounts;

    final labels = ['总支出', '月结余'];
    final values = [
      symbol + fmtMoney(s.expense),
      '${s.balance < 0 ? '-' : ''}$symbol${fmtMoney(s.balance.abs())}',
    ];
    final colors = [pal.red, pal.green];
    if (_sumMetric < 0 || _sumMetric >= labels.length) _sumMetric = 0;
    final showBudget = store.state.settings.budgetEnabled;
    final pages = showBudget ? 2 : 1;

    Widget metricPage() => Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                        color: colors[_sumMetric], shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 6),
                  Text(labels[_sumMetric],
                      style: TextStyle(fontSize: 12, color: pal.secondary)),
                  const Spacer(),
                  GestureDetector(
                    onTap: () => setState(
                        () => _sumMetric = (_sumMetric + 1) % labels.length),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration:
                          BoxDecoration(color: pal.bg, shape: BoxShape.circle),
                      child: Icon(Icons.swap_horiz,
                          size: 15, color: pal.secondary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Text(hide ? '****' : values[_sumMetric],
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            color: pal.label,
                            letterSpacing: -0.8,
                            fontFeatures: const [
                              FontFeature.tabularFigures()
                            ])),
                  ),
                  const SizedBox(width: 8),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(tr('收入'),
                        style: TextStyle(fontSize: 12, color: pal.secondary)),
                    const SizedBox(height: 3),
                    Text(hide ? '****' : '$symbol${fmtMoney(s.income)}',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: pal.label)),
                  ]),
                ],
              ),
            ],
          ),
        );

    Widget budgetPage() {
      final used = budgetUsed;
      final over = used > monthlyBudget;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration:
                      BoxDecoration(color: pal.tint, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
                Text(tr('总预算'),
                    style: TextStyle(fontSize: 12, color: pal.secondary)),
              ],
            ),
            const SizedBox(height: 2),
            // 金额整块可点击：跳预算管理页；右侧修改按钮单独改金额
            GestureDetector(
              onTap: () => _openBudgetManager(store),
              behavior: HitTestBehavior.opaque,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                        hide
                            ? '****'
                            : symbol + fmtMoney(monthlyBudget, decimals: 0),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.8,
                            fontFeatures: [FontFeature.tabularFigures()])),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () => _openBudgetEditSheet(store),
                    behavior: HitTestBehavior.opaque,
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration:
                          BoxDecoration(color: pal.bg, shape: BoxShape.circle),
                      child:
                          Icon(Icons.edit_outlined, size: 15, color: pal.tint),
                    ),
                  ),
                ],
              ),
            ),
            if (monthlyBudget > 0)
              GestureDetector(
                onTap: () => _openBudgetManager(store),
                behavior: HitTestBehavior.opaque,
                child: Text(
                  hide
                      ? '已用 ****'
                      : '已用 ${(used / monthlyBudget * 100).round()}% · ${over ? '超支 ${symbol}${fmtMoney(used - monthlyBudget, decimals: 0)}' : '剩 ${symbol}${fmtMoney(monthlyBudget - used, decimals: 0)}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 11, color: over ? pal.red : pal.secondary),
                ),
              )
            else
              GestureDetector(
                onTap: () => _openBudgetManager(store),
                behavior: HitTestBehavior.opaque,
                child: Text(tr('点击设置每月预算'),
                    style: TextStyle(fontSize: 11, color: pal.secondary)),
              ),
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: pal.surface,
        border: Border.all(
            color: pal.separator.withValues(alpha: 0.65), width: 0.5),
        borderRadius: BorderRadius.circular(20),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          SizedBox(
            height: 100,
            child: PageView(
              controller: _sumPageCtl,
              onPageChanged: (i) => setState(() => _sumPage = i),
              children: [metricPage(), if (showBudget) budgetPage()],
            ),
          ),
          if (pages > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < pages; i++)
                    GestureDetector(
                      onTap: () => _sumPageCtl.animateToPage(i,
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOut),
                      child: Container(
                        width: 5,
                        height: 5,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          color: _sumPage == i ? pal.tint : pal.separator,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// 月份切换箭头：与月份文字同组、比例协调（对齐 Web .month-arrow）
  Widget _monthArrow(IconData icon, VoidCallback onTap) {
    return Semantics(
      button: true,
      label: icon == Icons.chevron_left ? '上个月' : '下个月',
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 32,
          height: 44,
          child: Icon(icon, size: 19, color: pal.tint),
        ),
      ),
    );
  }

  /// 待到账汇总入口：有在途款时标题右侧显示笔数角标。
  Widget _arrivalsPill() {
    final count = buildArrivalItems(widget.controller.store!).length;
    return GestureDetector(
      key: const Key('arrivals-entry'),
      onTap: () async {
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ArrivalsPage(controller: widget.controller),
        ));
        if (mounted) setState(() {});
      },
      child: Container(
        width: 34,
        height: 28,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: pal.surfaceAlt,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Icon(Icons.hourglass_top_outlined, size: 16, color: pal.secondary),
            if (count > 0)
              Positioned(
                right: -6,
                top: -6,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: pal.red,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  constraints:
                      const BoxConstraints(minWidth: 13, minHeight: 13),
                  child: Text('$count',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 8,
                          fontWeight: FontWeight.w600,
                          color: pal.surface),
                      key: const Key('arrivals-badge')),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _pill(IconData icon, String label, VoidCallback onTap,
      {bool active = false}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? pal.tint.withValues(alpha: 0.12) : pal.surfaceAlt,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: active ? pal.tint : pal.secondary),
            const SizedBox(width: 4),
            Text(label,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                    fontSize: 12, color: active ? pal.tint : pal.label)),
          ],
        ),
      ),
    );
  }

  /// 日历视图：月历网格，每格显示当日支出/收入，点选某天筛选账单
  Widget _calendarView(Store store, List<Record> records, String symbol) {
    final parts = _month.split('-');
    final year = int.parse(parts[0]);
    final month = int.parse(parts[1]);
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final weekStart = store.state.settings.weekStart;
    final firstWeekday = DateTime(year, month, 1).weekday; // 1=周一 ... 7=周日
    final leading = weekStart == 1 ? firstWeekday - 1 : firstWeekday % 7;
    final headers = weekStart == 1
        ? ['一', '二', '三', '四', '五', '六', '日']
        : ['日', '一', '二', '三', '四', '五', '六'];

    final dayTotals = <String, Map<String, double>>{};
    final daysWithBills = <String>{};
    for (final r in records) {
      if (r.date.length < 10) continue;
      final key = r.date.substring(0, 10);
      daysWithBills.add(key);
      final t =
          dayTotals.putIfAbsent(key, () => {'expense': 0.0, 'income': 0.0});
      final base = store.baseOf(r);
      if (r.type == 'expense') {
        t['expense'] = t['expense']! + base;
      } else if (r.type == 'income') {
        t['income'] = t['income']! + base;
      }
    }
    final todayKey = nowMonth() == _month ? todayDateKey() : '';

    final cells = <Widget>[];
    for (var i = 0; i < leading; i++) {
      cells.add(const SizedBox.shrink());
    }
    for (var d = 1; d <= daysInMonth; d++) {
      final key = '$_month-${d.toString().padLeft(2, '0')}';
      final t = dayTotals[key] ?? {'expense': 0.0, 'income': 0.0};
      final isToday = key == todayKey;
      final isSelected = key == _selectedDay;
      cells.add(GestureDetector(
        onTap: () => setState(() => _selectedDay = isSelected ? null : key),
        child: Container(
          margin: const EdgeInsets.all(1.5),
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          decoration: BoxDecoration(
            color: isSelected
                ? pal.tint.withValues(alpha: 0.12)
                : (isToday ? pal.bg : Colors.transparent),
            borderRadius: BorderRadius.circular(8),
            border: isSelected ? Border.all(color: pal.tint) : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$d',
                  style: TextStyle(
                    fontSize: 12,
                    color: isSelected ? pal.tint : pal.label,
                    fontWeight: isToday ? FontWeight.w700 : FontWeight.w400,
                  )),
              if (t['expense']! > 0)
                Text(
                    store.state.hideAmounts
                        ? '****'
                        : '-${_compact(t['expense']!)}',
                    maxLines: 1,
                    style: TextStyle(fontSize: 9, color: pal.red)),
              if (t['income']! > 0)
                Text(
                    store.state.hideAmounts
                        ? '****'
                        : '+${_compact(t['income']!)}',
                    maxLines: 1,
                    style: TextStyle(fontSize: 9, color: pal.green)),
              // 当天有账单但没有收支金额（转账 / 不计收支的系统账单）时给一个小圆点，
              // 避免用户以为这天没有账单。
              if (t['expense']! <= 0 &&
                  t['income']! <= 0 &&
                  daysWithBills.contains(key))
                Container(
                  width: 4,
                  height: 4,
                  margin: const EdgeInsets.only(top: 3),
                  decoration: BoxDecoration(
                    color: pal.tertiary,
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        ),
      ));
    }
    while (cells.length % 7 != 0) {
      cells.add(const SizedBox.shrink());
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
      decoration: BoxDecoration(
          color: pal.surface, borderRadius: BorderRadius.circular(kRadiusCard)),
      child: Column(
        children: [
          Row(
            children: headers
                .map((w) => Expanded(
                    child: Center(
                        child: Text(w,
                            style: TextStyle(
                                fontSize: 11, color: pal.secondary)))))
                .toList(),
          ),
          const SizedBox(height: 8),
          Table(
            defaultColumnWidth: const FlexColumnWidth(),
            children: [
              for (var r = 0; r < cells.length / 7; r++)
                TableRow(children: [
                  for (var c = 0; c < 7; c++) cells[r * 7 + c],
                ]),
            ],
          ),
        ],
      ),
    );
  }

  String _compact(double v) {
    if (v >= 10000) return '${(v / 10000).toStringAsFixed(1)}w';
    if (v >= 1000) return '${(v / 1000).toStringAsFixed(1)}k';
    return v.toStringAsFixed(0);
  }

  Widget _filterChips(Store store) {
    final chips = <Widget>[];
    if (_selectedDay != null) {
      chips.add(_chip('${_selectedDay!.substring(5)} 清除',
          () => setState(() => _selectedDay = null)));
    }
    if (_filter != null) {
      final label =
          {'expense': '支出', 'income': '收入', 'transfer': '转账'}[_filter] ?? '全部';
      chips.add(_chip('$label 清除', () => setState(() => _filter = null)));
    }
    if (_adv.accountId.isNotEmpty) {
      final acc = store.account(_adv.accountId);
      chips.add(_chip('${acc?.name ?? '账户'} 清除', () {
        setState(() => _adv.accountId = '');
      }));
    }
    if (_adv.catId.isNotEmpty) {
      final cat = store.category(_adv.catId);
      chips.add(_chip('${cat?.name ?? '分类'} 清除', () {
        setState(() => _adv.catId = '');
      }));
    }
    if (_adv.tagId.isNotEmpty) {
      final tag = store.tag(_adv.tagId);
      chips.add(_chip('${tag?.name ?? '标签'} 清除', () {
        setState(() => _adv.tagId = '');
      }));
    }
    if (_queryCtl.text.trim().isNotEmpty) {
      chips.add(_chip('搜索 清除', () {
        _queryDebounce?.cancel();
        _queryCtl.clear();
        setState(() {});
      }));
    }
    if (chips.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(
        spacing: 6,
        children: [
          ...chips,
          _chip('清除全部', _clearAll, tint: true),
        ],
      ),
    );
  }

  Widget _chip(String label, VoidCallback onTap, {bool tint = false}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: tint ? pal.tint : pal.tint.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(label,
            style:
                TextStyle(fontSize: 11, color: tint ? Colors.white : pal.tint)),
      ),
    );
  }

  void _clearAll() {
    _queryDebounce?.cancel();
    setState(() {
      _filter = null;
      _adv.clear();
      _selectedDay = null;
      _queryCtl.clear();
      _visibleLimit = _recordPageSize;
    });
  }

  void _switchLedger() {
    final store = widget.controller.store;
    if (store == null) return;
    showAppSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(
              builder: (ctx, setSheet) {
                final current = store.state.ledger;
                final ledgers = store.state.ledgers;
                return SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 14, 8, 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(tr('选择账本'),
                                      style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                          color: pal.label)),
                                  const SizedBox(height: 2),
                                  Text(tr('切换后账单、统计都只算这个账本'),
                                      style: TextStyle(
                                          fontSize: 11.5,
                                          color: pal.secondary)),
                                ],
                              ),
                            ),
                            closeButton(() => Navigator.pop(ctx)),
                          ],
                        ),
                      ),
                      Flexible(
                        child: ListView(
                          shrinkWrap: true,
                          padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
                          children: [
                            // 对齐 Web openLedgerSheet：选择账本弹层是干净的纯切换列表，
                            // 删除/重命名/封账统一放在「账本管理」页，避免红块与对勾叠加。
                            for (final l in ledgers)
                              optionRow(
                                icon: Icons.menu_book_outlined,
                                iconColor: pal.tint,
                                title: l.name,
                                sub: '${store.ledgerCount(l.name)} 笔记录'
                                    '${l.name == current ? ' · 当前账本' : ''}'
                                    '${l.closed == true ? ' · 已封账' : ''}',
                                onTap: () {
                                  if (l.name != current) {
                                    store.setLedger(l.name);
                                    widget.controller.commit();
                                  }
                                  Navigator.pop(ctx);
                                },
                                right: l.name == current
                                    ? Icon(Icons.check_circle,
                                        size: 18, color: pal.tint)
                                    : Icon(Icons.chevron_right,
                                        size: 14, color: pal.chevron),
                              ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
                        child: Row(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                onTap: () => Navigator.pop(ctx),
                                child: Container(
                                  height: 46,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                      color: pal.surfaceAlt,
                                      borderRadius: BorderRadius.circular(14)),
                                  child: Text(tr('取消'),
                                      style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: pal.label)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                                child: primaryButton('新建账本',
                                    () => _createLedger(ctx, setSheet))),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ));
  }

  /// 在切换弹层里直接新建账本（对齐 Web：建完不自动切换，继续使用当前账本）
  Future<void> _createLedger(
      BuildContext sheetCtx, StateSetter setSheet) async {
    final store = widget.controller.store;
    if (store == null) return;
    var draft = '';
    while (true) {
      final v =
          await askText(context, '新建账本', draft, hint: '例如：旅行账本', maxLength: 12);
      if (v == null) return;
      final nm = v.trim();
      if (nm.isEmpty) return;
      final l = store.addLedger(nm);
      if (l == null) {
        // 重名：带着输入内容再问一次，避免用户在弹层里反复点
        _toast('「$nm」已存在，换个名字', ok: false);
        draft = nm;
        continue;
      }
      // 关键：不 setLedger、不关闭弹层——保持当前账本继续选用，
      // 只把新账本追加进列表并停留在弹层（与 Web createLedger 一致）
      widget.controller.commit();
      if (sheetCtx.mounted) setSheet(() {});
      _toast('已创建「${l.name}」，当前仍使用原账本');
      return;
    }
  }

  void _toast(String text, {bool? ok}) {
    if (!mounted) return;
    showAppToast(context, text, ok: ok);
  }

  void _openFilter() {
    final store = widget.controller.store;
    if (store == null) return;
    // 弹层是独立路由：外层 setState 只重建背后的列表，不会重建弹层本身。
    // 用 StatefulBuilder 让弹层自己管理选中态重建，点选才能即时高亮（对齐 Web）。
    final minCtl = TextEditingController(text: _adv.min);
    final maxCtl = TextEditingController(text: _adv.max);
    showAppSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(
              builder: (ctx, setSheet) => SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Text(tr('筛选账单'),
                              style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                  color: pal.label)),
                          const Spacer(),
                          GestureDetector(
                            onTap: () => Navigator.pop(ctx),
                            behavior: HitTestBehavior.opaque,
                            child: Container(
                              width: 30,
                              height: 30,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                  color: pal.surfaceAlt,
                                  shape: BoxShape.circle),
                              child: Icon(Icons.close,
                                  size: 16, color: pal.secondary),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      // 类型
                      _filterSection(
                          '收支类型',
                          [
                            ('全部', null),
                            ('支出', 'expense'),
                            ('收入', 'income'),
                            ('转账', 'transfer'),
                          ]
                              .map((o) => (
                                    label: o.$1,
                                    selected: _filter == o.$2,
                                    onTap: () {
                                      setSheet(() => _filter = o.$2);
                                      setState(() {}); // 背后列表同步刷新
                                    },
                                  ))
                              .toList()),
                      const SizedBox(height: 14),
                      // 账户
                      _filterSection(
                          '账户',
                          [
                            ('全部', ''),
                            ...store.state.accounts
                                .where((a) => !a.hidden)
                                .map((a) => (a.displayName, a.id)),
                          ]
                              .map((o) => (
                                    label: o.$1,
                                    selected: _adv.accountId == o.$2,
                                    onTap: () {
                                      setSheet(() => _adv.accountId = o.$2);
                                      setState(() {});
                                    },
                                  ))
                              .toList()),
                      const SizedBox(height: 14),
                      // 分类
                      _filterSection(
                          '分类',
                          [
                            ('全部', ''),
                            ...store.state.categories
                                .where((c) =>
                                    c.parentId == null || c.parentId!.isEmpty)
                                .map((c) => (c.name, c.id)),
                          ]
                              .map((o) => (
                                    label: o.$1,
                                    selected: _adv.catId == o.$2,
                                    onTap: () {
                                      setSheet(() => _adv.catId = o.$2);
                                      setState(() {});
                                    },
                                  ))
                              .toList()),
                      const SizedBox(height: 14),
                      // 标签
                      if (store.state.tags.isNotEmpty)
                        _filterSection(
                            '标签',
                            [
                              ('全部', ''),
                              ...store.state.tags.map((t) => (t.name, t.id)),
                            ]
                                .map((o) => (
                                      label: o.$1,
                                      selected: _adv.tagId == o.$2,
                                      onTap: () {
                                        setSheet(() => _adv.tagId = o.$2);
                                        setState(() {});
                                      },
                                    ))
                                .toList()),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: minCtl,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: '最小金额',
                                isDense: true,
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10)),
                              ),
                              onChanged: (v) => _adv.min = v,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: maxCtl,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: '最大金额',
                                isDense: true,
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10)),
                              ),
                              onChanged: (v) => _adv.max = v,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          TextButton(
                            onPressed: () {
                              setSheet(() {
                                _filter = null;
                                _adv.clear();
                              });
                              minCtl.clear();
                              maxCtl.clear();
                              setState(() {});
                              Navigator.pop(ctx);
                            },
                            child: Text(tr('清除'),
                                style: TextStyle(color: pal.red)),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton(
                              onPressed: () {
                                setState(() {});
                                Navigator.pop(ctx);
                              },
                              child: Text(tr('完成')),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ));
  }

  Widget _filterSection(String title,
      List<({String label, bool selected, VoidCallback onTap})> items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: TextStyle(fontSize: 12, color: pal.secondary)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: items
              .map((it) => GestureDetector(
                    onTap: it.onTap,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: it.selected
                            ? pal.tint.withValues(alpha: 0.14)
                            : pal.surfaceAlt,
                        borderRadius: BorderRadius.circular(kRadiusChip),
                        border: Border.all(
                            color: it.selected
                                ? pal.tint.withValues(alpha: 0.3)
                                : Colors.transparent),
                      ),
                      child: Text(it.label,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: it.selected
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: it.selected ? pal.tint : pal.label)),
                    ),
                  ))
              .toList(),
        ),
      ],
    );
  }

  /// 点击总预算金额区域：跳转到预算管理页（与「我的 → 预算管理」同一数据源）
  void _openBudgetManager(Store store) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => BudgetPage(controller: widget.controller),
    ));
  }

  /// 金额旁修改按钮：改金额后统一走 setBudgetMonthly，自动开启预算开关并全局同步
  void _openBudgetEditSheet(Store store) {
    final ctl = TextEditingController(text: '${store.state.budget.monthly}');
    showAppSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                    20, 16, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(tr('修改每月总预算'),
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text(tr('修改后同步到预算管理与「我的」'),
                        style: TextStyle(fontSize: 11, color: pal.secondary)),
                    const SizedBox(height: 14),
                    TextField(
                      controller: ctl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: '每月预算',
                        prefixText: '¥ ',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: () {
                        final v = double.tryParse(ctl.text) ?? 0;
                        store.setBudgetMonthly(v < 0 ? 0 : v);
                        widget.controller.commit();
                        Navigator.pop(ctx);
                      },
                      child: Text(tr('保存')),
                    ),
                  ],
                ),
              ),
            ));
  }

  Widget _dayBlock(
    Store store,
    String symbol,
    String day,
    List<Record> list, {
    required Set<String> pendingParentIds,
    required Set<String> hasCompanionIds,
    required List<Tag> tags,
  }) {
    // 每日汇总按收支口径统计，余额调整 / 账户创建这类系统账单不计入
    final daySum = store.summaryOf(list);
    final dayExpense = daySum.expense;
    final dayIncome = daySum.income;
    final folded = _collapsedDays.contains(day);
    // 日期固定列宽，保证「周四/周三」等星期文字左侧对齐
    final dayText = dayLabel(day);
    final gap = dayText.indexOf(' ');
    final datePart = gap > 0 ? dayText.substring(0, gap) : dayText;
    final weekPart = gap > 0 ? dayText.substring(gap + 1) : '';
    // 列宽随系统字号缩放。文字固定字号 + 省略号，不再靠 FittedBox 缩放，
    // 因此位数/字数不同也不会让字号忽大忽小；过长金额只省略、不缩小。
    final scaler = MediaQuery.textScalerOf(context);
    final dateColWidth = scaler.scale(64);
    // 支出 / 收入各占固定宽列，金额位数变化不会让「收入」左右跳动
    final amountColWidth = scaler.scale(92);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () {
            setState(() {
              if (folded) {
                _collapsedDays.remove(day);
              } else {
                _collapsedDays.add(day);
              }
            });
            _persistCollapsedDays();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 16, 4, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              // 左侧日期、右侧汇总各占自然宽度，剩余空间放到中间，
              // 避免两者平分宽度导致汇总停在中间而不是贴右。
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // 日期靠左：固定字号，不随内容多少缩放
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: dateColWidth,
                        child: Text(datePart,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: pal.label,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ])),
                      ),
                      if (weekPart.isNotEmpty)
                        Text(weekPart,
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: pal.label)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // 支出、收入各自独立统计，同一条汇总行展示；固定字号不随金额位数缩放
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // 固定宽列 + 右对齐：金额位数变化也不会带动另一列位移
                    if (dayExpense > 0)
                      SizedBox(
                        width: amountColWidth,
                        child: Text('支出: $symbol${fmtMoney(dayExpense)}',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: pal.red,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ])),
                      ),
                    if (dayIncome > 0)
                      SizedBox(
                        width: amountColWidth,
                        child: Text('收入: $symbol${fmtMoney(dayIncome)}',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: pal.posGreen,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ])),
                      ),
                    const SizedBox(width: 4),
                    Icon(
                        folded
                            ? Icons.keyboard_arrow_down
                            : Icons.keyboard_arrow_up,
                        size: 16,
                        color: pal.secondary),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (!folded)
          for (final r in list)
            _recordRow(store, r,
                pendingParentIds: pendingParentIds,
                hasCompanionIds: hasCompanionIds,
                tags: tags),
      ],
    );
  }

  Widget _recordRow(
    Store store,
    Record r, {
    required Set<String> pendingParentIds,
    required Set<String> hasCompanionIds,
    required List<Tag> tags,
  }) {
    // 名称 / 图标 / 颜色统一走 recordFace（余额调整、账户创建三处一致）
    final face = recordFace(store, r);
    final catName = face.name;
    final acc = store.account(r.accountId);
    // 金额按原币显示（对齐 Web moneyIn），避免外币账单折算金额配原币符号
    final amount = r.amount;
    final isTransfer = r.type == 'transfer';
    final isDiscount = r.isDiscount;
    final sign =
        isDiscount ? '+' : (r.type == 'income' ? '+' : (isTransfer ? '' : '-'));
    final amountColor = isDiscount
        ? pal.posGreen
        : (r.type == 'income'
            ? pal.posGreen
            : (isTransfer ? pal.secondary : pal.red));
    final symbol = symbolOf(r.currency);
    final time = r.date.length > 10 ? r.date.substring(11, 16) : '';
    // 标签 / 从属关系由 build 一次预计算后传入，避免每行都全量重建整个账单表。
    // 先把该行的标签 id 收成 Set，tags 列表是全量标签，contains走 Set 才是 O(1)。
    final rowTagIds = r.tagIds.toSet();
    final rowTags = tags.where((t) => rowTagIds.contains(t.id)).toList();
    // 从属账单（优惠 / 手续费）跟随主单到账状态：主单未到账时标注关联
    final parentPending =
        r.companionOf != null && pendingParentIds.contains(r.companionOf);
    final subParts = [
      if (time.isNotEmpty) time,
      if (catName.isNotEmpty && r.note.isEmpty) catName,
      if ((r.type == 'expense' || r.type == 'income') &&
          r.pendingSettlement &&
          r.settlementExpectedAt.isNotEmpty)
        '预计 ${r.settlementExpectedAt} 入账',
      if (parentPending) '随主单到账后计入',
    ];
    final selected = _selected.contains(r.id);
    final Widget body = Container(
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: BorderRadius.circular(kRadiusTile),
        border: _selectMode
            ? Border.all(color: selected ? pal.tint : pal.separator)
            : null,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_selectMode)
              Padding(
                padding: const EdgeInsets.only(top: 11, right: 8),
                child: Icon(
                  selected ? Icons.check_circle : Icons.radio_button_unchecked,
                  size: 20,
                  color: selected ? pal.tint : pal.chevron,
                ),
              ),
            iconTile(
                icon: face.icon,
                fallback: catName.isEmpty ? (isTransfer ? '转' : '其') : catName,
                color: face.color,
                size: 42,
                radius: 11),
            SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          r.note.isEmpty
                              ? (catName.isEmpty
                                  ? (isTransfer ? '转账' : '未命名')
                                  : catName)
                              : r.note,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w400),
                        ),
                      ),
                      if (r.refunded) ...[
                        SizedBox(width: 6),
                        Text(tr('已退款'),
                            style:
                                TextStyle(fontSize: 10, color: pal.secondary)),
                      ],
                      if (r.raw['aaId'] != null &&
                          r.companionOf == null &&
                          r.raw['aaTransfer'] != true &&
                          r.raw['aaPay'] != true) ...[
                        SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                              color: pal.tint.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(4)),
                          child: Text('AA',
                              style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: pal.tint)),
                        ),
                      ],
                      if (parentPending) ...[
                        SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                              color: pal.orange.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(4)),
                          child: Text(tr('随主单待到账'),
                              style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: pal.orange)),
                        ),
                      ],
                      if (r.type == 'transfer' && r.pendingTransfer) ...[
                        SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                              color: pal.orange.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(4)),
                          child: Text(tr('待到账'),
                              style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: pal.orange)),
                        ),
                      ],
                      if ((r.type == 'expense' || r.type == 'income') &&
                          r.pendingSettlement) ...[
                        SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                              color: pal.orange.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(4)),
                          child: Text(tr('待入账'),
                              style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: pal.orange)),
                        ),
                      ],
                    ],
                  ),
                  SizedBox(height: 3),
                  Text(
                    isTransfer
                        ? '${time.isEmpty ? '' : '$time · '}${acc?.displayName ?? ''} → ${store.account(r.toAccountId)?.displayName ?? ''}'
                            '${r.raw['xborder'] == true && store.crossBorderRateOf(r) > 0 ? ' · 汇率 ${store.crossBorderRateOf(r).toStringAsFixed(4)}' : ''}'
                            '${r.pendingTransfer ? ' · 待到账${r.transferArrivedAmount > 0 ? ' 已到 ${symbolOf(r.toCurrency ?? r.currency)}${fmtMoney(r.transferArrivedAmount)}' : ''}${r.transferExpectedAt.isEmpty ? '' : ' ${r.transferExpectedAt}'}' : ''}'
                        : subParts.join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: pal.secondary),
                  ),
                  if (r.cashbackAmount > 0) ...[
                    SizedBox(height: 3),
                    Text('返现 +$symbol${fmtMoney(r.cashbackAmount)}',
                        style: TextStyle(fontSize: 10.5, color: pal.green)),
                  ],
                  if (r.rcPoints > 0) ...[
                    SizedBox(height: 3),
                    // 积分口径与账单详情「总积分」、积分总览、外部流水统一：
                    // 一律显示可入账的整数分（rcPostPoints），不再显示精确小数。
                    Text(
                        '积分 +${fmtMoney(r.rcPostPoints, decimals: 0)} 分'
                        ' · ${r.rcRate}%'
                        '${r.rcSubCurrency == 'CNY' ? '（CN RC）' : '（HK RC）'}'
                        '${r.rcStatus == 'posted' ? '' : ' · 待手动到账'}',
                        style: TextStyle(fontSize: 10.5, color: pal.orange)),
                  ],
                  // 手续费 / 优惠：支出类会拆成独立账单，这里只在没有独立账单时
                  // （如转账）直接标在原账单行上，避免重复显示
                  if (!hasCompanionIds.contains(r.id) &&
                      (r.fee > 0 || r.discount > 0)) ...[
                    SizedBox(height: 3),
                    Text(
                        [
                          if (r.fee > 0) '手续费 $symbol${fmtMoney(r.fee)}',
                          if (r.discount > 0)
                            '优惠 -$symbol${fmtMoney(r.discount)}',
                        ].join(' · '),
                        style: TextStyle(fontSize: 10.5, color: pal.secondary)),
                  ],
                  if (rowTags.isNotEmpty) ...[
                    SizedBox(height: 5),
                    Wrap(
                      spacing: 4,
                      children: [
                        for (final t in rowTags.take(2))
                          tagChip(t.name, t.color),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '$sign$symbol${fmtMoney(amount)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: amountColor,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    r.currency != store.baseCurrency()
                        ? '${acc?.name ?? ''} · 折合${symbolOf(store.baseCurrency())}${fmtMoney(store.baseOf(r))}'
                        : (acc?.name ?? ''),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: pal.secondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      child: _selectMode
          ? GestureDetector(
              onTap: () => _toggleSelect(r.id),
              behavior: HitTestBehavior.opaque,
              child: body,
            )
          : SwipeActions(
              onTap: () => _openDetail(store, r),
              onLongPress: () => _enterSelect(r),
              actions: _rowActions(store, r),
              leftActions: _leftRowActions(store, r),
              child: body,
            ),
    );
  }

  /// 账单行右滑操作：复制（对齐 Web 版 rec-acts-left）。
  /// 转账账单也可复制：_copyRecord 已携带 toAccountId / toCurrency / toAmount，
  /// 复制后仍是一笔完整转账。
  List<SwipeAct> _leftRowActions(Store store, Record r) {
    return [
      SwipeAct(
        label: '复制',
        icon: Icons.copy_outlined,
        color: pal.tint,
        onTap: () => _copyRecord(store, r),
      ),
    ];
  }

  String _todayIso() {
    final n = DateTime.now();
    String p(int v) => v.toString().padLeft(2, '0');
    return '${n.year}-${p(n.month)}-${p(n.day)}T${p(n.hour)}:${p(n.minute)}';
  }

  /// 复制一笔账单，记到今天（对齐 Web 版 App.copyRecord）
  void _copyRecord(Store store, Record r) {
    if ((r.linkId ?? '').isNotEmpty) {
      _toast('退款/报销收入不能复制为普通账单', ok: false);
      return;
    }
    final extra = <String, dynamic>{};
    if (r.extra['repayment'] == true) {
      extra['repayment'] = true;
      extra['creditAccountId'] = r.extra['creditAccountId'];
    }
    store.addRecord({
      'type': r.type,
      'amount': r.amount,
      'currency': r.currency,
      'catId': r.catId,
      'accountId': r.accountId,
      'toAccountId': r.toAccountId,
      'toCurrency': r.toCurrency,
      if (r.type == 'transfer' && r.toAmountManual) 'toAmount': r.toAmount,
      if (r.type == 'transfer') 'feeSide': r.raw['feeSide'] ?? 'to',
      if (r.type == 'transfer')
        'discountSide': r.raw['discountSide'] ?? r.raw['feeSide'] ?? 'to',
      'note': r.note,
      'date': _todayIso(),
      'photo': r.photo,
      'fee': r.fee,
      'discount': r.discount,
      'tagIds': r.tagIds,
      'ledger': r.ledger,
      'excludeFromStats': r.excludeFromStats,
      'excludeFromBudget': r.excludeFromBudget,
      if (extra.isNotEmpty) 'extra': extra,
    });
    widget.controller.commit();
    if (mounted) setState(() {});
    _toast('已复制一笔 · 记到今天');
  }

  /// 账单行左滑操作：报销入账（支出退款 / 报销统一入口；收入、转账为延时到账）/ 编辑 / 删除
  List<SwipeAct> _rowActions(Store store, Record r) {
    // 股票当日盈亏由系统自动生成，不允许编辑 / 删除
    if (r.raw['stockPnl'] == true || r.extra['stockPnl'] == true) {
      return const <SwipeAct>[];
    }
    // RC 积分入账账单：可编辑到账积分 / 删除，改少或删除的积分自动退回未到账 RC。
    if (r.raw['rcCreditRecord'] == true) {
      return [
        SwipeAct(
          label: '改积分',
          icon: Icons.tune,
          color: pal.tint,
          onTap: () => editRcCreditPoints(context,
              controller: widget.controller, credit: r, onDone: () {
            if (mounted) setState(() {});
          }),
        ),
        SwipeAct(
          label: '删除',
          icon: Icons.delete_outline,
          color: pal.red,
          onTap: () => deleteRcCreditBill(context,
              controller: widget.controller, credit: r, onDone: () {
            if (mounted) setState(() {});
          }),
        ),
      ];
    }
    final acts = <SwipeAct>[];
    if (r.type == 'expense' && (r.refunded || r.claimStatus != 'done')) {
      acts.add(SwipeAct(
        label: r.refunded ? '取消退款' : '报销入账',
        icon: r.refunded ? Icons.undo : Icons.schedule_outlined,
        color: pal.orange,
        onTap: () async {
          if (r.refunded) {
            store.cancelRefund(r.id);
            widget.controller.commit();
            _toast('已取消退款');
          } else {
            final ok = await showArrivalSetup(context, store: store, record: r);
            if (ok) {
              widget.controller.commit();
              _toast('已标记待到账');
            }
          }
          if (mounted) setState(() {});
        },
      ));
    }
    acts.add(SwipeAct(
      label: '编辑',
      icon: Icons.edit_outlined,
      color: pal.tint,
      onTap: () async {
        await Navigator.of(context).push(MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => EditorPage(
              controller: widget.controller,
              defaultMonth: r.monthKey,
              record: r),
        ));
        if (mounted) setState(() {});
      },
    ));
    acts.add(SwipeAct(
      label: '删除',
      icon: Icons.delete_outline,
      color: pal.red,
      onTap: () async {
        if ((r.linkId ?? '').isNotEmpty) {
          final isClaim = r.catId == 'claim';
          final ok = await askConfirm(
            context,
            '删除这笔${isClaim ? '报销' : '退款'}收入？',
            '删除后原账单会退回「${isClaim ? '待报销' : '未退款'}」，账户余额同步还原。',
            okText: '删除',
          );
          if (ok != true) return;
          if (!store.deleteRecord(r.id)) {
            _toast('已封账账本中的账单不能删除', ok: false);
            return;
          }
          widget.controller.commit();
          resetAllSwipes();
          if (mounted) setState(() {});
          _toast(isClaim ? '已删除，原账单已退回待报销' : '已删除，原账单已恢复未退款');
          return;
        }
        final purchaseHint = benefitPurchaseDeleteHint(store, r);
        final ok = await askConfirm(
            context, '删除这笔账单？', purchaseHint ?? '删除后不可恢复；账户余额同步还原。',
            okText: '删除');
        if (ok != true) return;
        final raw = Map<String, dynamic>.from(r.raw);
        if (!store.deleteRecord(r.id)) {
          _toast('已封账账本中的账单不能删除', ok: false);
          return;
        }
        widget.controller.commit();
        resetAllSwipes();
        if (mounted) setState(() {});
        _showUndo(purchaseHint == null ? '已删除' : '已删除，券包购买登记已解除', [raw]);
      },
    ));
    return acts;
  }

  /// 批量编辑：只应用用户明确选择的字段，其余字段保持原值。
  /// 逐笔走 updateRecord（内部会先回退旧余额再应用新值），因此改账户后
  /// 两边的余额都能正确迁移。
  Future<void> _editSelected(Store store) async {
    final visible = _records(store);
    final targets = visible.where((r) => _selected.contains(r.id)).toList();
    if (targets.isEmpty) return;
    final res = await showAppSheet<_BatchEditResult>(
      context: context,
      builder: (_) => _BatchEditSheet(store: store, count: targets.length),
    );
    if (res == null || !mounted) return;
    if (!res.hasChange) {
      _toast('没有选择要修改的字段', ok: false);
      return;
    }
    var ok = 0;
    var fail = 0;
    for (final r in targets) {
      final input = <String, dynamic>{
        'type': r.type,
        'amount': r.amount,
        'currency': r.currency,
        'catId': r.catId,
        'accountId': r.accountId,
        if (r.type == 'transfer') 'toAccountId': r.toAccountId ?? '',
        if (r.type == 'transfer') 'toCurrency': r.toCurrency ?? '',
        if (r.type == 'transfer' && r.toAmountManual) 'toAmount': r.toAmount,
        'note': r.note,
        'date': r.date,
        'photo': r.photo,
        'fee': r.fee,
        'discount': r.discount,
        'tagIds': r.tagIds,
        'excludeFromStats': r.excludeFromStats,
        'excludeFromBudget': r.excludeFromBudget,
        'ledger': r.ledger.isEmpty ? store.state.ledger : r.ledger,
      };
      // 分类只在类型匹配时应用，避免把收入账单改成支出分类
      final cid = res.catId;
      if (cid != null) {
        final cat = store.state.categoryById[cid];
        if (cat != null && cat.type == r.type) input['catId'] = cid;
      }
      // 转账改账户会破坏转入/转出语义，批量编辑只处理收支账单
      if (res.accountId != null && r.type != 'transfer') {
        input['accountId'] = res.accountId;
      }
      if (res.ledger != null) input['ledger'] = res.ledger;
      if (res.excludeFromStats != null) {
        input['excludeFromStats'] = res.excludeFromStats;
      }
      if (res.addTagId != null && !r.tagIds.contains(res.addTagId)) {
        input['tagIds'] = [...r.tagIds, res.addTagId!];
      }
      if (store.updateRecord(r.id, input) == null) {
        fail++;
      } else {
        ok++;
      }
    }
    widget.controller.commit();
    if (!mounted) return;
    setState(() {
      if (fail == 0) {
        _selectMode = false;
        _selected.clear();
      }
    });
    _toast(
      fail == 0 ? '已编辑 $ok 笔' : '已编辑 $ok 笔，$fail 笔失败（可能位于已封账账本）',
      ok: fail == 0,
    );
  }

  Future<void> _openDetail(Store store, Record r) async {
    // 历史脏数据可能漏写 id：列表能显示但按 id 查不到详情。
    // 点开时现场补齐（幂等），保证详情随后能按新 id 正常定位。
    if (r.id.isEmpty) {
      store.repairMissingRecordIds();
      widget.controller.commit();
    }
    final id = r.id;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => RecordDetailPage(
        controller: widget.controller,
        recordId: id,
        initialRecord: r,
      ),
    ));
    if (mounted) setState(() {});
  }
}

/// 批量编辑结果：字段为 null 表示「不修改」。
class _BatchEditResult {
  final String? catId;
  final String? accountId;
  final String? ledger;
  final String? addTagId;
  final bool? excludeFromStats;

  const _BatchEditResult({
    this.catId,
    this.accountId,
    this.ledger,
    this.addTagId,
    this.excludeFromStats,
  });

  bool get hasChange =>
      catId != null ||
      accountId != null ||
      ledger != null ||
      addTagId != null ||
      excludeFromStats != null;
}

/// 批量编辑面板：可选分类 / 账户 / 账本 / 追加标签 / 不计收支。
/// 只返回用户明确改动的字段，避免把未选择的字段覆盖成空值。
class _BatchEditSheet extends StatefulWidget {
  const _BatchEditSheet({required this.store, required this.count});

  final Store store;
  final int count;

  @override
  State<_BatchEditSheet> createState() => _BatchEditSheetState();
}

class _BatchEditSheetState extends State<_BatchEditSheet> {
  String? _catId;
  String? _accId;
  String? _ledger;
  String? _tagId;
  bool? _exclude;

  @override
  Widget build(BuildContext context) {
    final st = widget.store.state;
    return SafeArea(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '批量编辑 ${widget.count} 笔',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: pal.label),
                ),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  _field('分类', _catLabel(st), () async {
                    final v = await _pick('选择分类', [
                      for (final c in st.categories)
                        (c.id, c.type == 'income' ? '${c.name}（收入）' : c.name)
                    ]);
                    if (v != null)
                      setState(() => _catId = v == '__none' ? null : v);
                  }),
                  _field('账户', _accLabel(st), () async {
                    final v = await _pick('选择账户', [
                      for (final a in st.accounts)
                        if (!a.hidden) (a.id, a.displayName)
                    ]);
                    if (v != null)
                      setState(() => _accId = v == '__none' ? null : v);
                  }),
                  _field('账本', _ledgerLabel(st), () async {
                    final v = await _pick('选择账本', [
                      for (final l in st.ledgers)
                        if (!l.closed) (l.name, l.name)
                    ]);
                    if (v != null)
                      setState(() => _ledger = v == '__none' ? null : v);
                  }),
                  _field('追加标签', _tagLabel(st), () async {
                    final v = await _pick(
                        '选择标签', [for (final t in st.tags) (t.id, t.name)]);
                    if (v != null)
                      setState(() => _tagId = v == '__none' ? null : v);
                  }),
                  _tri('计入统计', _exclude),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(
                        context,
                        _BatchEditResult(
                          catId: _catId,
                          accountId: _accId,
                          ledger: _ledger,
                          addTagId: _tagId,
                          excludeFromStats: _exclude,
                        ),
                      ),
                      child: const Text('应用'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _catLabel(IcostState st) {
    final id = _catId;
    if (id == null) return '不修改';
    for (final c in st.categories) {
      if (c.id == id) return c.name;
    }
    return '不修改';
  }

  String _accLabel(IcostState st) {
    final id = _accId;
    if (id == null) return '不修改';
    for (final a in st.accounts) {
      if (a.id == id) return a.displayName;
    }
    return '不修改';
  }

  String _ledgerLabel(IcostState st) {
    final v = _ledger;
    return v == null || v.isEmpty ? '不修改' : v;
  }

  String _tagLabel(IcostState st) {
    final id = _tagId;
    if (id == null) return '不修改';
    for (final t in st.tags) {
      if (t.id == id) return t.name;
    }
    return '不修改';
  }

  Future<String?> _pick(String title, List<(String, String)> items) {
    return showAppSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    title,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: pal.label),
                  ),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    _row('不修改', () => Navigator.pop(ctx, '__none')),
                    for (final it in items)
                      _row(it.$2, () => Navigator.pop(ctx, it.$1)),
                  ],
                ),
              ),
              const SizedBox(height: 6),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(String label, String value, VoidCallback onTap) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(
            children: [
              SizedBox(
                width: 76,
                child: Text(label,
                    style: TextStyle(fontSize: 14, color: pal.secondary)),
              ),
              Expanded(
                child: Text(value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: pal.label)),
              ),
              Icon(Icons.chevron_right, size: 18, color: pal.secondary),
            ],
          ),
        ),
      );

  Widget _tri(String label, bool? value) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Row(
          children: [
            SizedBox(
              width: 76,
              child: Text(label,
                  style: TextStyle(fontSize: 14, color: pal.secondary)),
            ),
            Expanded(
              child: Wrap(
                spacing: 8,
                children: [
                  _chip('不修改', value == null,
                      () => setState(() => _exclude = null)),
                  _chip('计入', value == true,
                      () => setState(() => _exclude = false)),
                  _chip('不计入', value == false,
                      () => setState(() => _exclude = true)),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _chip(String text, bool on, VoidCallback tap) => GestureDetector(
        onTap: tap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: on ? pal.tint.withOpacity(0.14) : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: on ? pal.tint : pal.secondary.withOpacity(0.35)),
          ),
          child: Text(text,
              style: TextStyle(
                  fontSize: 13, color: on ? pal.tint : pal.secondary)),
        ),
      );

  Widget _row(String title, VoidCallback onTap) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Text(title, style: TextStyle(fontSize: 15, color: pal.label)),
        ),
      );
}
