import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:flutter/material.dart';

import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/utils/responsive.dart';

import 'package:youshu_app/shared/widgets/common.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/features/assets/presentation/pages/assets_page.dart';
import 'package:youshu_app/features/accounts/presentation/pages/bank_picker_page.dart';
import 'package:youshu_app/features/accounts/presentation/pages/brand_picker_page.dart';
import 'package:youshu_app/features/records/presentation/pages/bills_page.dart';
import 'package:youshu_app/features/analytics/presentation/pages/charts_page.dart';
import 'package:youshu_app/features/import_export/presentation/pages/data_center_page.dart'
    show exportJsonBackup;
import 'package:youshu_app/features/backup_sync/presentation/pages/backup_sync_page.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/features/settings/presentation/pages/profile_page.dart';
import 'package:youshu_app/features/assets/presentation/pages/savings_page.dart';
import 'package:youshu_app/shared/widgets/lists/swipe_actions.dart';

/// 底部悬浮圆角导航 + 右上角头像；宽屏（≥720）切左侧导航栏，内容居中限宽
class AppShell extends StatefulWidget {
  final AppController controller;
  final int initialIndex;
  const AppShell({super.key, required this.controller, this.initialIndex = 0});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late int _index = widget.initialIndex;

  /// 主 Tab 页常驻缓存。此前每次 build 都 _buildPages() 新建 5 个页面实例，
  /// 导致任意 controller 广播都把隐藏页（含重计算的图表/账单页）连带重建。
  /// 现在每个页面自行监听 controller 并只在可见时刷新（见 VisibleTabMixin），
  /// 页面实例只需创建一次；仅在 controller 被替换时重建。
  List<Widget>? _pages;
  AppController? _pagesController;

  /// 用户手动关闭过的异常文案：同一条不再打扰，换新异常会重新出现
  String? _dismissedNote;

  /// AppShell build 只依赖下列少量字段。全局 notifyListeners 时先比对签名，
  /// 一致就跳过重建——避免每次记账/改余额都把底部导航 + 头像 + IndexedStack
  /// 容器整个 rebuild（各 Tab 页自行监听 controller，不受此处跳过影响）。
  /// 签名宁可多算字段也不能漏：任一影响 build 的字段变化都必须重建。
  String? _shellSignature;

  String _computeShellSignature() {
    final c = widget.controller;
    final st = c.store?.state;
    final s = st?.settings;
    return [
      // 启动就绪 / 只读横幅：从转圈到就绪、只读态切换必须重建
      c.store == null ? 'boot' : 'ready',
      c.readOnly ? 'ro' : 'rw',
      c.loadNote ?? '',
      _dismissedNote ?? '',
      // 页签可见性由这些开关决定
      s == null
          ? ''
          : '${s.statsEnabled}${s.assetsEnabled}${s.savingEnabled}${s.simpleMode}',
      // 头像取路径；controller 身份变化（恢复/导入替换）时页面实例要重建
      st?.profile.avatarPath ?? '',
      c.hashCode.toString(),
    ].join('|');
  }

  /// 载入异常 / 只读保护提示。loadNote 此前只写不读——数据损坏进入
  /// 只读保护后界面毫无提示，用户点保存不生效却不知道发生了什么。
  String? get _loadNote {
    final n = widget.controller.loadNote?.trim();
    if (n == null || n.isEmpty) return null;
    if (n == '空数据（首次启动）') return null; // 正常首启，不是异常
    // 纯统计信息不是异常，任何路径都不该显示为红色警告（防御性过滤）。
    if (n.startsWith('本地数据 ') && n.endsWith(' 笔')) return null;
    if (n == _dismissedNote) return null;
    return n;
  }

