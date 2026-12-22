/// 应用前后台生命周期管理：切后台落盘 / 自动同步，回前台补记与锁屏判断。
library;

import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleState;

import '../app_controller.dart';
import 'package:youshu_app/features/finance_center/data/home_widget_bridge.dart';
import '../config/app_config.dart';

class AppLifecycleManager {
  AppLifecycleManager({
    required this.controller,
    required this.onLockRequired,
    required this.onCheckInstalledVersion,
    this.onResumed,
    DateTime Function()? now,
    Duration? lockThreshold,
  })  : _now = now ?? DateTime.now,
        _lockThreshold = lockThreshold ?? AppConfig.lockResumeThreshold;

  final AppController controller;
  final void Function() onLockRequired;
  final Future<void> Function() onCheckInstalledVersion;
  final Future<void> Function()? onResumed;

  /// 可注入时钟 / 阈值，便于冷/热启动回归测试确定性地覆盖锁屏边界；
  /// 默认行为与线上完全一致。
  final DateTime Function() _now;
  final Duration _lockThreshold;

  DateTime? _pausedAt;

  void handle(AppLifecycleState state) {
    // inactive / hidden 也要记录离开前台的时间：iOS 应用切换器、来电弹窗、
    // 通知中心等场景可能只触发 inactive/hidden 而不进 paused，
    // 只记 paused 会导致长时间离开后回前台不锁屏。
    // 记最早一次，后续 paused 不覆盖，保证「离开时长」从最初算起。
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _pausedAt ??= _now();
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      // 切后台时把延后落盘的数据立即写盘，避免交互优化后丢数据
      unawaited(controller.flush());
      // v1.5.22：切后台前再刷一次桌面小组件，保证桌面数据与账本一致
      unawaited(HomeWidgetBridge.update(controller.store));
      // 开启自动同步时立刻补一次上传，防止进程被系统回收后才想起没同步
      unawaited(controller.autoSyncNow(force: true));
      unawaited(controller.webdavAutoSyncNow(force: true));
    }
    if (state == AppLifecycleState.resumed) {
      unawaited(_onResumed());
    }
  }

  Future<void> _onResumed() async {
    // 锁屏判断必须放在最前：后面的版本检查是 await，可能长时间不返回，
    // 把锁屏推迟到版本检查之后等于没有锁屏。
    final since = _pausedAt;
    _pausedAt = null;
    final st = controller.state;
    if (since != null &&
        _now().difference(since) >= _lockThreshold &&
        st != null &&
        st.settings.passwordOn &&
        st.settings.pin.length == 4) {
      onLockRequired();
    }

    controller.resume();
    // F14：跨时区 / 夏令时切换后回到前台，重排已排上的系统通知
    if (onResumed != null) unawaited(onResumed!());
    // 装完更新回来时，有的系统不会杀掉旧进程：这里发现装上的版本变了就自动重启
    await onCheckInstalledVersion();
  }
}
