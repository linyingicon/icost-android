import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/features/investments/data/stock.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 股票持仓管理：汇总市值 / 盈亏 / 现金，持仓增删改与实时行情刷新。
/// 所有改动都会同步回账户余额（现金 + 市值）。
class StockPage extends StatefulWidget {
  final AppController controller;
  final Account account;

  /// 新建股票账户后直接弹出「添加持仓」，让用户马上选股票。
  final bool autoAdd;

  const StockPage({
    super.key,
    required this.controller,
    required this.account,
    this.autoAdd = false,
  });

  @override
  State<StockPage> createState() => _StockPageState();
}

class _StockPageState extends State<StockPage> {
  bool _refreshing = false;

  Store get store => widget.controller.store!;
  Account get acc => store.account(widget.account.id) ?? widget.account;
  bool get hide => store.state.hideAmounts;

  /// 基金账户：持仓单位是「份」，净值走天天基金接口自动更新
  bool get _isFund => acc.icon == 'svg:fund';

  @override
  void initState() {
    super.initState();
    // 进入页面自动拉一次净值/行情；失败静默保留上次价格
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _refresh(silent: true);
      if (!mounted || !widget.autoAdd) return;
      // 等页面转场结束再弹表单，避免和路由动画叠在一起
      await Future<void>.delayed(const Duration(milliseconds: 320));
      if (mounted) await _addHolding();
    });
  }

  void _toast(String text) {
    if (!mounted) return;
    showAppToast(context, text);
  }

  /// 按指定小数位四舍五入（基金净值显示 4 位、内部成本 6 位）
  static double _roundN(num v, int decimals) {
    final f = _pow10N(decimals);
    return (v.toDouble() * f).round() / f;
  }

  static double _pow10N(int n) {
    var v = 1.0;
    for (var i = 0; i < n; i++) {
      v *= 10;
    }
    return v;
  }

  /// 持仓长按菜单：买入 / 卖出 / 分红
  void _holdingMenu(StockHolding h) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: pal.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(h.name.isEmpty ? h.code : h.name,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: pal.label)),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.add_shopping_cart_outlined),
              title: const Text('买入 / 加仓'),
              onTap: () {
                Navigator.pop(ctx);
                _trade(h, buy: true);
              },
            ),
            ListTile(
              leading: const Icon(Icons.sell_outlined),
              title: const Text('卖出 / 减仓'),
              onTap: () {
                Navigator.pop(ctx);
                _trade(h, buy: false);
              },
            ),
            ListTile(
              leading: const Icon(Icons.savings_outlined),
              title: const Text('记录分红'),
              onTap: () {
                Navigator.pop(ctx);
                _recordDividend(h);
              },
            ),
          ],
        ),
      ),
    );
  }

  /// 记录分红：现金增加（计入账户余额）、累计进 dividends、
  /// 生成一条收入流水（noBalance——余额已由 setStockCash 计入，
  /// 流水若再动余额会重复）。
  Future<void> _recordDividend(StockHolding h) async {
    final amt =
        await appAskNumber(context, title: '记录分红（${h.currency}）', decimals: 2);
    if (amt == null || !amt.isFinite || amt <= 0) return;
    final raw = h.raw;
    final v =
        raw['dividends'] is num ? (raw['dividends'] as num).toDouble() : 0.0;
    raw['dividends'] = round2(v + amt);
    setStockCash(acc, stockCash(acc).toDouble() + amt);
    store.addRecord({
      'type': 'income',
      'amount': round2(amt),
      'currency': h.currency,
      'accountId': acc.id,
      'catId': _stockTradeCatId(store, 'income'),
      'note': '分红 ${h.name.isEmpty ? h.code : h.name}',
      'extra': <String, dynamic>{
        'noBalance': true, // 余额已由 setStockCash 增加，避免重复
        'stockDividend': true,
        'stockHoldingId': h.id,
      },
    });
    _commit();
    _toast('已记录分红 ${fmtMoney(amt)} ${h.currency}');
  }

  void _commit() {
    syncStockBalance(store, acc);
    widget.controller.commit();
    if (mounted) setState(() {});
  }

  /// 成交流水的分类：优先「投资 / 理财」类，否则用该类型下的第一个。
  String _stockTradeCatId(Store store, String type) {
    for (final c in store.state.categories) {
      if (c.type == type && (c.name.contains('投资') || c.name.contains('理财'))) {
        return c.id;
      }
    }
    for (final c in store.state.categories) {
      if (c.type == type) return c.id;
    }
    return type == 'income' ? 'salary' : 'other';
  }

  Future<void> _refresh({bool silent = false}) async {
    if (_isFund) return _refreshFund(silent: silent);
    final hs =
        stockHoldings(acc).where((h) => h.code.trim().isNotEmpty).toList();
    if (hs.isEmpty) return;
    if (mounted) setState(() => _refreshing = true);
    try {
      final quotes = await fetchStockQuotes(hs);
      final n = applyStockQuotes(acc, quotes);
      if (n == 0) throw Exception('未获取到行情');
      // 闭市后首次刷新：补一笔当日盈亏记录（不改余额、不计收支）
      generateStockDailyPnl(store, acc, quotes);
      syncStockBalance(store, acc);
      widget.controller.commit();
      if (!silent) _toast('已更新 $n 只股票行情');
    } catch (_) {
      if (!silent) _toast('行情刷新失败，已保留上次价格');
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  /// 基金净值刷新：拉最新净值 -> 写回持仓 -> 补当日盈亏 -> 同步余额
  Future<void> _refreshFund({bool silent = false}) async {
    final hs =
        stockHoldings(acc).where((h) => h.code.trim().isNotEmpty).toList();
    if (hs.isEmpty) return;
    if (mounted) setState(() => _refreshing = true);
    try {
      final quotes = await fetchFundNavs(hs);
      final n = applyFundNavs(acc, quotes);
      if (n == 0) throw Exception('未获取到净值');
      // 按净值日期去重，补一笔当日盈亏记录（不改余额、不计收支）
      generateFundDailyPnl(store, acc, quotes);
      syncStockBalance(store, acc);
      widget.controller.commit();
      if (!silent) _toast('已更新 $n 只基金净值');
    } catch (_) {
      if (!silent) _toast('净值刷新失败，已保留上次净值');
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _editCash() async {
    final main = store.accMain(acc);
    final v = await appAskNumber(
      context,
      title: '股票账户现金',
      initial: stockCash(acc).toDouble(),
      prefix: symbolOf(main),
    );
    if (v == null || !mounted) return;
    setStockCash(acc, v);
    _commit();
  }

  Future<void> _addHolding() async {
    final data = await showAppSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => HoldingSheet(
        fund: _isFund,
        currency: store.accMain(acc),
      ),
    );
    if (data == null || !mounted) return;
    stockHoldingMaps(acc).add(data);
    _commit();
    _toast('已添加 ${data['name'] ?? data['code']}');
    await _refresh(silent: true);
  }

  Future<void> _editHolding(StockHolding h) async {
    final res = await showAppSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => HoldingSheet(
        holding: h,
        fund: _isFund,
        currency: store.accMain(acc),
      ),
    );
    if (res == null || !mounted) return;
    // 加仓 / 减仓：先关掉编辑表单，再打开成交表单
    final trade = '${res['_trade'] ?? ''}';
    if (trade == 'buy' || trade == 'sell') {
      await _trade(h, buy: trade == 'buy');
      return;
    }
    if (res['_delete'] == true) {
      stockHoldingMaps(acc).removeWhere((e) => '${e['id']}' == h.id);
      _commit();
      _toast('已删除 ${h.name.isEmpty ? h.code : h.name}');
      return;
    }
    h.raw
      ..['code'] = res['code']
      ..['name'] = res['name']
      ..['market'] = res['market']
      ..['shares'] = res['shares']
      ..['cost'] = res['cost']
      ..['price'] = res['price']
      ..['currency'] = res['currency'];
    _commit();
    await _refresh(silent: true);
  }

  /// 加仓 / 减仓：按成交价调整份额与成本，同时增减账户现金。
  /// 加仓按加权平均更新成本；减仓不改成本，清空后移除该持仓。
  Future<void> _trade(StockHolding h, {required bool buy}) async {
    final main = store.accMain(acc);
    final data = await showAppSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TradeSheet(
        holding: h,
        buy: buy,
        unit: _isFund ? '份' : '股',
        fund: _isFund,
      ),
    );
    if (data == null || !mounted) return;
    final qty = (data['qty'] as num).toDouble();
    final price = (data['price'] as num).toDouble();
    if (qty <= 0) return;
    final amount = qty * price;
    final cashDelta = store.convert(amount, h.currency, main);
    final oldShares = h.shares.toDouble();
    final raw = h.raw;
    final unit = _isFund ? '份' : '股';
    final label = h.name.isEmpty ? h.code : h.name;
    if (buy) {
      final newShares = oldShares + qty;
      raw['shares'] = round2(newShares);
      // 重新买入已清仓的持仓：解除 closed 标记
      if (raw['closed'] == true) {
        raw.remove('closed');
        raw.remove('closedAt');
      }
      final avgCost =
          newShares <= 0 ? 0.0 : (oldShares * h.cost + amount) / newShares;
      // 基金净值虽然显示四位，但成本保留 6 位以对齐平台收益口径（校准后不被加仓抹掉）
      raw['cost'] = _isFund ? _roundN(avgCost, 6) : round2(avgCost);
      if (price > 0) raw['price'] = price;
      setStockCash(acc, stockCash(acc).toDouble() - cashDelta);
      _commit();
      _toast('已加仓 $label ${fmtMoney(qty)} $unit');
    } else {
      // 已实现盈亏 = 卖出所得 − 卖出部分对应成本（同一币种），
      // 清仓后仍保留在持仓记录里，不会随持仓删除而丢失。
      final soldCost = h.cost.toDouble() * qty;
      final realized = round2(amount - soldCost);
      raw['realizedPnl'] = round2((raw['realizedPnl'] is num
              ? (raw['realizedPnl'] as num).toDouble()
              : 0.0) +
          realized);
      final remain = oldShares - qty;
      setStockCash(acc, stockCash(acc).toDouble() + cashDelta);
      if (price > 0) raw['price'] = price;
      if (remain <= 0) {
        // 清仓不再删除持仓：置 0 并标记 closed，保留成本、已实现盈亏与
        // 成交历史，供「历史持仓」查看（删除会让盈亏与记录无从追溯）。
        raw['shares'] = 0;
        raw['closed'] = true;
        final now = DateTime.now();
        raw['closedAt'] =
            '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
        _toast('已清仓 $label，已实现盈亏 ${fmtMoney(realized)} ${h.currency}');
      } else {
        raw['shares'] = round2(remain);
        _toast('已减仓 $label ${fmtMoney(qty)} $unit');
      }
      _commit();
    }
    // 成交流水：买卖只改变资产结构（现金 ↔ 持仓），不计收支与预算、
    // 不再动余额（noBalance），否则会与 syncStockBalance 算出的余额重复扣加。
    store.addRecord({
      'type': buy ? 'expense' : 'income',
      'amount': round2(amount),
      'currency': h.currency,
      'accountId': acc.id,
      'catId': _stockTradeCatId(store, buy ? 'expense' : 'income'),
      'note':
          '${buy ? '买入' : '卖出'} $label ${fmtMoney(qty)}$unit @${fmtMoney(price)}',
      'excludeFromStats': true,
      'excludeFromBudget': true,
      'extra': <String, dynamic>{
        'noBalance': true,
        'stockTrade': true,
        'stockHoldingId': h.id,
        'qty': qty,
        'price': price,
        if (!buy) 'realizedPnl': round2(amount - h.cost.toDouble() * qty),
      },
    });
    widget.controller.commit();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final hs = stockHoldings(acc);
    final totals = stockTotals(store, acc);
    final cash = stockCash(acc).toDouble();
    final profit = totals.marketValue - totals.cost;
    final main = store.accMain(acc);
    final sym = symbolOf(main);

    return IcosPage(
      title: _isFund ? '基金持仓' : '股票持仓',
      subtitle: _isFund ? '${acc.name} · 净值来自天天基金' : '${acc.name} · 行情来自东方财富',
      actions: [
        pageAction(
          icon: Icons.refresh,
          onTap: _refreshing ? () {} : () => _refresh(),
        ),
      ],
      footer: primaryButton('添加持仓', _addHolding),
      children: [
        _summaryCard(totals.marketValue, totals.cost, profit, cash, main, sym),
        if (hs.isEmpty)
          emptyState(
              icon: _isFund
                  ? Icons.pie_chart_outline
                  : Icons.candlestick_chart_outlined,
              title: _isFund ? '暂无基金' : '暂无持仓',
              text: _isFund
                  ? '添加基金后会自动获取最新净值，并同步账户余额'
                  : '添加股票后会自动获取实时行情，并同步更新账户余额')
        else ...[
          groupTitle('持仓列表'),
          card([for (final h in hs) _holdingRow(h)]),
        ],
        // P2：交易明细列表（买卖/分红流水）+ 分红汇总行
        _buildTradeHistory(hs, sym),
      ],
    );
  }

  /// P2 股票：交易明细列表 + 分红汇总。
  /// 买卖流水带 stockTrade 标记，分红流水 note 以「分红 」开头；
  /// 清仓持仓仍保留历史交易（G4），故明细不随持仓删除而消失。
  Widget _buildTradeHistory(List<StockHolding> hs, String sym) {
    final trades = store.records
        .where((r) =>
            r.accountId == acc.id &&
            (r.raw['stockTrade'] == true || r.note.startsWith('分红 ')))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final totalDividend = hs.fold<double>(0.0, (sum, h) {
      final v = h.raw['dividends'];
      return sum + (v is num ? v.toDouble() : 0.0);
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        groupTitle('交易明细'),
        if (totalDividend > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text('累计分红 $sym${fmtMoney(totalDividend)}',
                style: TextStyle(fontSize: 12, color: pal.tint)),
          ),
        if (trades.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text('暂无交易记录',
                style: TextStyle(fontSize: 12, color: pal.secondary)),
          )
        else
          card([
            for (final r in trades.take(50))
              ListTile(
                dense: true,
                leading: Icon(
                    r.note.startsWith('分红 ')
                        ? Icons.savings_outlined
                        : (r.note.startsWith('买入')
                            ? Icons.add_shopping_cart_outlined
                            : Icons.sell_outlined),
                    size: 18,
                    color: pal.tint),
                title: Text(r.note,
                    style: TextStyle(fontSize: 13, color: pal.label)),
                subtitle: r.date.length >= 10
                    ? Text(r.date.substring(0, 10),
                        style: TextStyle(fontSize: 10.5, color: pal.secondary))
                    : null,
                trailing: Text(
                    '${r.type == 'income' ? '+' : '-'}$sym${fmtMoney(r.amount)}',
                    style: TextStyle(
                        fontSize: 12.5,
                        color: r.type == 'income' ? pal.posGreen : pal.red)),
              ),
          ]),
      ],
    );
  }

  Widget _summaryCard(double mv, double cost, double profit, double cash,
      String main, String sym) {
    final up = profit >= 0;
    final color = profit == 0 ? pal.secondary : (up ? pal.red : pal.posGreen);
    final ratio = cost <= 0 ? 0.0 : profit / cost * 100;
    String money(num v) => hide ? '****' : '$sym${fmtMoney(v)}';
    final profitText =
        hide ? '****' : '${up && profit > 0 ? '+' : ''}$sym${fmtMoney(profit)}';
    // 收益率单独放在第二行，避免和金额挤在一列被 ellipsis 截断（如 -7.04% 只显示 -7.0...）
    final ratioText =
        hide ? null : '${ratio >= 0 ? '+' : ''}${ratio.toStringAsFixed(2)}%';

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: BorderRadius.circular(kRadiusCard),
        boxShadow: softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('总市值（$main）',
                  style: TextStyle(fontSize: 11.5, color: pal.tertiary)),
              const Spacer(),
              if (_refreshing)
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: pal.secondary),
                )
              else
                Text(tr('自动刷新'),
                    style: TextStyle(fontSize: 10.5, color: pal.tertiary)),
            ],
          ),
          const SizedBox(height: 3),
          Text(hide ? '****' : '$sym${fmtMoney(mv)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.6,
                  color: pal.label)),
          const SizedBox(height: 12),
          Row(
            children: [
              _metric('持仓成本', money(cost), pal.label),
              _metric('总盈亏', profitText, color, sub: ratioText),
              _metric('现金', money(cash), pal.label, onTap: _editCash),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metric(String label, String value, Color color,
          {VoidCallback? onTap, String? sub}) =>
      Expanded(
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(label,
                      style: TextStyle(fontSize: 10.5, color: pal.tertiary)),
                  if (onTap != null) ...[
                    const SizedBox(width: 3),
                    Icon(Icons.edit_outlined, size: 11, color: pal.tertiary),
                  ],
                ],
              ),
              const SizedBox(height: 3),
              Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w700, color: color)),
              if (sub != null) ...[
                const SizedBox(height: 1),
                Text(sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: color)),
              ],
            ],
          ),
        ),
      );

  Widget _holdingRow(StockHolding h) {
    final closed = h.raw['closed'] == true;
    final realized = h.raw['realizedPnl'] is num
        ? (h.raw['realizedPnl'] as num).toDouble()
        : 0.0;
    final up = closed ? realized >= 0 : h.profit >= 0;
    final color = (closed ? realized == 0 : h.profit == 0)
        ? pal.secondary
        : (up ? pal.red : pal.posGreen);
    final sym = symbolOf(h.currency);
    final sharesText = h.shares == h.shares.roundToDouble()
        ? '${h.shares.toInt()}'
        : fmtMoney(h.shares, decimals: 2);
    // 现价缺失（手工新增还没拉到行情）显示「—」，不再按 0 计算出 -100% 盈亏
    final priceText = hide
        ? '****'
        : (h.price <= 0
            ? '—'
            : '$sym${fmtMoney(h.price, decimals: _isFund ? 4 : 2)}');
    final subText = closed
        ? '${h.code} · 已清仓 ${h.raw['closedAt'] ?? ''} · 已实现 $sym${fmtMoney(realized)}'
        : _isFund
            ? '${h.code} · $sharesText 份 · 净值 $priceText'
            : '${stockMarketLabel(h.market)} · ${h.code} · $sharesText 股'
                ' · 现价 $priceText';
    return InkWell(
      onTap: () => _editHolding(h),
      // 长按弹操作菜单：买入 / 卖出 / 分红（分红此前完全没有入口）
      onLongPress: () => _holdingMenu(h),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
        child: Row(
          children: [
            iconTile(
                icon: _isFund ? 'svg:fund' : 'svg:stock',
                fallback: h.name,
                color: '#1E9E63',
                size: 38,
                radius: 11),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(h.name.isEmpty ? h.code : h.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: pal.label)),
                  const SizedBox(height: 3),
                  Text(subText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: pal.secondary)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                    hide
                        ? '****'
                        : (closed ? '已清仓' : '$sym${fmtMoney(h.marketValue)}'),
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: pal.label)),
                const SizedBox(height: 3),
                Text(
                    hide
                        ? '****'
                        : closed
                            ? '${realized > 0 ? '+' : ''}$sym${fmtMoney(realized)}'
                            : '${up && h.profit > 0 ? '+' : ''}$sym${fmtMoney(h.profit)}',
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: color)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 添加 / 编辑持仓表单
class HoldingSheet extends StatefulWidget {
  final StockHolding? holding;

  /// 基金模式：单位为「份」，不区分 A股/港股/美股，也不走股票搜索
  final bool fund;

  /// 新持仓使用的币种（基金按账户主币种，股票按市场推导）
  final String? currency;

  const HoldingSheet(
      {super.key, this.holding, this.fund = false, this.currency});

  @override
  State<HoldingSheet> createState() => _HoldingSheetState();
}

class _HoldingSheetState extends State<HoldingSheet> {
  late String _market;
  late final TextEditingController _code;
  late final TextEditingController _name;
  late final TextEditingController _shares;
  late final TextEditingController _cost;
  late final TextEditingController _price;
  late final TextEditingController _search;
  bool _searching = false;
  List<StockSearchItem> _results = const [];

  bool get _editing => widget.holding != null;
  String get _unit => widget.fund ? '份' : '股';

  @override
  void initState() {
    super.initState();
    final h = widget.holding;
    _market = h?.market ?? 'cn';
    _code = TextEditingController(text: h?.code ?? '');
    _name = TextEditingController(text: h?.name ?? '');
    _shares = TextEditingController(text: _numText(h?.shares ?? 0));
    _cost = TextEditingController(text: _numText(h?.cost ?? 0));
    _price = TextEditingController(text: _numText(h?.price ?? 0));
    _search = TextEditingController();
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _shares.dispose();
    _cost.dispose();
    _price.dispose();
    _search.dispose();
    super.dispose();
  }

  static String _numText(num v) {
    if (v.isNaN || v.isInfinite) return '0';
    if (v == v.roundToDouble()) return '${v.toInt()}';
    return '$v';
  }

  void _toast(String text) {
    showAppToast(context, text);
  }

  Future<void> _doSearch() async {
    final kw = _search.text.trim();
    if (kw.isEmpty) return;
    setState(() {
      _searching = true;
      _results = const [];
    });
    try {
      final list = await searchStocks(kw);
      if (!mounted) return;
      setState(() => _results = list);
      if (list.isEmpty) _toast('没有找到相关股票，可直接填写代码');
    } catch (_) {
      if (mounted) _toast('搜索失败，请检查网络或直接填写代码');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  /// 选中搜索结果：自动填市场 / 代码 / 名称，并拉一次现价。
  Future<void> _pick(StockSearchItem r) async {
    setState(() {
      _market = r.market;
      _code.text = r.code;
      _name.text = r.name;
      _results = const [];
      _search.clear();
    });
    try {
      final quotes = await fetchStockQuotes([
        StockHolding(<String, dynamic>{
          'id': '__tmp__',
          'code': r.code,
          'market': r.market,
        })
      ]);
      final q = quotes['__tmp__'];
      if (q != null && mounted) {
        setState(() {
          _price.text = _numText(q.price);
          if (q.name.trim().isNotEmpty) _name.text = q.name.trim();
        });
      }
    } catch (_) {
      // 行情失败不影响选择，进入持仓页后会自动刷新
    }
  }

  /// 按平台（京东金融/天天基金）显示的持有收益反推精确买入净值，
  /// 抵消平台成本单价只显示 4 位带来的盈亏误差，让 App 盈亏与平台对齐。
  Future<void> _calibrateProfit() async {
    final shares = inputDouble(_shares.text.trim());
    if (shares <= 0) {
      _toast('请先填写持仓份额');
      return;
    }
    var p = inputDouble(_price.text.trim());
    if (p <= 0) p = widget.holding?.price.toDouble() ?? 0; // 净值留空时用接口净值
    if (p <= 0) {
      _toast('请先获取最新净值再校准');
      return;
    }
    final r = await appAskNumberWithOption(
      context,
      title: '平台持有收益',
      prefix: '¥',
      options: const ['盈利', '亏损'],
      optionIndex: 1, // 亏损更常见，默认选中
      decimals: 2,
    );
    if (r == null || !mounted) return;
    final signed = r.option == 0 ? r.amount : -r.amount;
    final cost = calibratedCostFromProfit(
      shares: shares,
      price: p,
      platformProfit: signed,
    );
    if (cost == null) {
      _toast('无法校准，请检查份额与收益');
      return;
    }
    setState(() => _cost.text = _numText(cost));
    _toast('买入净值已校准为 ${cost.toStringAsFixed(6)}');
  }

  void _save() {
    final code = _code.text.trim().toUpperCase();
    if (code.isEmpty) {
      _toast(widget.fund ? '请填写基金代码' : '请填写股票代码');
      return;
    }
    final shares = inputDouble(_shares.text.trim());
    if (shares <= 0) {
      _toast('请填写持仓数量（$_unit）');
      return;
    }
    final cost = inputDouble(_cost.text.trim());
    final price = inputDouble(_price.text.trim());
    final h = widget.holding;
    Navigator.pop(context, <String, dynamic>{
      'id': h?.id ?? 'sh_${DateTime.now().microsecondsSinceEpoch}',
      'code': code,
      'name': _name.text.trim().isEmpty ? code : _name.text.trim(),
      'market': _market,
      'shares': shares,
      'cost': cost,
      'price': price,
      'currency': widget.fund
          ? (widget.currency?.trim().isNotEmpty == true
              ? widget.currency!.trim()
              : 'CNY')
          : stockCurrencyOf(_market),
      'updatedAt': h?.updatedAt ?? '',
    });
  }

  Future<void> _delete() async {
    final ok =
        await askConfirm(context, '删除持仓', '删除后不可恢复，账户余额会同步减少。', okText: '删除');
    if (ok == true && mounted) {
      Navigator.pop(context, <String, dynamic>{'_delete': true});
    }
  }

  @override
  Widget build(BuildContext context) {
    final hint = widget.fund
        ? '如 000001'
        : _market == 'us'
            ? '如 AAPL'
            : _market == 'hk'
                ? '如 00700'
                : '如 600519';
    return Container(
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                        _editing
                            ? (widget.fund ? '编辑基金' : '编辑持仓')
                            : (widget.fund ? '添加基金' : '添加持仓'),
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: pal.label)),
                    const Spacer(),
                    if (_editing)
                      TextButton(
                        onPressed: _delete,
                        child: Text(tr('删除'),
                            style: TextStyle(fontSize: 14, color: pal.red)),
                      ),
                  ],
                ),
                if (_editing) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _tradePill('加仓', Icons.add, pal.tint, () {
                          Navigator.pop(
                              context, <String, dynamic>{'_trade': 'buy'});
                        }),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _tradePill('减仓', Icons.remove, pal.orange, () {
                          Navigator.pop(
                              context, <String, dynamic>{'_trade': 'sell'});
                        }),
                      ),
                    ],
                  ),
                ],
                if (!widget.fund) ...[
                  const SizedBox(height: 6),
                  _marketSegment(),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    decoration: appInputDecoration(
                      labelText: '搜索股票',
                      hintText: '代码 / 名称 / 拼音，如 茅台、00700、AAPL',
                    ).copyWith(
                      suffixIcon: _searching
                          ? const Padding(
                              padding: EdgeInsets.all(13),
                              child: SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2)),
                            )
                          : IconButton(
                              icon: Icon(Icons.search,
                                  size: 20, color: pal.secondary),
                              onPressed: _doSearch,
                            ),
                    ),
                    onSubmitted: (_) => _doSearch(),
                  ),
                  if (_results.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      decoration: BoxDecoration(
                        color: pal.surfaceAlt,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: [
                          for (var i = 0; i < _results.length; i++) ...[
                            if (i > 0)
                              Divider(height: 0.5, color: pal.separator),
                            optionRow(
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                              title: _results[i].name,
                              sub:
                                  '${_results[i].code} · ${stockMarketLabel(_results[i].market)}',
                              right: Text(_results[i].label,
                                  style:
                                      TextStyle(fontSize: 12, color: pal.tint)),
                              onTap: () => _pick(_results[i]),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: _code,
                  textCapitalization: TextCapitalization.characters,
                  decoration: appInputDecoration(
                      labelText: widget.fund ? '基金代码' : '股票代码', hintText: hint),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _name,
                  decoration: appInputDecoration(
                      labelText: widget.fund ? '名称（可选）' : '名称（可选，行情会补全）'),
                ),
                const SizedBox(height: 10),
                appNumberField(context,
                    label: widget.fund ? '持仓份额（份）' : '持仓数量（股）',
                    ctl: _shares,
                    onChanged: () => setState(() {})),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: appNumberField(context,
                          label: widget.fund ? '买入净值' : '成本价',
                          ctl: _cost,
                          decimals: widget.fund ? 4 : 2,
                          onChanged: () => setState(() {})),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: appNumberField(context,
                          label: widget.fund ? '最新净值（可留空）' : '现价（可留空）',
                          ctl: _price,
                          decimals: widget.fund ? 4 : 2,
                          onChanged: () => setState(() {})),
                    ),
                  ],
                ),
                if (widget.fund && _editing) ...[
                  const SizedBox(height: 10),
                  GestureDetector(
                    onTap: _calibrateProfit,
                    behavior: HitTestBehavior.opaque,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: pal.tint.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                            color: pal.tint.withValues(alpha: 0.25),
                            width: 0.5),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.tune, size: 16, color: pal.tint),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(tr('按平台收益校准成本'),
                                    style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: pal.tint)),
                                const SizedBox(height: 2),
                                Text(tr('填入京东金融/天天基金显示的持有收益，自动对齐盈亏'),
                                    style: TextStyle(
                                        fontSize: 10, color: pal.secondary)),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right, size: 16, color: pal.tint),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                    widget.fund
                        ? '计价币种：${widget.currency?.trim().isNotEmpty == true ? widget.currency!.trim() : 'CNY'} · 净值自动更新（天天基金），留空时以接口净值为准'
                        : '计价币种：${stockCurrencyOf(_market)} · 现价留空时进入页面会自动获取行情',
                    style: TextStyle(fontSize: 10.5, color: pal.tertiary)),
                const SizedBox(height: 16),
                primaryButton(
                    _editing ? '保存修改' : (widget.fund ? '添加基金' : '添加持仓'), _save),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 编辑持仓页里的「加仓 / 减仓」入口按钮
  Widget _tradePill(
      String label, IconData icon, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 4),
            Text(label,
                style: TextStyle(
                    fontSize: 13.5, fontWeight: FontWeight.w600, color: color)),
          ],
        ),
      ),
    );
  }

  Widget _marketSegment() {
    return icosSegmented(
      const [('cn', 'A股'), ('hk', '港股'), ('us', '美股')],
      _market,
      (v) => setState(() => _market = v),
      expanded: true,
      height: 42,
      selectedColor: pal.tint,
    );
  }
}