  /// 全局异常横幅：文案 + 一键导出备份 + 关闭。
  /// 窄屏右上角有悬浮头像，右侧留出避让位。
  Widget _loadNoteBanner(String note, {required bool avoidAvatar}) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      padding: EdgeInsets.fromLTRB(12, 6, avoidAvatar ? 58 : 6, 6),
      decoration: BoxDecoration(
        color: pal.redSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.red.withValues(alpha: 0.35), width: 0.5),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 18, color: pal.red),
          const SizedBox(width: 8),
          Expanded(
            child: Text(note,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style:
                    TextStyle(fontSize: 12.5, height: 1.35, color: pal.label)),
          ),
          if (widget.controller.readOnly ||
              widget.controller.bootState.recoverable)
            TextButton(
              onPressed: () {
                widget.controller.retryLoad();
              },
              child: Text(tr('重试加载'),
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: pal.red)),
            ),
          if (widget.controller.readOnly ||
              widget.controller.bootState.recoverable ||
              (widget.controller.lastHealthReport?.hasRecoverableIssues ??
                  false))
            TextButton(
              onPressed: () {
                Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => BackupSyncPage(
                      controller: widget.controller, initialTab: 'local'),
                ));
              },
              child: Text(tr('恢复备份'),
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: pal.red)),
            ),
          TextButton(
            onPressed: () => exportJsonBackup(context, widget.controller),
            child: Text(tr('导出备份'),
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: pal.red)),
          ),
          IconButton(
            onPressed: () => setState(() => _dismissedNote = note),
            icon: Icon(Icons.close, size: 18, color: pal.secondary),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: EdgeInsets.zero,
          ),
        ],
      ),
    );
  }

  /// 复用页面实例：同一 controller 下只创建一次，避免每次广播都重建全部页。
  /// controller 被整体替换（恢复数据 / 切换账户）时才重建，保证各页拿到新引用。
  List<Widget> _ensurePages() {
    final pages = _pages;
    if (pages != null && identical(_pagesController, widget.controller)) {
      return pages;
    }
    final c = widget.controller;
    _pagesController = c;
    return _pages = [
      BillsPage(controller: c),
      AssetsPage(controller: c),
      SavingsPage(controller: c),
      ChartsPage(controller: c),
      ProfilePage(controller: c),
    ];
  }

  @override
  void initState() {
    super.initState();
    debugPrint('BOOT_DIAG shell_init');
    widget.controller.addListener(_refresh);
    // 首帧结束后空闲预热品牌图标，降低首次打开记账 / 资产页的解码卡顿
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final st = widget.controller.store?.state;
      if (st == null) return;
      precacheIconAssets(context, [
        ...st.categories.map((c) => c.icon),
        ...st.accounts.map((a) => a.icon),
      ]);
      // 类型选择页的预设品牌图标：按列表里的实际显示尺寸(31)预热，
      // 首次点「添加账户」打开类型页时不再批量解码掉帧。
      precacheIconAssets(context, AccountTypePicker.presetIcons, size: 31);
      // 银行 / 品牌选择页的上百家 logo：添加账户流程同一路径，按显示尺寸(32)预热。
      precacheIconAssets(context, kBankPresetIcons, size: 32);
      precacheIconAssets(context, kBrandPresetIcons, size: 32);
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    final sig = _computeShellSignature();
    if (sig == _shellSignature) return;
    _shellSignature = sig;
    setState(() {});
  }

  /// 底部四个功能页；第 5 位是「记账」加号
  static const _tabs = [
    ('账单', CupertinoIcons.doc_text, CupertinoIcons.doc_text_fill),
    ('资产', CupertinoIcons.creditcard, CupertinoIcons.creditcard_fill),
    (
      '存钱',
      CupertinoIcons.money_dollar_circle,
      CupertinoIcons.money_dollar_circle_fill
    ),
    ('图表', CupertinoIcons.chart_pie, CupertinoIcons.chart_pie_fill),
  ];

  void _go(int i) {
    if (i == _index) return;
    final st = widget.controller.store?.state.settings;
    // 简易模式只保留账单（0）与记账（4），其它页签一律不响应跳转
    if (st?.simpleMode == true && i != 0 && i != 4) return;
    if ((i == 1 && st?.assetsEnabled == false) ||
        (i == 2 && st?.savingEnabled == false) ||
        (i == 3 && st?.statsEnabled == false)) {
      return;
    }
    // 离开当前页签前把所有滑开的行归位（IndexedStack 保活，行不会 dispose）
    resetAllSwipes();
    setState(() => _index = i);
  }

  /// 记账按钮按下的即时反馈：先缩放变暗，再推入页面，点下去不会“没反应”。
  bool _recordPressed = false;

  void _openEditor() {
    resetAllSwipes();
    // 记账是模态表单：从底部升起（iOS 全屏 modal），而不是像二级页那样横推
    Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) =>
          EditorPage(controller: widget.controller, defaultMonth: nowMonth()),
    ));
  }

  void _openProfile() {
    resetAllSwipes();
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ProfilePage(
        controller: widget.controller,
        showBack: true,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final wide = screenWidth >= kTabletBreakpoint;
    // 超大屏（平板横屏/桌面）适度放宽内容区，普通平板沿用基准宽度
    final contentMaxWidth = screenWidth >= kExtraWideBreakpoint
        ? kMainContentWideMaxWidth
        : kMainContentMaxWidth;
    final st = widget.controller.store?.state.settings;
    final note = _loadNote;
    final statsOn = st?.statsEnabled ?? true;
    final assetsOn = st?.assetsEnabled ?? true;
    final savingOn = st?.savingEnabled ?? true;
    final simpleMode = st?.simpleMode ?? false;

    /// 可见页签（按页面索引）：简易模式只留账单；完整模式下关闭的页签不占位
    final visible = <int>[
      0,
      if (!simpleMode && assetsOn) 1,
      if (!simpleMode && savingOn) 2,
      if (!simpleMode && statsOn) 3,
    ];
    // 4 = 「我的」二级页：窄屏虽无常驻页签，但头像入口 / ?screen=profile
    // 深链会落到该索引，必须视为可见，否则会被错误回退到账单页。
    final idx = [...visible, 4].contains(_index) ? _index : 0;
    final tabs = <(int, String, IconData, IconData)>[
      for (final i in visible) (i, _tabs[i].$1, _tabs[i].$2, _tabs[i].$3),
    ];
    // 页面实例复用：各页已自行监听 controller 并在可见时刷新，无需每次
    // build 新建。恢复数据 / 登录时 controller 被替换，_ensurePages 会重建。
    final pages = _ensurePages();

    final content = wide
        ? Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: contentMaxWidth),
              child: IndexedStack(index: idx, children: pages),
            ),
          )
        : IndexedStack(index: idx, children: pages);

    if (!wide) {
      final safeBottom = MediaQuery.paddingOf(context).bottom;
      const barPad = 8.0;
      final barBottom = safeBottom + barPad;
      final useIOSGlassTabBar =
          Theme.of(context).platform == TargetPlatform.iOS;
      return Scaffold(
        backgroundColor: pal.bg,
        // 内容铺满全屏，玻璃标签栏悬浮其上，滚动内容从栏下穿过
        body: Stack(
          children: [
            Positioned.fill(child: content),
            // 载入异常横幅：浮在内容顶部（可关闭），头像叠在其上保持可点
            if (note != null)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: _loadNoteBanner(note, avoidAvatar: true),
                ),
              ),
            // 右上角头像 → 我的；悬浮于标题行之上
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 0),
                  child: Align(
                    alignment: Alignment.centerRight,
                    widthFactor: 1,
                    heightFactor: 1,
                    child: _avatarButton(),
                  ),
                ),
              ),
            ),
            // iOS 使用真正的 iOS 26 Liquid Glass TabBar；
            // Android / Web 保留原有轻量导航样式，避免平台风格混用。
            Positioned(
              left: useIOSGlassTabBar ? 0 : 12,
              right: useIOSGlassTabBar ? 0 : 12,
              bottom: useIOSGlassTabBar ? 0 : barBottom,
              child: useIOSGlassTabBar
                  ? _iosGlassTabBar(tabs, idx)
                  : _glassBar(tabs, idx),
            ),
          ],
        ),
      );
    }

    // 宽屏：左侧悬浮玻璃导航栏（含「我的」），与手机底部胶囊同一套材质
    final rail = <(int, String, IconData, IconData)>[
      ...tabs,
      (4, '我的', Icons.person_outline, Icons.person),
    ];
    final dark = isDarkPalette;
    return Scaffold(
      backgroundColor: pal.bg,
      body: SafeArea(
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 0, 12),
              // 去掉大半径 BackdropFilter，用接近实色替代，避免每帧高斯合成掉帧
              child: Container(
                width: 200,
                decoration: BoxDecoration(
                  color: dark ? const Color(0xFF1C1C1E) : Colors.white,
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(
                      color: pal.separator.withValues(alpha: 0.7), width: 0.5),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
                      child: Row(
                        children: [
                          Container(
                            width: 26,
                            height: 26,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                                color: pal.tint,
                                borderRadius: BorderRadius.circular(7)),
                            child: const Text('i',
                                style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white)),
                          ),
                          const SizedBox(width: 8),
                          Text(tr('有数'),
                              style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: pal.label)),
                        ],
                      ),
                    ),
                    for (var i = 0; i < rail.length; i++) ...[
                      // 宽屏侧栏补上手机底栏中间的记账入口
                      if (i == tabs.length) _railRecordItem(),
                      _railItem(
                          rail[i].$1, rail[i].$2, rail[i].$3, rail[i].$4, idx),
                    ],
                  ],
                ),
              ),
            ),
            Expanded(
              child: note == null
                  ? content
                  : Column(
                      children: [
                        _loadNoteBanner(note, avoidAvatar: false),
                        Expanded(child: content),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// 右上角头像 → 我的（点击热区 48，视觉直径 34，贴近 iOS 导航栏头像）
  Widget _avatarButton() {
    return Pressable(
      key: const Key('home-avatar'),
      onTap: _openProfile,
      child: SizedBox(
        width: 48,
        height: 48,
        child: Center(
          child: userAvatar(34,
              ring: pal.surface,
              shadow: true,
              roundShadow: true,
              imagePath: widget.controller.store?.state.profile.avatarPath),
        ),
      ),
    );
  }

  /// iOS 26 原生语义的浮动标签栏：导航只放同级页面，
  /// 「记账」作为独立主操作按钮，不混成一个伪 Tab。
  Widget _iosGlassTabBar(
      List<(int, String, IconData, IconData)> tabs, int idx) {
    final selectedTabIndex = tabs.indexWhere((t) => t.$1 == idx);
    return GlassTabBar.bottom(
      tabs: [
        for (final t in tabs)
          GlassTab(
            icon: Icon(t.$3),
            activeIcon: Icon(t.$4),
            label: tr(t.$2),
            glowColor: pal.tint,
          ),
      ],
      selectedIndex: selectedTabIndex < 0 ? 0 : selectedTabIndex,
      onTabSelected: (tabIndex) {
        if (tabIndex >= 0 && tabIndex < tabs.length) {
          _go(tabs[tabIndex].$1);
        }
      },
      extraButton: GlassTabBarExtraButton(
        icon: const Icon(CupertinoIcons.plus),
        onTap: _openEditor,
        label: '记账',
        iconColor: pal.tint,
        size: 54,
      ),
      barHeight: 62,
      verticalPadding: 8,
      horizontalPadding: 12,
      spacing: 6,
      selectedIconColor: pal.tint,
      unselectedIconColor: pal.secondary,
      selectedLabelColor: pal.tint,
      unselectedLabelColor: pal.secondary,
      adaptiveBrightness: true,
    );
  }

  /// iOS 26 悬浮磨砂玻璃底栏：功能标签在左，记账圆钮单独固定在最右端
  Widget _glassBar(List<(int, String, IconData, IconData)> tabs, int idx) {
    final dark = isDarkPalette;
    final base = dark ? const Color(0xFF26262A) : Colors.white;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(29),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.38 : 0.10),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      // 用高不透明度渐变替代 BackdropFilter 大半径模糊：
      // 真·毛玻璃每帧都要做整块高斯合成，页面切换/弹层弹出时极易掉帧；
      // 这里用接近实色的渐变 + 高光边，观感接近但去掉了持续模糊开销。
      child: Container(
        height: 58,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              base.withValues(alpha: dark ? 0.96 : 0.98),
              base.withValues(alpha: dark ? 0.92 : 0.95),
            ],
          ),
          borderRadius: BorderRadius.circular(29),
          border: Border.all(
            color: Colors.white.withValues(alpha: dark ? 0.16 : 0.75),
            width: 0.5,
          ),
        ),
        child: Row(
          children: [
            // 功能标签均分左侧空间
            for (var i = 0; i < tabs.length; i++) ...[
              Expanded(child: _barTab(tabs[i], idx)),
            ],
            // 分隔线 + 记账圆钮：固定在最右端，不与功能标签混在一起
            Container(
              width: 1,
              height: 28,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              color: pal.separator.withValues(alpha: 0.8),
            ),
            SizedBox(width: 56, child: _recordSlot()),
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }

  Widget _barTab((int, String, IconData, IconData) t, int idx) {
    final on = t.$1 == idx;
    return Semantics(
      button: true,
      selected: on,
      label: tr(t.$2),
      child: Pressable(
        onTap: () => _go(t.$1),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
          decoration: BoxDecoration(
            color: on
                ? pal.tint.withValues(alpha: isDarkPalette ? 0.20 : 0.10)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(on ? t.$4 : t.$3,
                  size: 22, color: on ? pal.tint : pal.secondary),
              const SizedBox(height: 3),
              Text(
                tr(t.$2),
                style: TextStyle(
                    fontSize: 10,
                    height: 1.0,
                    color: on ? pal.tint : pal.secondary,
                    fontWeight: on ? FontWeight.w600 : FontWeight.w400),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 记账：主题色圆钮与其它图标同一行，文字在圆钮下方，不再浮在栏外
  Widget _recordSlot() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _recordPressed = true),
      onTapUp: (_) => setState(() => _recordPressed = false),
      onTapCancel: () => setState(() => _recordPressed = false),
      onTap: _openEditor,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedScale(
            scale: _recordPressed ? 0.86 : 1,
            duration: const Duration(milliseconds: 110),
            curve: Curves.easeOut,
            child: AnimatedOpacity(
              opacity: _recordPressed ? 0.82 : 1,
              duration: const Duration(milliseconds: 110),
              child: Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration:
                    BoxDecoration(color: pal.tint, shape: BoxShape.circle),
                child: const Icon(Icons.add, size: 21, color: Colors.white),
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(tr('记账'),
              style:
                  TextStyle(fontSize: 10, height: 1.0, color: pal.secondary)),
        ],
      ),
    );
  }

  /// 宽屏侧栏的记账入口（手机端是底栏中间的圆钮）
  Widget _railRecordItem() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: _openEditor,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: pal.tint,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              const Icon(Icons.add, size: 19, color: Colors.white),
              const SizedBox(width: 10),
              Text(tr('记一笔'),
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.white)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _railItem(int pageIndex, String label, IconData icon,
      IconData activeIcon, int idx) {
    final on = pageIndex == idx;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _go(pageIndex),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: on ? pal.blueSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Icon(on ? activeIcon : icon,
                  size: 19, color: on ? pal.tint : pal.secondary),
              const SizedBox(width: 10),
              Text(tr(label),
                  style: TextStyle(
                      fontSize: 14, color: on ? pal.tint : pal.label)),
            ],
          ),
        ),
      ),
    );
  }
}
