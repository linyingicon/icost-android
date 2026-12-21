import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 订阅与固定扣款：自动识别每月固定支出，可一键转周期（对齐 Web openSubscriptionPage）
class SubscriptionPage extends StatefulWidget {
  final AppController controller;
  const SubscriptionPage({super.key, required this.controller});

  @override
  State<SubscriptionPage> createState() => _SubscriptionPageState();
}

class _SubscriptionPageState extends State<SubscriptionPage> {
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

  Map<String, dynamic> get _settings =>
      widget.controller.store!.state.settings.raw;

  bool _converted(String key) =>
      (_settings['subConv'] is Map) &&
      (_settings['subConv'] as Map)[key] != null;

  int _dayOf(String key) {
    final m = _settings['subConv'];
    if (m is! Map) return 1;
    final v = m[key];
    if (v is Map && v['day'] is num) return (v['day'] as num).toInt();
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const Scaffold(body: SizedBox.shrink());
    final all = store.subScan();
    final ignores = (_settings['subIgnores'] is Map)
        ? _settings['subIgnores'] as Map
        : <String, dynamic>{};
    final items = all
        .where((x) => ignores[x.key] != true && ignores[x.key] != 1)
        .toList();
    final pending = items.where((x) => !_converted(x.key)).toList();
    final converted = items.where((x) => _converted(x.key)).length;
    final ups = items.where((x) => x.pct != null && x.pct! > 0).toList();
    final symbol = symbolOf(store.baseCurrency());
    final total = pending.fold<double>(
        0, (s, x) => s + store.toBase(x.amount, x.currency));

    return IcosPage(
      title: '订阅与固定扣款',
      children: [
        Container(
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
          decoration: BoxDecoration(
              color: pal.tint, borderRadius: BorderRadius.circular(20)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('每月固定扣款合计'),
                  style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.82))),
              const SizedBox(height: 6),
              Text('$symbol${fmtMoney(total)}',
                  style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                      color: Colors.white)),
              const SizedBox(height: 6),
              Text(
                '${pending.isNotEmpty ? '${pending.length} 项待转 · ' : ''}'
                '${converted > 0 ? '$converted 项已转周期 · ' : ''}'
                '${ups.isNotEmpty ? '${ups.length} 项涨价 · ' : ''}'
                '一年约 $symbol${fmtMoney(total * 12, decimals: 0)}',
                style: TextStyle(
                    fontSize: 11,
                    height: 1.6,
                    color: Colors.white.withValues(alpha: 0.82)),
              ),
            ],
          ),
        ),
        if (ups.isNotEmpty) ...[
          groupTitle('价格变动'),
          card([
            for (final it in ups)
              optionRow(
                icon: Icons.trending_up,
                title: it.name,
                sub:
                    '$symbol${fmtMoney(it.prevAmount)} → $symbol${fmtMoney(it.amount)} · '
                    '+${(it.pct! * 100).round()}% · ${it.lastDate.substring(0, 10)} 起',
                right: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                      color: pal.redSoft,
                      borderRadius: BorderRadius.circular(6)),
                  child: Text(tr('涨价'),
                      style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: pal.red)),
                ),
              ),
          ]),
        ],
        if (items.isEmpty)
          emptyState(
            icon: Icons.subscriptions_outlined,
            title: '没有识别到订阅',
            text: '同商户、同金额、间隔约 30 天的支出会自动出现在这里',
          )
        else
          card([
            for (final it in items)
              optionRow(
                icon: _converted(it.key)
                    ? Icons.check_circle_outline
                    : Icons.autorenew,
                title: it.name,
                sub: _converted(it.key)
                    ? '已转周期账单 · 每月 ${_dayOf(it.key)} 日 · 原 ${it.count} 次记录'
                    : '$symbol${fmtMoney(it.amount)}/月 · ${int.tryParse(it.next.substring(8, 10)) ?? 1} 日扣 · 已扣 ${it.count} 次',
                right: _converted(it.key)
                    ? Text(tr('已转周期'),
                        style: TextStyle(fontSize: 12, color: pal.secondary))
                    : GestureDetector(
                        onTap: () => _convert(store, it),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                              color: pal.blueSoft,
                              borderRadius: BorderRadius.circular(8)),
                          child: Text(tr('转周期'),
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: pal.tint)),
                        ),
                      ),
                onTap: () {
                  ignores[it.key] = 1;
                  widget.controller.commit();
                  _refresh();
                  showAppToast(context, '已忽略「${it.name}」');
                },
              ),
          ]),
        // 被忽略的订阅可在这里找回，避免误点一次永久消失
        if (ignores.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: GestureDetector(
              onTap: () => _showIgnored(all, ignores),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                    color: pal.surface,
                    borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Icon(Icons.restore_outlined, size: 17, color: pal.secondary),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Text('已忽略 ${ignores.length} 项 · 点此查看并恢复',
                          style:
                              TextStyle(fontSize: 13, color: pal.secondary))),
                  Icon(Icons.chevron_right, size: 16, color: pal.chevron),
                ]),
              ),
            ),
          ),
        fieldHint('同名备注、间隔 25–35 天的支出识别为订阅，点一行可忽略或转周期账单。'),
      ],
    );
  }

  /// 列出已忽略的订阅，点一行即恢复（清除忽略标记）
  void _showIgnored(List<dynamic> all, Map ignores) {
    final keys = all.map<dynamic>((x) => x.key).toList();
    showAppSheet<void>(
        context: context,
        builder: (ctx) => SafeArea(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                  child: Row(children: [
                    Text(tr('已忽略的订阅'),
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: pal.label)),
                    const Spacer(),
                    Text(tr('点一行恢复'),
                        style: TextStyle(fontSize: 11, color: pal.secondary)),
                  ]),
                ),
                for (final key in keys)
                  if (ignores[key] == true || ignores[key] == 1)
                    optionRow(
                      icon: Icons.restore,
                      title: '${all.firstWhere((x) => x.key == key).name}',
                      right: Text(tr('恢复'),
                          style: TextStyle(fontSize: 14, color: pal.tint)),
                      onTap: () {
                        ignores.remove(key);
                        widget.controller.commit();
                        _refresh();
                        Navigator.pop(ctx);
                        showAppToast(context, '已恢复订阅');
                      },
                    ),
                const SizedBox(height: 10),
              ]),
            ));
  }

  void _convert(Store store, SubItem it) {
    final day = int.tryParse(it.next.substring(8, 10)) ?? 1;
    final res = store.addPeriodicBill({
      'name': it.name,
      'amount': it.amount,
      'type': 'expense',
      'catId': it.catId,
      'accountId': it.accountId,
      'freq': 'month',
      'interval': 1,
      'day': day,
    });
    if (res.isNotEmpty) {
      final conv = (_settings['subConv'] is Map)
          ? _settings['subConv'] as Map
          : <String, dynamic>{};
      _settings['subConv'] = conv;
      conv[it.key] = {'day': day, 'at': it.lastDate};
    }
    widget.controller.commit();
    _refresh();
    showAppToast(
        context, res.isNotEmpty ? '已转为周期账单 · 每月 $day 日自动记' : '转为周期账单失败');
  }
}
