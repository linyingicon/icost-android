/// 应用根组件：负责 MaterialApp / 主题 / 语言 / 锁屏 / 启动看门狗 / 生命周期。
library;

import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart' show kIsWeb, kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'app_controller.dart';
import 'config/app_config.dart';
import 'lifecycle/app_lifecycle_manager.dart';
import 'router/app_router.dart';
import 'package:youshu_app/features/finance_center/data/home_widget_bridge.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/quick_entry_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/finance_center_page.dart';
import 'package:youshu_app/core/utils/app_install.dart';
import 'package:youshu_app/core/utils/app_update.dart';
import 'package:youshu_app/features/reminders/data/notifications.dart';
import 'package:youshu_app/features/reminders/domain/entities/reminder_schedule.dart';
import 'package:youshu_app/features/settings/presentation/pages/check_update_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/lock_page.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/widgets/lists/swipe_actions.dart';

class IcostApp extends StatefulWidget {
  const IcostApp({super.key});

  @override
  State<IcostApp> createState() => _IcostAppState();
}

class _IcostAppState extends State<IcostApp> with WidgetsBindingObserver {
  final AppController controller = AppController();
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();

  /// 密码保护：冷启动与「后台超过 60 秒」回前台时要求解锁
  bool _locked = false;
  bool _lockComputed = false;

  /// 上次锁屏判定是否发生在「只读兜底态」上。
  /// 看门狗 / 「跳过加载」会先装配 passwordOn=false 的空状态，不能让它把
  /// 锁屏判定一次性固定为「不锁」；等真实数据（readOnly=false）到位后重算。
  bool _lockComputedWhileReadOnly = false;
  late final AppLifecycleManager _lifecycle;

  /// 更新提醒只弹一次，避免重复构建反复弹窗
  AppRelease? _promptedRelease;

  /// 启动时对应的安装包版本号：安装完新版回前台时用来判断进程是否还是旧代码
  int _bootCode = 0;

