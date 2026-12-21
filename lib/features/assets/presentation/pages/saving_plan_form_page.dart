import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/widgets/account_picker.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 新建存钱计划：点存钱方法后进入，可配置名称/日期/参数/账户/备注并实时测算。
/// 对齐 Web openNewPlan(methodId)。
class SavingPlanFormPage extends StatefulWidget {
  final AppController controller;
  final String
      method; // daily365 / week52 / month12 / fixedDaily / target / pool
  final String name;
  final String icon;

  const SavingPlanFormPage({
    super.key,
    required this.controller,
    required this.method,
    required this.name,
    required this.icon,
  });

  @override
  State<SavingPlanFormPage> createState() => _SavingPlanFormPageState();
}

class _SavingPlanFormPageState extends State<SavingPlanFormPage> {
  late TextEditingController _name;
  late TextEditingController _note;
  late TextEditingController _base;
  late TextEditingController _target;
  late TextEditingController _days;
  DateTime _start = DateTime.now();
  String? _accountId;

  Store get store => widget.controller.store!;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.name);
    _note = TextEditingController();
    _base = TextEditingController(
        text: switch (widget.method) {
      'daily365' => '1',
      'week52' => '10',
      'month12' => '1000',
      'fixedDaily' => '10',
      _ => '10',
    });
    _target = TextEditingController(text: '10000');
    _days =
        TextEditingController(text: widget.method == 'pool' ? '180' : '365');
    final usable = store.state.accounts
        .where((a) => a.id != 'saving' && !a.hidden)
        .toList();
    _accountId = usable.isEmpty ? null : usable.first.id;
  }

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    _base.dispose();
    _target.dispose();
    _days.dispose();
    super.dispose();
  }

  ({
    double target,
    int days,
    double base,
    String period,
    String count,
    String range
  }) _calc() {
    final b = inputNumber(_base.text.trim());
    switch (widget.method) {
      case 'daily365':
        final base = b <= 0 ? 1.0 : b.toDouble();
        return (
          target: base * 66795,
          days: 365,
          base: base,
          period: '每天递增 $base',
          count: '365 天',
          range: '$base → ${base * 365}'
        );
      case 'week52':
        final base = b <= 0 ? 10.0 : b.toDouble();
        return (
          target: base * 1378,
          days: 364,
          base: base,
          period: '每周递增 $base',
          count: '52 周',
          range: '$base → ${base * 52}'
        );
      case 'month12':
        final base = b <= 0 ? 1000.0 : b.toDouble();
        return (
          target: base * 12,
          days: 365,
          base: base,
          period: '每月固定 $base',
          count: '12 个月',
          range: '每月 $base'
        );
      case 'fixedDaily':
        final base = b <= 0 ? 10.0 : b.toDouble();
        return (
          target: base * 365,
          days: 365,
          base: base,
          period: '每天固定 $base',
          count: '365 天',
          range: '每天 $base'
        );
      default:
        final t = (inputNumber(_target.text.trim())).toDouble();
        final d = (inputNumber(_days.text.trim())).toInt();
        return (
          target: t,
          days: d <= 0 ? 365 : d,
          base: 0,
          period: '每天约存 ${d <= 0 ? 0 : (t / d).ceil()}',
          count: '${d <= 0 ? 365 : d} 天',
          range: '第 1 ~ ${d <= 0 ? 365 : d} 天'
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final symbol = symbolOf(store.baseCurrency());
    final c = _calc();
    final isTarget = widget.method == 'target' || widget.method == 'pool';
    return IcosPage(
      title: '新建存钱计划',
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      children: [
        // Hero
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(16)),
          child: Row(
            children: [
              iconTile(
                  icon: widget.icon,
                  fallback: widget.name,
                  color: '#0A84FF',
                  size: 52,
                  radius: 14),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.name,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: pal.label)),
                    const SizedBox(height: 3),
                    Text(_desc(widget.method, symbol),
                        style: TextStyle(fontSize: 11.5, color: pal.secondary)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _section('计划设置', [
          _field('计划名称', _name, hint: '给计划起个名字'),
          _dateRow('起始日期', _start, () async {
            final picked = await showAppDatePicker(
              context: context,
              initialDate: _start,
              firstDate: DateTime(2020),
              lastDate: DateTime(2035),
            );
            if (picked != null) setState(() => _start = picked);
          }),
          if (isTarget) ...[
            _field('目标金额', _target, number: true, hint: '0.00'),
            _field('期限（天）', _days, number: true, hint: '365'),
          ] else
            _field(_baseLabel(widget.method), _base,
                number: true, hint: '0.00'),
        ]),
        const SizedBox(height: 16),
        // 存钱测算
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(16)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(Icons.pie_chart_outline, size: 16, color: pal.tint),
                const SizedBox(width: 6),
                Text(tr('存钱测算'),
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: pal.label)),
              ]),
              const SizedBox(height: 10),
              Text('$symbol${fmtMoney(c.target)}',
                  style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: pal.tint)),
              Text(tr('到期预计存入'),
                  style: TextStyle(fontSize: 11, color: pal.secondary)),
              const SizedBox(height: 10),
              _calcRow('存入节奏', c.period),
              _calcRow('计划周期', c.count),
              _calcRow('金额范围', c.range),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _section('更多选项', [
          _accountRow(),
          _field('备注', _note, hint: '可选'),
        ]),
      ],
      footer: SizedBox(
        width: double.infinity,
        height: 46,
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: pal.tint,
            foregroundColor: Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: _create,
          child: Text(tr('创建计划'),
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        ),
      ),
    );
  }

  String _desc(String method, String symbol) => switch (method) {
        'daily365' => '每天递增 1 元，一年存下 $symbol${fmtMoney(66795, decimals: 0)}',
        'week52' => '每周递增 10 元，52 周存 $symbol${fmtMoney(13780, decimals: 0)}',
        'month12' => '每月一笔定期，12 个月攒 $symbol${fmtMoney(12000, decimals: 0)}',
        'fixedDaily' => '每天固定存一笔，积少成多',
        'pool' => '旅行、家电这类一次性开销，攒够就用',
        _ => '设定目标金额，平均分摊到每天',
      };

  String _baseLabel(String method) => switch (method) {
        'daily365' => '每日递增（元）',
        'week52' => '每周递增（元）',
        'month12' => '每月存入（元）',
        'fixedDaily' => '每天存入（元）',
        _ => '每期金额（元）',
      };

  Widget _section(String title, List<Widget> rows) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [groupTitle(title), card(rows)],
      );

  Widget _field(String label, TextEditingController ctl,
          {bool number = false, String? hint}) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Row(
          children: [
            SizedBox(
                width: 88,
                child: Text(label,
                    style: TextStyle(fontSize: 13, color: pal.label))),
            Expanded(
              child: TextField(
                controller: ctl,
                keyboardType: number
                    ? TextInputType.numberWithOptions(decimal: true)
                    : null,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: hint,
                  border: InputBorder.none,
                  isDense: true,
                  hintStyle: TextStyle(fontSize: 13, color: pal.tertiary),
                ),
                style: TextStyle(fontSize: 13, color: pal.label),
              ),
            ),
          ],
        ),
      );

  Widget _dateRow(String label, DateTime date, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(
            children: [
              SizedBox(
                  width: 88,
                  child: Text(label,
                      style: TextStyle(fontSize: 13, color: pal.label))),
              Expanded(
                  child: Text(
                      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
                      style: TextStyle(fontSize: 13, color: pal.label))),
              Icon(Icons.chevron_right, size: 16, color: pal.tertiary),
            ],
          ),
        ),
      );

  Widget _accountRow() {
    final acc = store.account(_accountId);
    return GestureDetector(
      onTap: () => _pickAccount(),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(
          children: [
            SizedBox(
                width: 88,
                child: Text(tr('存入账户'),
                    style: TextStyle(fontSize: 13, color: pal.label))),
            Expanded(
                child: Text(acc?.name ?? '不关联账户',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: pal.label))),
            Icon(Icons.chevron_right, size: 16, color: pal.tertiary),
          ],
        ),
      ),
    );
  }

  Future<void> _pickAccount() async {
    // 对齐 Web：即使没有可用账户，也保留「不关联账户」选项，避免弹层只剩标题的残缺状态
    // Reward+ 积分账户不能作为存钱存入账户（积分只能走「改积分」入口）
    final usable = store.state.accounts
        .where((a) => a.id != 'saving' && !a.hidden && a.type != 'rc')
        .toList();
    final picked = await showAccountPicker(
      context,
      title: '选择存入账户',
      accounts: usable,
      selectedId: _accountId,
      allowNone: true,
      noneLabel: '不关联账户',
      noneIcon: Icons.link_off,
      emptyText: '暂无可用账户，可先在「资产」中添加，或选择不关联账户',
    );
    if (picked != null) {
      setState(() => _accountId = picked.isEmpty ? null : picked);
    }
  }

  Widget _calcRow(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Text(k, style: TextStyle(fontSize: 12, color: pal.secondary)),
            const Spacer(),
            Text(v,
                style: TextStyle(
                    fontSize: 12,
                    color: pal.label,
                    fontWeight: FontWeight.w500)),
          ],
        ),
      );

  void _create() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      showAppToast(context, '请填写计划名称');
      return;
    }
    final c = _calc();
    if (c.target <= 0) {
      showAppToast(context, '请填写有效的金额');
      return;
    }
    store.addSavingPlan({
      'name': name,
      'target': c.target,
      'days': c.days,
      'method': widget.method,
      'base': c.base,
      'start':
          '${_start.year}-${_start.month.toString().padLeft(2, '0')}-${_start.day.toString().padLeft(2, '0')}',
      'accountId': _accountId,
      'note': _note.text.trim(),
      'icon': widget.icon,
    });
    widget.controller.commit();
    Navigator.pop(context, true);
    showAppToast(context, '计划已创建');
  }
}
