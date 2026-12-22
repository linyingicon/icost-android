import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/online_rate.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/domain/fx_service.dart';
import 'package:youshu_app/features/finance_center/presentation/widgets/fin_common.dart';
import 'package:youshu_app/shared/widgets/charts/charts.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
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

/// 货币与汇率（多币种管理升级版）：
/// - 本位币切换（人民币 / 美元 / 日元 / 港币等内置 + 自定义币种）；
/// - 每个币种手动汇率，修改自动写入汇率历史；在线更新同样记录来源与历史；
/// - 自定义币种新增 / 删除；
/// - 交易保留原始币种与金额，记账时锁定当时汇率（fxRate / fxBaseAmount），
///   汇率变化只影响新交易折算，不改历史原币金额。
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

  void _refresh() {
    if (mounted) setState(() {});
  }

  String _name(Store store, String code) =>
      FxService.nameOf(store, code).isEmpty ? (kCurrencyNames[code] ?? code) : FxService.nameOf(store, code);

  String _sym(Store store, String code) => FxService.symbolOf(store, code);

  /// 拉取在线汇率并写入自动槽 + 历史记录。手动汇率优先，不会被覆盖；失败时保留原值。
  Future<void> _updateOnlineRates(Store store) async {
    setState(() => _updating = true);
    final service = OnlineRateService();
    try {
      final base = store.baseCurrency();
      final codes = <String>{
        ...kEnabledCurrencies,
        ...FxService.all(store).map((c) => c.code),
        ..._usedCodes(store),
        ...store.state.settings.rates.keys,
      };
      final rates = await service.fetchRatesInBase(base, codes: codes);
      if (!mounted) return;
      final n = store.applyOnlineRatesWithHistory(rates);
      widget.controller.commit();
      _refresh();
      _toast('已更新 $n 个币种的在线汇率并写入历史');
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
    final baseSymbol = _sym(store, base);
    final allCurrencies = FxService.all(store);
    final customCodes = [
      for (final c in allCurrencies)
        if (c.custom) c.code
    ];
    final enabled = <String>{
      ...kEnabledCurrencies,
      ...customCodes,
      base,
    }.toList();
    final others = <String>{
      ...kEnabledCurrencies.where((c) => c != base),
      ...customCodes.where((c) => c != base),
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
        fieldHint('切换后预算与存钱目标会按汇率换算，账户保留各自币种；历史交易按记账时锁定的汇率折算，不随汇率变化改动原币金额。'),
        groupTitle('本位币'),
        card([
          for (final code in enabled)
            optionRow(
              iconChild: _badge(_sym(store, code)),
              title: _name(store, code),
              sub: code == base
                  ? '$code · 当前本位币'
                  : '$code${customCodes.contains(code) ? ' · 自定义币种' : ''}',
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
        fieldHint('点任意币种可手动修改汇率（自动写入汇率历史）；点右侧历史图标查看该币种汇率变化。'),
        if (others.where((c) => c != base).isEmpty)
          card([
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Text('暂无其他币种，可在下方「自定义币种」添加',
                  style: TextStyle(fontSize: 12.5, color: pal.secondary)),
            ),
          ])
        else
          card([
            for (final code in others.where((c) => c != base))
              optionRow(
                iconChild: _badge(_sym(store, code)),
                title: _name(store, code),
                sub:
                    '1 $code${manual[code] != null ? ' · 手动' : (auto is Map && auto[code] != null ? ' · 自动' : '')}'
                    '${_lastRateDate(store, code)}',
                right: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(
                    '$baseSymbol${_q(store.rateOf(code) / store.rateOf(base))}',
                    style: TextStyle(
                        fontSize: 12.5,
                        color: pal.label,
                        fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                  const SizedBox(width: 2),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _historySheet(store, code),
                    child: Padding(
                      padding: const EdgeInsets.all(5),
                      child: Icon(Icons.show_chart,
                          size: 16, color: pal.tertiary),
                    ),
                  ),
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
        // 在线汇率：拉取公开中间价写入自动槽 + 历史；手动改过的币种不会被覆盖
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
        fieldHint('拉取市场中间价；手动改过的币种不覆盖，失败保留现有汇率；每次更新都会记录来源与日期。'),
        // ---------------- 自定义币种 ----------------
        const SizedBox(height: 6),
        groupTitle('自定义币种（${customCodes.length}）'),
        card([
          for (final c in allCurrencies.where((c) => c.custom))
            optionRow(
              iconChild: _badge(c.symbol),
              title: '${c.name}（${c.code}）',
              sub: '1 ${c.code} ≈ $baseSymbol${_q(store.rateOf(c.code) / store.rateOf(base))}',
              right: navArrow(Icons.delete_outline,
                  () => _removeCustom(store, c.code), size: 18),
              onTap: () => _edit(store, c.code,
                  store.rateOf(c.code) / store.rateOf(base)),
            ),
          optionRow(
            iconChild: _badge('+'),
            title: '添加自定义币种',
            sub: '支持 2–6 位字母代码（如 AED、NZD、VND）',
            right: Icon(Icons.add, size: 18, color: pal.tint),
            onTap: () => _addCustomSheet(store),
          ),
        ]),
        const SizedBox(height: 8),
        fieldHint('自定义币种随设置备份 / 同步；识别码为大写字母，不能与现有币种或本位币重复。'),
      ],
    );
  }

  String _lastRateDate(Store store, String code) {
    final list = FxService.historyOf(store, code);
    if (list.isEmpty) return '';
    final d = '${list.first['date'] ?? ''}';
    return d.isEmpty ? '' : ' · 最近 $d';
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
    showAppToast(context, '本位币已切换为${_name(store, code)}');
  }

  Future<void> _edit(Store store, String code, double per) async {
    final ctl = TextEditingController(text: _q(per));
    final baseName = _name(store, store.baseCurrency());
    final v = await showAppDialog<double>(
      context: context,
      builder: (ctx) => AppDialog(
        title: Text('修改汇率 · $code', style: TextStyle(fontSize: 16)),
        icon: Icons.swap_horiz_rounded,
        content: TextField(
          controller: ctl,
          keyboardType: TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
              hintText: '1 $code 折合多少$baseName'),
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
    store.setRateWithHistory(code, v * store.rateOf(store.baseCurrency()));
    widget.controller.commit();
    _refresh();
    _toast('已更新 $code 汇率并记录历史');
  }

  /// 查看某币种汇率历史（新 → 旧），并绘制走势。
  Future<void> _historySheet(Store store, String code) async {
    final list = FxService.historyOf(store, code);
    final base = store.baseCurrency();
    final baseSym = _sym(store, base);
    await showFinSheet<void>(context, title: '汇率历史 · $code', builder: (ctx) {
      if (list.isEmpty) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 22),
          child: emptyState(
            icon: Icons.show_chart,
            title: '暂无汇率历史',
            text: '手动修改该币种汇率或在线更新后，会自动记录每次汇率与来源',
            pad: 8,
          ),
        );
      }
      final asc = list.reversed.toList();
      final values = [
        for (final r in asc)
          if (r['rate'] is num) (r['rate'] as num).toDouble()
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          finNote('1 $code = ? $base（${_name(store, base)}）。历史只记录汇率变化，不会改动任何历史交易的原币金额；'
              '新交易在记账时按当时汇率锁定折算金额。'),
          if (values.length >= 2) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 130,
              child: TrendChart(
                values: values,
                labels: [
                  for (var i = 0; i < asc.length; i++)
                    i == 0 || i == asc.length - 1
                        ? '${asc[i]['date'] ?? ''}'.length >= 10
                            ? '${asc[i]['date']}'.substring(5)
                            : '${asc[i]['date'] ?? ''}'
                        : '',
                ],
                area: true,
                height: 120,
                color: pal.tint,
              ),
            ),
          ],
          const SizedBox(height: 8),
          for (final r in list.take(60))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 92,
                    child: Text('${r['date'] ?? ''}',
                        style: TextStyle(fontSize: 12, color: pal.secondary)),
                  ),
                  Expanded(
                    child: Text(
                      '$baseSym${_q((r['rate'] is num) ? (r['rate'] as num).toDouble() : 0)}',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: pal.label),
                    ),
                  ),
                  finBadge(
                    '${r['source']}' == 'online' ? '在线' : '手动',
                    color: '${r['source']}' == 'online' ? pal.tint : pal.secondary,
                  ),
                ],
              ),
            ),
        ],
      );
    });
  }

  Future<void> _addCustomSheet(Store store) async {
    final codeCtl = TextEditingController();
    final nameCtl = TextEditingController();
    final symbolCtl = TextEditingController();
    final rateCtl = TextEditingController();
    final baseSym = _sym(store, store.baseCurrency());
    await showFinSheet<void>(context, title: '添加自定义币种', builder: (ctx) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          finNote('代码为 2–6 位字母（如 AED、NZD）；汇率填写 1 单位该币种折合多少${_name(store, store.baseCurrency())}（$baseSym），留空则先按 1:1 占位，可稍后修改。'),
          finFormLabel('币种代码'),
          finTextField(codeCtl, hint: '例如 AED'),
          finFormLabel('名称'),
          finTextField(nameCtl, hint: '例如 阿联酋迪拉姆'),
          finFormLabel('货币符号（可选）'),
          finTextField(symbolCtl, hint: '例如 د.إ'),
          finFormLabel('对${_name(store, store.baseCurrency())}汇率（可选）'),
          finTextField(rateCtl,
              hint: '例如 1.95',
              keyboardType: const TextInputType.numberWithOptions(decimal: true)),
          finSheetActions(ctx, okText: '添加', onOk: () {
            final code = codeCtl.text.trim().toUpperCase();
            if (!RegExp(r'^[A-Z]{2,6}$').hasMatch(code)) {
              showAppToast(context, '币种代码需为 2–6 位字母');
              return;
            }
            final rate = rateCtl.text.trim().isEmpty ? null : inputDouble(rateCtl.text);
            if (rate != null && rate <= 0) {
              showAppToast(context, '汇率需大于 0');
              return;
            }
            final ok = store.addCustomCurrency(
              code: code,
              name: nameCtl.text.trim().isEmpty ? code : nameCtl.text.trim(),
              symbol: symbolCtl.text.trim().isEmpty ? code : symbolCtl.text.trim(),
              rate: rate,
            );
            if (!ok) {
              showAppToast(context, '添加失败：代码已存在或与本位币相同');
              return;
            }
            widget.controller.commit();
            _refresh();
            Navigator.pop(ctx);
            showAppToast(context, '已添加自定义币种 $code');
          }),
        ],
      );
    });
  }

  Future<void> _removeCustom(Store store, String code) async {
    final ok = await appConfirm(context, '删除自定义币种',
        '将删除自定义币种 $code 及其汇率设置（历史账单的原币金额不受影响）。确定删除吗？');
    if (ok != true) return;
    store.removeCustomCurrency(code);
    widget.controller.commit();
    _refresh();
    _toast('已删除自定义币种 $code');
  }
}