  /// 顶层重建签名：只有外观 / 语言 / 锁屏真正变化时才 rebuild MaterialApp。
  /// 记账等写操作虽然会 notifyListeners，但各页面各自监听刷新即可，
  /// 顶层不必跟着整树重建——这是「点击后动画卡」的主要来源之一。
  String? _topSignature;
  ThemeData? _cachedTheme;
  String? _cachedThemeKey;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleManager(
      controller: controller,
      onLockRequired: () {
        if (mounted) setState(() => _locked = true);
      },
      onCheckInstalledVersion: _checkInstalledVersion,
      onResumed: _rescheduleRemindersOnResume,
    );
    WidgetsBinding.instance.addObserver(this);
    lockNowTick.addListener(_onLockRequested);
    updatePromptTick.addListener(_onUpdatePrompt);
    controller.addListener(_onControllerChanged);
    _topSignature = _computeTopSignature();
    // v1.5.22：初始化桌面小组件桥（注册快捷记账回调 + 读取启动 intent 里的挂起动作）
    if (!kIsWeb) {
      unawaited(HomeWidgetBridge.init(onAction: _onWidgetAction));
    }
    if (!kIsWeb) {
      AppInstaller.appVersion().then((v) {
        final c = (v?['code'] as num?)?.toInt() ?? 0;
        if (c > 0) _bootCode = c;
      });
    }
    controller.load().then((_) {
      debugPrint(
          'BOOT_DIAG load_then cancel_ui_watchdog store=${controller.store != null}');
      _bootWatchdog?.cancel();
      _bootWatchdog = null;
      _restoreReminder();
      // 每天首次打开免登录检测一次更新（Web 端无需检查安装包）
      if (!kIsWeb) controller.checkUpdateOncePerDay();
      // 每天首次打开检查本月预算，超支 / 临界时推送一次本地提醒
      if (!kIsWeb) controller.checkBudgetAlertOncePerDay();
      // 每天首次打开检测消费异常：某分类支出明显高于历史月均时提醒
      if (!kIsWeb) controller.checkSpikeAlertOncePerDay();
      // 每天首次打开检查待办：当天到期或逾期未完成时提醒
      if (!kIsWeb) controller.checkTodoReminderOncePerDay();
      // 每天首次打开检查券包到期：已过期或 7 天内到期且未用完时提醒
      if (!kIsWeb) controller.checkBenefitExpiryOncePerDay();
      // P2 D2：把信用卡最近各期账单快照落到账户，历史账单可逐期查看
      if (!kIsWeb) controller.captureCreditBillSnapshotsOnOpen();
      // P2 D3：每天首次打开检查信用卡还款日（当天 / 前一天提醒）
      if (!kIsWeb) controller.checkCreditRepayReminderOncePerDay();
      // P2 D5：每天首次打开检查分期每期到期（当天 / 前一天 / 逾期提醒）
      if (!kIsWeb) controller.checkInstallmentReminderOncePerDay();
      // 股票闭市后首次打开：刷新行情并生成当日盈亏记录（静默）
      controller.syncStockDailyPnl();
      // v1.5.22：数据就绪后刷新一次桌面小组件快照
      unawaited(HomeWidgetBridge.update(controller.store));
    }).catchError((Object _) {});
    // UI 层看门狗：controller.load() 内部虽有超时兜底，但覆盖安装旧数据时
    // SQLite / 旧快照读取一旦在真机上挂起，界面仍会永久停在「有数 + 转圈」。
    // 这里独立计时，4 秒后若 store 仍未就绪就强制装配只读空状态并重建界面；
    // 正常加载完成后上面的 then 会取消它。解析已挪到后台 isolate，
    // 这一层再兜住插件级挂起，双保险。
    // 缩短到 4 秒：真机反馈「重装后一直转圈」，更早兜底可显著改善体感，
    // 且正常数据 load 多在 1~2 秒完成，不会被误触发。
    _bootWatchdog = Timer(AppConfig.uiBootWatchdogTimeout, () {
      debugPrint('BOOT_DIAG ui_watchdog store=${controller.store != null}');
      if (!mounted || controller.store != null) return;
      // 兜底装配本身也要吞异常：这里抛一次，store 就再没有第二次就绪机会，
      // 界面会永久停在转圈页。
      try {
        controller.forceBootReady();
      } catch (_) {}
      if (mounted) setState(() {});
    });
  }

  /// 首屏加载看门狗：防止覆盖安装旧数据时卡在启动转圈页
  Timer? _bootWatchdog;

  /// 桌面小组件 / 图标快捷方式点击：'quick_expense' / 'quick_income' / 'finance_center'
  void _onWidgetAction(String action) {
    if (action == 'finance_center') {
      _pushWhenReady(0, (_) => FinanceCenterPage(controller: controller));
      return;
    }
    final type = action == 'quick_income' ? 'income' : 'expense';
    _openQuickEntry(type, 0);
  }

  void _pushWhenReady(int attempt, Widget Function(BuildContext) builder) {
    if (!mounted || _locked || controller.store == null) return;
    final nav = _navKey.currentState;
    if (nav == null) {
      if (attempt >= 10) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _pushWhenReady(attempt + 1, builder);
      });
      return;
    }
    nav.push(MaterialPageRoute<void>(builder: builder));
  }

  void _openQuickEntry(String type, int attempt) {
    if (!mounted || _locked || controller.store == null) return;
    final nav = _navKey.currentState;
    if (nav == null) {
      // 冷启动时挂起动作可能早于首帧 Navigator 就绪，最多等几帧
      if (attempt >= 10) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openQuickEntry(type, attempt + 1);
      });
      return;
    }
    nav.push(MaterialPageRoute<void>(
      builder: (_) =>
          QuickEntryPage(controller: controller, initialType: type),
    ));
  }

  /// 每日检测发现新版本：弹统一风格对话框询问是否更新
  void _onUpdatePrompt() {
    final rel = updatePromptTick.value;
    if (rel == null || identical(rel, _promptedRelease)) return;
    _promptedRelease = rel;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final ctx = _navKey.currentContext;
      if (ctx == null || !mounted) return;
      final go = await appConfirm(
        ctx,
        '发现新版本',
        '有数有新版本 v${rel.versionName}（${rel.versionCode}）。\n${rel.notes}\n是否现在更新？',
        okText: '去更新',
        cancelText: '稍后',
        danger: false,
      );
      if (go == true && mounted) {
        _navKey.currentState?.push(MaterialPageRoute(
          builder: (_) => CheckUpdatePage(controller: controller),
        ));
      } else if (!rel.required) {
        // 点「稍后」= 这个版本先不打扰，换新版本再提示
        controller.skipUpdateVersion(rel.versionCode);
      }
    });
  }

  /// 重装 / 清缓存后把已开启的每日 / 每月提醒重新排上（Android 重启由插件自带 receiver 恢复）。
  /// F14：同时记录当前系统时区偏移，后续偏移变化时据此自动重排已排任务。
  Future<void> _restoreReminder() async {
    final st = controller.state;
    if (st == null) return;
    final cfg = ReminderScheduleConfig.fromSettings(st.settings.raw);
    final offset = DateTime.now().timeZoneOffset.inMinutes;
    try {
      await Notifier.restoreSchedules(cfg);
    } catch (_) {}
    if (reminderZoneDrifted(
        reminderSavedZoneOffset(st.settings.raw), offset)) {
      st.settings.raw['notifyZoneOffset'] = offset;
      controller.commitQuietly();
    }
  }

  /// F14：回到前台时若系统时区偏移变化（跨夏令时 / 手动改时区），
  /// 按保存的提醒设置重排已排上的每日 / 每月通知。
  Future<void> _rescheduleRemindersOnResume() async {
    final st = controller.state;
    if (st == null) return;
    final offset = DateTime.now().timeZoneOffset.inMinutes;
    if (!reminderZoneDrifted(
        reminderSavedZoneOffset(st.settings.raw), offset)) {
      return;
    }
    try {
      await Notifier.restoreSchedules(
          ReminderScheduleConfig.fromSettings(st.settings.raw));
    } catch (_) {}
    st.settings.raw['notifyZoneOffset'] = offset;
    controller.commitQuietly();
  }

  @override
  void dispose() {
    _bootWatchdog?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    lockNowTick.removeListener(_onLockRequested);
    updatePromptTick.removeListener(_onUpdatePrompt);
    controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  /// 复用 ThemeData：仅当亮度 / 强调色变化时重算，避免每次 build 都跑
  /// ColorScheme.fromSeed 这一类的重计算。
  ThemeData _theme() {
    final key =
        '${_brightness.name}|${controller.state?.settings.accentColor ?? ''}';
    if (_cachedTheme != null && _cachedThemeKey == key) return _cachedTheme!;
    _cachedThemeKey = key;
    return _cachedTheme = buildTheme(pal);
  }

  /// 计算顶层外观签名。只有这些字段变化，MaterialApp 才需要重建；
  /// 记账、改余额等纯数据写入不影响外观，交给各页面自己 setState 刷新。
  String _computeTopSignature() {
    final st = controller.state;
    return [
      _brightness.name,
      st?.settings.accentColor ?? '',
      st?.settings.language ?? '',
      st == null ? '0' : '1',
      // 启动就绪以 store 为准：store null→就绪必须触发一次顶层重建，
      // 否则「state 已装配但 store 尚未绑定」的时序下界面会停在转圈页。
      controller.store == null ? 'boot' : 'ready',
      _locked ? '1' : '0',
      // 看门狗兜底（只读空状态）→ 正常数据加载完成时，必须触发一次顶层
      // 重建，否则界面会停在「数据加载超时」的只读空壳上不刷新。
      controller.readOnly ? 'r' : 'w',
      controller.loadNote ?? '',
    ].join('|');
  }

  /// controller 通知：仅当外观相关字段变化时才触发顶层重建，避免每次写盘
  /// 都把整棵 MaterialApp（含 IndexedStack 里全部 tab 页）推倒重建。
  void _onControllerChanged() {
    final sig = _computeTopSignature();
    debugPrint(
        'BOOT_DIAG controller_changed store=${controller.store != null} changed=${sig != _topSignature} mounted=$mounted');
    if (sig == _topSignature) return;
    _topSignature = sig;
    if (mounted) setState(() {});
  }

  /// 密码页「立即锁定」：真正在已设密码时切到锁屏页（对齐 Web App.lock()）
  void _onLockRequested() {
    final st = controller.state;
    if (st == null || !st.settings.passwordOn || st.settings.pin.length != 4)
      return;
    if (mounted) setState(() => _locked = true);
  }

  /// 跟随系统深浅色时需要重建
  @override
  void didChangePlatformBrightness() => setState(() {});

  /// 安装包已经换成新版本、但当前进程跑的仍是旧代码时，回前台立即重启。
  Future<void> _checkInstalledVersion() async {
    if (kIsWeb || _bootCode <= 0) return;
    final v = await AppInstaller.appVersion();
    final code = (v?['code'] as num?)?.toInt() ?? 0;
    if (code > 0 && code != _bootCode) {
      await AppInstaller.restartNow();
    }
  }

  /// 回到前台补记到期的分期 / 周期账单（跨天、跨月）
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle.handle(state);
  }

  String get _mode =>
      Uri.base.queryParameters['theme'] ?? controller.state?.theme ?? 'light';

  Brightness get _brightness {
    if (_mode == 'dark') return Brightness.dark;
    if (_mode == 'system')
      return PlatformDispatcher.instance.platformBrightness;
    return Brightness.light;
  }

  @override
  Widget build(BuildContext context) {
    debugPrint(
        'BOOT_DIAG app_build store=${controller.store != null} state=${controller.state != null} locked=$_locked');
    // 主题与取色板只跟「外观签名」走：记账等纯数据写入不再重建整棵 MaterialApp
    // （各页面各自监听 controller 刷新），避免每次点击都触发全树重建导致动画卡顿。
    pal = paletteFor(_brightness,
        accent: controller.state?.settings.accentColor ?? '');
    // 跟随应用内的「语言」设置：日期选择器等系统控件不再显示英文
    final lang = controller.state?.settings.language ?? 'zh-Hans';
    syncLocale(lang);
    final locale = switch (lang) {
      'zh-Hant' =>
        const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
      'en' => const Locale('en'),
      _ => const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
    };
    // ColorScheme.fromSeed 等主题计算较重，外观没变时直接复用缓存对象。
    final theme = _theme();
    return LiquidGlassWidgets.wrap(
      theme: const GlassThemeData.ios26(),
      adaptiveQuality: true,
      brightnessResolver: (_) => _brightness,
      child: MaterialApp(
        key: ValueKey('theme-${_brightness.name}'),
        navigatorKey: _navKey,
        title: '有数',
        debugShowCheckedModeBanner: false,
        locale: locale,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [
          Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
          Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
          Locale('en'),
        ],
        theme: theme,
        // iOS 规范：状态栏透明，图标颜色跟随深浅色，保证任何页面都清晰可读
        builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: _brightness == Brightness.dark
              ? SystemUiOverlayStyle.light
                  .copyWith(statusBarColor: Colors.transparent)
              : SystemUiOverlayStyle.dark
                  .copyWith(statusBarColor: Colors.transparent),
          child: child ?? const SizedBox.shrink(),
        ),
        navigatorObservers: [swipeRouteObserver],
        home: Builder(builder: (context) {
          debugPrint(
              'BOOT_DIAG route_builder store=${controller.store != null}');
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) {
              final route = ModalRoute.of(context);
              debugPrint(
                  'BOOT_DIAG route_frame store=${controller.store != null} current=${route?.isCurrent} active=${route?.isActive}');
            }
          });
          return _root();
        }),
      ),
    );
  }

  /// 锁屏优先于一切路由；带 ?screen= 的预览入口仅在调试构建放行
  Widget _root() {
    final st = controller.state;
    if (st == null) return _home();
    final q = const String.fromEnvironment('SCREEN');
    final screen = Uri.base.queryParameters['screen'] ?? (q.isEmpty ? null : q);
    final readOnly = controller.readOnly;
    // 锁屏判定：只在首次、或「兜底只读态 -> 真实数据」切换时计算。
    // 若只算一次，看门狗/跳过加载写入的空状态（passwordOn=false）会导致
    // 真实带 PIN 的数据加载后永不上锁。
    if (!_lockComputed || (_lockComputedWhileReadOnly && !readOnly)) {
      _lockComputed = true;
      _lockComputedWhileReadOnly = readOnly;
      // 生产构建不允许用 URL 参数绕过锁屏，仅调试预览放行。
      final previewBypass = kDebugMode && screen != null;
      _locked = !previewBypass &&
          st.settings.passwordOn &&
          st.settings.pin.length == 4;
    }
    if (_locked) {
      return LockPage(
        controller: controller,
        onUnlocked: () => setState(() => _locked = false),
      );
    }
    return _home();
  }

  Widget _bootScreen() {
    debugPrint('BOOT_DIAG home_build store=${controller.store != null}');
    if (controller.store == null) {
      // 启动阶段 controller.state 还没载入，_mode 会退化为 light，pal 是浅色；
      // 但玻璃层按系统深色渲染成黑底，深字配黑底几乎看不清（尤其逃生按钮）。
      // 这里直接按系统亮度取色，保证「跳过加载」在任何主题下都清晰可点。
      final bootDark =
          PlatformDispatcher.instance.platformBrightness == Brightness.dark;
      final bootLabel = bootDark ? Colors.white : const Color(0xFF1C1C1E);
      final bootSub =
          bootDark ? const Color(0xFFB0B0B7) : const Color(0xFF5A5A5F);
      return Scaffold(
        backgroundColor: bootDark ? Colors.black : const Color(0xFFF2F2F7),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('有数',
                  style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      color: bootLabel)),
              SizedBox(height: 12),
              SizedBox(
                width: 22,
                height: 22,
                child:
                    CircularProgressIndicator(strokeWidth: 2, color: bootLabel),
              ),
              const SizedBox(height: 20),
              // 手动逃生口：极少数机型插件级挂起时，Timer 也依赖事件循环。
              // 用户可主动以只读空状态进入界面，随后 load 成功会被真实数据替换。
              TextButton(
                onPressed: () {
                  debugPrint(
                      'BOOT_DIAG skip_pressed store=${controller.store != null}');
                  controller.forceBootReady();
                  debugPrint(
                      'BOOT_DIAG skip_finished store=${controller.store != null}');
                  if (mounted) setState(() {});
                },
                child: Text('跳过加载，以只读模式进入',
                    style: TextStyle(fontSize: 12, color: bootSub)),
              ),
            ],
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _home() {
    debugPrint('BOOT_DIAG home_build store=${controller.store != null}');
    if (controller.store == null) return _bootScreen();
    return AppRouter.buildScreen(controller);
  }
}
