import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import 'package:youshu_app/core/utils/date_keys.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';

/// 桌面小组件数据桥：把「今日支出 / 本月支出 / 账户余额」推送到 Android 原生
/// AppWidgetProvider，并接收小组件快捷记账点击事件（跳转快捷记账页）。
///
/// 隐私约束：
/// - 隐私遮罩默认开启（settings.widgetPrivacy 未显式设为 false 时视为开启），
///   开启后只向桌面推送 `****`，敏感金额不会写入桌面小组件，更不会出现在锁屏上；
/// - 用户在应用内关闭遮罩后也需显式同意，才会把真实金额推送给桌面；
/// - Web / 无原生插件的环境（含单元测试）静默跳过，不抛异常。
class HomeWidgetBridge {
  HomeWidgetBridge._();

  static const MethodChannel _channel = MethodChannel('com.youshu.app/widget');
  static bool _handlerInstalled = false;
  static void Function(String action)? _onAction;

  /// 是否开启桌面隐私遮罩（默认开启）。
  static bool privacyEnabled(Store store) =>
      store.state.hideAmounts || store.state.settings.raw['widgetPrivacy'] != false;

  /// 构造推送给原生小组件的快照数据（纯函数，可单元测试）。
  static Map<String, dynamic> buildSnapshot(Store store, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final todayKey = dateKey(n);
    final ym = monthKeyOf(n);
    final base = store.baseCurrency();
    final sym = symbolOf(base);
    var todayExpense = 0.0;
    var monthExpense = 0.0;
    for (final r in store.statRecords(store.records)) {
      if (r.type != 'expense') continue;
      final amt = store.statBaseOf(r);
      if (amt <= 0) continue;
      final day = r.date.length >= 10 ? r.date.substring(0, 10) : r.date;
      if (day == todayKey) todayExpense += amt;
      if (day.length >= 7 && day.substring(0, 7) == ym) monthExpense += amt;
    }
    final balance = store.liquidTotal();
    final privacy = privacyEnabled(store);
    String text(double v) => privacy ? '****' : '$sym${fmtMoney(v)}';
    return <String, dynamic>{
      'privacy': privacy,
      'currency': base,
      // 开启隐私遮罩时不传真实金额（null），只传脱敏文案
      'todayExpense': privacy ? null : round2(todayExpense),
      'monthExpense': privacy ? null : round2(monthExpense),
      'balance': privacy ? null : round2(balance),
      'todayExpenseText': text(todayExpense),
      'monthExpenseText': text(monthExpense),
      'balanceText': text(balance),
      'updatedAt': n.toIso8601String(),
    };
  }

  /// 推送最新快照到桌面小组件；任何异常（无插件 / 非 Android）都静默忽略。
  static Future<void> update(Store? store) async {
    if (store == null || kIsWeb) return;
    try {
      await _channel.invokeMethod<void>('updateWidget', buildSnapshot(store));
    } catch (_) {}
  }

  /// 初始化：注册原生回调并消费启动时的挂起动作。
  /// [onAction]：'quick_expense' / 'quick_income'。
  static Future<void> init({required void Function(String action) onAction}) async {
    if (kIsWeb) return;
    _onAction = onAction;
    if (!_handlerInstalled) {
      _handlerInstalled = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'widgetAction') {
          final a = '${call.arguments ?? ''}';
          if (a.isNotEmpty) _onAction?.call(a);
        }
        return null;
      });
    }
    try {
      final pending = await _channel.invokeMethod<String>('consumeInitialAction');
      if (pending != null && pending.isNotEmpty) _onAction?.call(pending);
    } catch (_) {}
  }

  /// 仅用于测试 / 重置。
  static void resetForTest() {
    _onAction = null;
    _handlerInstalled = false;
  }
}