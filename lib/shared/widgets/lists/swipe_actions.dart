import 'package:flutter/material.dart';

/// 全局滑动复位信号：切页签 / 打开新页面时自增，所有 SwipeActions 收到后立即归位。
/// 底部导航用 IndexedStack 保活页面，切走的行不会 dispose，需要主动广播复位。
final ValueNotifier<int> swipeResetTick = ValueNotifier<int>(0);

/// 路由观察器：当前页面上方 push 新页面（详情页 / 弹层）时归位所有滑动行。
/// 在 MaterialApp.navigatorObservers 注册即可，未注册时全局广播仍兜底。
final RouteObserver<ModalRoute<dynamic>> swipeRouteObserver =
    RouteObserver<ModalRoute<dynamic>>();

/// 广播一次「所有滑动行归位」。
void resetAllSwipes() => swipeResetTick.value++;

/// 一条滑动操作（对齐 Web 版记录行的 rec-act）
class SwipeAct {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  const SwipeAct(
      {required this.label,
      required this.icon,
      required this.color,
      required this.onTap});
}

/// 双向滑动容器（对齐 Web 版 attachSwipe）：
/// - 左滑（从右往左）露出右侧 [actions]：编辑 / 退款 / 删除
/// - 右滑（从左往右）露出左侧 [leftActions]：复制
///
/// 偏移量用像素表示：负值=左滑打开右侧，正值=右滑打开左侧，0=关闭。
/// 每个按钮宽 64dp，松手按一半阈值吸附到最近状态。
class SwipeActions extends StatefulWidget {
  final Widget child;

  /// 左滑露出的右侧按钮
  final List<SwipeAct> actions;

  /// 右滑露出的左侧按钮（转账账单传空）
  final List<SwipeAct> leftActions;
  final VoidCallback? onTap;

  /// 长按内容层（账单页用于进入多选模式）
  final VoidCallback? onLongPress;

  /// 内容层不透明背景色：避免底层滑动按钮透上来与内容文字（如金额）重叠。
  /// 账单行自带 Container 背景可不传；资产账户行这类透明内容需传 pal.surface。
  final Color? backgroundColor;

  /// 内容层圆角：与各列表卡片自身的圆角一致（账单/存钱 12、分期卡 18），
  /// 不一致时底层按钮颜色会从卡片四角透出。
  final double radius;
  const SwipeActions({
    super.key,
    required this.child,
    required this.actions,
    this.leftActions = const [],
    this.onTap,
    this.onLongPress,
    this.backgroundColor,
    this.radius = 12,
  });

  @override
  State<SwipeActions> createState() => SwipeActionsState();
}

