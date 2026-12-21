import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import 'package:youshu_app/shared/theme/app_colors.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/online_rate.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

const Map<String, String> kCurrencyNames = {
  'CNY': '人民币',
  'USD': '美元',
  'HKD': '港币',
  'EUR': '欧元',
  'JPY': '日元',
  'GBP': '英镑',
  'KRW': '韩元',
  'TWD': '新台币',
  'SGD': '新加坡元',
  'AUD': '澳元',
  'CAD': '加元',
  'THB': '泰铢',
};

/// 默认启用的三种币种（与 Web CURRENCIES.on 一致）
const List<String> kEnabledCurrencies = ['CNY', 'USD', 'HKD'];

/// 货币与汇率：本位币切换 + 每个币种手动汇率（1 单位 = ? 本位币）
class CurrencyPage extends StatefulWidget {
  final AppController controller;
  CurrencyPage({super.key, required this.controller});

  @override
  State<CurrencyPage> createState() => _CurrencyPageState();
}

class _CurrencyPageState extends State<CurrencyPage> {
  bool _updating = false;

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

  void _refresh() => setState(() {});

  /// 拉取在线汇率并写入自动槽。手动汇率优先，不会被覆盖；失败时保留原值。
  Future<void> _updateOnlineRates(Store store) async {
    setState(() => _updating = true);
    final service = OnlineRateService();
    try {
      final base = store.baseCurrency();
      final codes = <String>{
        ...kEnabledCurrencies,
        ..._usedCodes(store),
        ...store.state.settings.rates.keys,
      };
      final rates = await service.fetchRatesInBase(base, codes: codes);
      if (!mounted) return;
      final n = store.applyOnlineRates(rates);
      widget.controller.commit();
      _refresh();
      _toast('已更新 $n 个币种的在线汇率');
    } catch (e) {
      if (!mounted) return;
      _toast('更新失败，已保留现有汇率：${e.toString().replaceFirst('Exception: ', '')}');
    } finally {
      service.close();
      if (mounted) setState(() => _updating = false);
    }
  }

  void _toast(String msg) => showAppToast(context, msg);

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return Scaffold(body: SizedBox.shrink());
    final base = store.baseCurrency();
    final baseSymbol = symbolOf(base);
    final enabled = [...kEnabledCurrencies];
    if (!enabled.contains(base)) enabled.add(base);
    final others = <String>{
      ...kEnabledCurrencies.where((c) => c != base),
      ..._usedCodes(store),
      if (store.state.settings.rates.isNotEmpty)
        ...store.state.settings.rates.keys.where((c) => c != base),
    }.toList()
      ..sort();
    final manual = store.state.settings.rates;
    final auto = store.state.settings.autoRates?['rates'];

