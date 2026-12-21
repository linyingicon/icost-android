import 'package:flutter/widgets.dart';

/// IndexedStack 常驻页专用：只在页面可见时才响应全局广播重建。
///
/// 背景：AppController 的任意写操作都会 notifyListeners，而主 Tab 页常驻在
/// IndexedStack 里、各自监听 controller。若每个隐藏页都 setState，就会在
/// 每次记账/改配置时把全部 5 个页面的 build 重跑一遍——其中图表页的 build
/// 含多轮全量遍历，账单页含筛选+分组+排序，是全局性的卡顿来源。
///
/// 本 mixin 用 Flutter IndexedStack 自带的 [Visibility.of] 判断可见性：
/// - 当前页：正常 setState 刷新；
/// - 隐藏页：只记下「脏」标记，不重建；
/// - 切回可见时（didChangeDependencies 感知到 Visibility 变化）补一次刷新，
///   保证数据不丢。
///
/// 注意：单独 push 的页面（不在 IndexedStack 内）没有 VisibilityScope，
/// [Visibility.of] 返回 true，行为与原来完全一致，不影响测试与模态页。
mixin VisibleTabMixin<T extends StatefulWidget> on State<T> {
  bool _wasVisible = true;
  bool _dirtyWhileHidden = false;

  /// 供测试与复用：当前是否处于可见状态。
  bool get tabVisible => _wasVisible;

  /// 是否因隐藏期间的数据变更而待刷新。
  bool get hasPendingRefresh => _dirtyWhileHidden;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // IndexedStack 用 _VisibilityScope 包住每个 child；切 tab 时该 Inherited
    // 变化会走到这里。此处读一次以建立依赖，后续切 tab 才会重新回调。
    final visible = Visibility.of(context);
    if (visible != _wasVisible) {
      _wasVisible = visible;
      if (visible && _dirtyWhileHidden && mounted) {
        _dirtyWhileHidden = false;
        // didChangeDependencies 期间用 addPostFrameCallback，避免在依赖
        // 变更回调里直接 setState 造成的重入；下一帧统一补刷新。
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() {});
        });
      }
    }
  }

  /// 替代各页的 `_refresh()`：可见即刷新，隐藏则打脏标记。
  void refreshIfVisible() {
    if (!mounted) return;
    if (_wasVisible) {
      setState(() {});
    } else {
      _dirtyWhileHidden = true;
    }
  }
}