class SwipeActionsState extends State<SwipeActions>
    with SingleTickerProviderStateMixin, RouteAware {
  static const double _actWidth = 64;

  /// 全局当前展开的行。列表里同时展开多行会让界面混乱，
  /// 也不符合系统列表的交互习惯，因此一行展开时其余行立即归位。
  static SwipeActionsState? _openState;

  late final AnimationController _ctrl;
  Route<dynamic>? _route;

  double get _rightExtent => widget.actions.length * _actWidth;
  double get _leftExtent => widget.leftActions.length * _actWidth;

  /// 当前横向偏移（像素），供测试与调试读取
  double get offset => _ctrl.value;

  @override
  void initState() {
    super.initState();
    // 范围给足，实际位移用 _rightExtent/_leftExtent 自行 clamp，
    // 这样按钮数量变化（退款切换）时不必重建 controller。
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      lowerBound: -1000,
      upperBound: 1000,
      value: 0, // 关键：默认关闭，否则初始 value = lowerBound(-1000) 会让所有行默认左滑展开
    );
    swipeResetTick.addListener(_onReset);
    _ctrl.addListener(_syncOpenState);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 订阅当前路由，push 新页面时由 didPushNext 归位。
    final route = ModalRoute.of(context);
    if (route != _route) {
      if (_route != null) swipeRouteObserver.unsubscribe(this);
      _route = route;
      if (route != null) swipeRouteObserver.subscribe(this, route);
    }
    // IndexedStack 切走非当前页时会 disable 其 TickerMode；借此在切页签时归位。
    if (!TickerMode.of(context)) _resetNow();
  }

  /// 当前路由上方 push 了新页面（详情 / 弹层）→ 归位。
  @override
  void didPushNext() => _resetNow();

  void _onReset() {
    if (mounted) _resetNow();
  }

  /// 偏移变化时维护「当前展开行」：一旦某行被拉开，之前展开的行立即归位。
  /// 归位不再触发连锁（旧行收到归位时 _openState 已指向新行）。
  void _syncOpenState() {
    if (!mounted) return;
    if (_ctrl.value.abs() > 0.5) {
      if (!identical(_openState, this)) {
        final prev = _openState;
        _openState = this;
        prev?._resetNow();
      }
    } else if (identical(_openState, this)) {
      _openState = null;
    }
  }

  /// 立即归位（不走动画，避免切到后台/非当前页后动画卡在中间态）。
  void _resetNow() {
    if (!mounted) return;
    if (_ctrl.value != 0) _ctrl.value = 0;
  }

  /// 供测试读取的公开归位入口。
  void reset() => _resetNow();

  @override
  void dispose() {
    if (identical(_openState, this)) _openState = null;
    if (_route != null) swipeRouteObserver.unsubscribe(this);
    swipeResetTick.removeListener(_onReset);
    _ctrl.removeListener(_syncOpenState);
    _ctrl.dispose();
    super.dispose();
  }

  Widget _actTile(SwipeAct a) => SizedBox(
        width: _actWidth,
        child: Material(
          color: a.color,
          child: InkWell(
            onTap: () {
              _ctrl.animateTo(0);
              a.onTap();
            },
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(a.icon, size: 20, color: Colors.white),
                const SizedBox(height: 4),
                Text(a.label,
                    style: const TextStyle(fontSize: 11, color: Colors.white)),
              ],
            ),
          ),
        ),
      );

  void _settle() {
    final v = _ctrl.value;
    if (v < -_rightExtent / 2) {
      _ctrl.animateTo(-_rightExtent);
    } else if (v > _leftExtent / 2) {
      _ctrl.animateTo(_leftExtent);
    } else {
      _ctrl.animateTo(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      // 与内容卡片圆角保持一致，否则内容层圆角外的操作层颜色会从四角透出来。
      borderRadius: BorderRadius.circular(widget.radius),
      child: Stack(
        children: [
          // 底层操作层：静止时透明。内容卡片圆角的抗锯齿边缘会透出
          // 底层按钮颜色（四角出现红/蓝细弧线），滑动开始后再显示即可。
          // 用透明度而不是移除子树，保证测试 / 语义树里始终能找到操作按钮。
          Positioned.fill(
            child: ValueListenableBuilder<double>(
              valueListenable: _ctrl,
              builder: (context, v, child) => Opacity(
                opacity: v.abs() < 0.5 ? 0 : 1,
                child: child,
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // 底层左侧按钮：右滑露出
                  if (widget.leftActions.isNotEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final a in widget.leftActions) _actTile(a)
                        ],
                      ),
                    ),
                  // 底层右侧按钮：左滑露出
                  Align(
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [for (final a in widget.actions) _actTile(a)],
                    ),
                  ),
                ],
              ),
            ),
          ),
          // 顶层内容，跟随手势平移
          AnimatedBuilder(
            animation: _ctrl,
            builder: (context, child) => Transform.translate(
              offset: Offset(_ctrl.value, 0),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (_) => _ctrl.stop(),
                onHorizontalDragUpdate: (d) {
                  _ctrl.value = (_ctrl.value + d.delta.dx)
                      .clamp(-_rightExtent, _leftExtent);
                },
                onHorizontalDragEnd: (_) => _settle(),
                onLongPress: widget.onLongPress,
                onTap: () {
                  if (_ctrl.value.abs() > 1) {
                    _ctrl.animateTo(0);
                  } else {
                    widget.onTap?.call();
                  }
                },
                child: child,
              ),
            ),
            child: widget.backgroundColor == null
                ? widget.child
                : ColoredBox(
                    color: widget.backgroundColor!, child: widget.child),
          ),
        ],
      ),
    );
  }
}