    return IcosPage(
      title: '货币与汇率',
      children: [
        fieldHint('切换后预算与存钱目标会按汇率换算，账户保留各自币种。'),
        groupTitle('本位币'),
        card([
          for (final code in enabled)
            optionRow(
              iconChild: _badge(symbolOf(code)),
              title: kCurrencyNames[code] ?? code,
              sub: code == base ? '$code · 当前本位币' : code,
              right: code == base
                  ? checkMark(size: 17)
                  : Text(
                      '1 $code ≈ $baseSymbol${_q(store.rateOf(code) / store.rateOf(base))}',
                      style: TextStyle(fontSize: 11.5, color: pal.secondary),
                    ),
              onTap: code == base ? null : () => _setBase(store, code),
            ),
        ]),
        groupTitle('汇率'),
        fieldHint('点任意币种可手动修改汇率。'),
        card([
          for (final code in others.where((c) => c != base))
            optionRow(
              iconChild: _badge(symbolOf(code)),
              title: kCurrencyNames[code] ?? code,
              sub:
                  '1 $code${manual[code] != null ? ' · 手动' : (auto is Map && auto[code] != null ? ' · 自动' : '')}',
              right: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(
                  '$baseSymbol${_q(store.rateOf(code) / store.rateOf(base))}',
                  style: TextStyle(
                      fontSize: 12.5,
                      color: pal.label,
                      fontFeatures: const [FontFeature.tabularFigures()]),
                ),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right, size: 14, color: pal.chevron),
              ]),
              onTap: () =>
                  _edit(store, code, store.rateOf(code) / store.rateOf(base)),
            ),
        ]),
        Container(
          margin: const EdgeInsets.only(top: 12),
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(18)),
          child: settingRow(
            icon: Icons.cloud_outlined,
            label: '每天自动更新汇率',
            toggle: icosSwitch(store.state.settings.autoRateEnabled, (v) {
              store.state.settings.raw['autoRateEnabled'] = v;
              widget.controller.commit();
            }),
          ),
        ),
        const SizedBox(height: 10),
        // 在线汇率：拉取公开中间价写入自动槽；手动改过的币种不会被覆盖
        SizedBox(
          width: double.infinity,
          height: 44,
          child: OutlinedButton.icon(
            onPressed: _updating ? null : () => _updateOnlineRates(store),
            icon: _updating
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.cloud_download_outlined, size: 17),
            label: Text(_updating
                ? '正在更新汇率…'
                : '在线更新汇率${(auto is Map && auto['at'] != null) ? '（${auto['at']}）' : ''}'),
            style: OutlinedButton.styleFrom(
              foregroundColor: pal.tint,
              side: BorderSide(color: pal.tint.withValues(alpha: 0.5)),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
          ),
        ),
        fieldHint('拉取市场中间价；手动改过的币种不覆盖，失败保留现有汇率。'),
      ],
    );
  }

  Set<String> _usedCodes(Store store) {
    final out = <String>{};
    for (final a in store.state.accounts) {
      for (final s in store.accSubs(a)) {
        out.add(s.code);
      }
    }
    for (final r in store.records) {
      if (r.currency.isNotEmpty) out.add(r.currency);
    }
    return out;
  }

  static String _q(double v) {
    final r = (v * 10000).round() / 10000;
    return r == r.roundToDouble() ? r.toStringAsFixed(0) : '$r';
  }

  /// 对齐 Web 的货币图标：淡灰圆角底 + 深色货币符号
  Widget _badge(String symbol) => Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
            color: pal.surfaceAlt, borderRadius: BorderRadius.circular(9)),
        child: Text(symbol,
            style: TextStyle(
                fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.label)),
      );

  void _setBase(Store store, String code) {
    store.state.settings.raw['baseCurrency'] = code;
    widget.controller.commit();
    _refresh();
    showAppToast(context, '本位币已切换为${kCurrencyNames[code] ?? code}');
  }

  Future<void> _edit(Store store, String code, double per) async {
    final ctl = TextEditingController(text: _q(per));
    // 聚焦时机由 showAppDialog 入口的 DeferredInputFocus 统一延迟处理：
    // 等弹窗动画结束再弹键盘，避免键盘与缩放动画叠加卡顿。
    final v = await showAppDialog<double>(
      context: context,
      builder: (ctx) => AppDialog(
        title: Text('修改汇率 · $code', style: TextStyle(fontSize: 16)),
        icon: Icons.swap_horiz_rounded,
        content: TextField(
          controller: ctl,
          keyboardType: TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
              hintText:
                  '1 $code 折合多少${kCurrencyNames[store.baseCurrency()] ?? ''}'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: Text(tr('取消'))),
          TextButton(
              onPressed: () =>
                  Navigator.pop(ctx, double.tryParse(ctl.text.trim())),
              child: Text(tr('保存'))),
        ],
      ),
    );
    ctl.dispose();
    if (v == null || v <= 0) return;
    store.setRate(code, v * store.rateOf(store.baseCurrency()));
    widget.controller.commit();
    _refresh();
  }
}