/// 加仓 / 减仓表单：只收集成交价与数量，份额、成本与现金由持仓页计算
class TradeSheet extends StatefulWidget {
  final StockHolding holding;
  final bool buy;
  final String unit;
  final bool fund;

  const TradeSheet({
    super.key,
    required this.holding,
    required this.buy,
    required this.unit,
    this.fund = false,
  });

  @override
  State<TradeSheet> createState() => _TradeSheetState();
}

class _TradeSheetState extends State<TradeSheet> {
  late final TextEditingController _price;
  final TextEditingController _qty = TextEditingController();

  @override
  void initState() {
    super.initState();
    final h = widget.holding;
    final p = h.price > 0 ? h.price : h.cost;
    _price = TextEditingController(text: _numText(p));
  }

  @override
  void dispose() {
    _price.dispose();
    _qty.dispose();
    super.dispose();
  }

  static String _numText(num v) {
    if (v.isNaN || v.isInfinite) return '0';
    if (v == v.roundToDouble()) return '${v.toInt()}';
    return '$v';
  }

  void _toast(String text) {
    showAppToast(context, text);
  }

  void _submit() {
    final qty = inputDouble(_qty.text.trim());
    if (qty <= 0) {
      _toast('请填写${widget.buy ? '加仓' : '减仓'}数量（${widget.unit}）');
      return;
    }
    final held = widget.holding.shares.toDouble();
    if (!widget.buy && qty > held) {
      _toast('最多可减仓 ${_numText(held)} ${widget.unit}');
      return;
    }
    final price = inputDouble(_price.text.trim());
    if (price <= 0) {
      _toast('请填写成交价格');
      return;
    }
    Navigator.pop(context, <String, dynamic>{'qty': qty, 'price': price});
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.holding;
    final sym = symbolOf(h.currency);
    final name = h.name.isEmpty ? h.code : h.name;
    final held = h.shares.toDouble();
    final qty = inputDouble(_qty.text.trim());
    final price = inputDouble(_price.text.trim());
    final amount = qty * price;
    final after = widget.buy ? held + qty : (held - qty).clamp(0, held);
    return Container(
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('${widget.buy ? '加仓' : '减仓'} · $name',
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: pal.label)),
                const SizedBox(height: 6),
                Text(
                    '当前持仓 ${_numText(held)} ${widget.unit}'
                    ' · 成本 ${sym}${fmtMoney(h.cost, decimals: widget.fund ? 4 : 2)}'
                    ' · ${widget.fund ? '净值' : '现价'} ${sym}${fmtMoney(h.price, decimals: widget.fund ? 4 : 2)}',
                    style: TextStyle(fontSize: 11.5, color: pal.secondary)),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: appNumberField(context,
                          label: '成交价格',
                          ctl: _price,
                          decimals: widget.fund ? 4 : 2,
                          onChanged: () => setState(() {})),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: appNumberField(context,
                          label:
                              '${widget.buy ? '加仓' : '减仓'}数量（${widget.unit}）',
                          ctl: _qty,
                          onChanged: () => setState(() {})),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                    '成交金额 ${sym}${fmtMoney(amount)}'
                    ' · 操作后持仓 ${_numText(after)} ${widget.unit}',
                    style: TextStyle(fontSize: 11.5, color: pal.secondary)),
                const SizedBox(height: 6),
                Text(
                    widget.buy
                        ? '成交金额会从账户现金中扣除，并按加权平均更新成本'
                        : '成交金额会计入账户现金；减到 0 时自动移除该持仓',
                    style: TextStyle(fontSize: 10.5, color: pal.tertiary)),
                const SizedBox(height: 16),
                primaryButton('确认${widget.buy ? '加仓' : '减仓'}', _submit),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
