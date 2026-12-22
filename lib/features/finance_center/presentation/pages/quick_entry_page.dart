import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/utils/date_keys.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/domain/household_service.dart';
import 'package:youshu_app/features/finance_center/presentation/widgets/fin_common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';

/// 快捷记账：桌面小组件 / 长按快捷方式进入后的极简收入与支出录入页。
/// 只保留金额、分类、账户、日期与备注，两步完成记账；保存后自动返回。
class QuickEntryPage extends StatefulWidget {
  final AppController controller;

  /// 初始类型：expense（默认）/ income。
  final String? initialType;

  /// 保存成功后是否自动返回（从小组件 / 路由进入时为 true）。
  final bool popOnSaved;

  const QuickEntryPage({
    super.key,
    required this.controller,
    this.initialType,
    this.popOnSaved = true,
  });

  @override
  State<QuickEntryPage> createState() => _QuickEntryPageState();
}

class _QuickEntryPageState extends State<QuickEntryPage> {
  final _amountCtl = TextEditingController();
  final _noteCtl = TextEditingController();
  late String _type;
  String? _catId;
  String? _accountId;
  DateTime _date = DateTime.now();

  @override
  void initState() {
    super.initState();
    _type = widget.initialType == 'income' ? 'income' : 'expense';
    _defaults();
  }

  @override
  void dispose() {
    _amountCtl.dispose();
    _noteCtl.dispose();
    super.dispose();
  }

  void _defaults() {
    final store = widget.controller.store;
    if (store == null) return;
    _catId = store.state.categories
        .where((c) => c.type == _type)
        .map((c) => c.id)
        .cast<String?>()
        .firstWhere((_) => true, orElse: () => _type == 'income' ? 'salary' : 'other');
    for (final a in store.state.accounts) {
      if (a.id != 'saving' && !a.isDebt && store.canAccessAccount(a)) {
        _accountId = a.id;
        break;
      }
    }
  }

  Future<void> _pickCategory(Store store) async {
    final list = store.state.categories
        .where((c) => c.type == _type)
        .toList();
    if (list.isEmpty) return;
    final picked = await showAppPickerSheet(
      context,
      title: '选择分类',
      options: [for (final c in list) (c.id, c.name)],
      selected: _catId,
    );
    if (picked != null && mounted) setState(() => _catId = picked);
  }

  Future<void> _pickAccount(Store store) async {
    final list = store.state.accounts
        .where((a) => a.id != 'saving' && !a.isDebt && store.canAccessAccount(a))
        .toList();
    final picked = await showAppPickerSheet(
      context,
      title: '选择账户',
      options: [for (final a in list) (a.id, a.displayName)],
      selected: _accountId,
    );
    if (picked != null && mounted) setState(() => _accountId = picked);
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showAppDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1),
    );
    if (picked != null && mounted) {
      setState(() => _date = DateTime(picked.year, picked.month, picked.day));
    }
  }

  void _save(Store store) {
    if (!HouseholdService.canWrite(store)) {
      showAppToast(context, '当前身份为只读成员，不能新增账单');
      return;
    }
    final yuan = inputDouble(_amountCtl.text.trim());
    final cents = (yuan * 100).round();
    if (cents <= 0) {
      showAppToast(context, '请输入大于 0 的金额');
      return;
    }
    final now = DateTime.now();
    final d = _date;
    final dateStr =
        '${d.year}-${pad2(d.month)}-${pad2(d.day)}T${pad2(now.hour)}:${pad2(now.minute)}';
    store.addRecord(<String, dynamic>{
      'type': _type,
      'amount': cents / 100.0,
      'currency': store.baseCurrency(),
      'catId': _catId ?? (_type == 'income' ? 'salary' : 'other'),
      'accountId': _accountId,
      'note': _noteCtl.text.trim().isEmpty
          ? (store.category(_catId ?? '')?.name ?? (_type == 'income' ? '收入' : '支出'))
          : _noteCtl.text.trim(),
      'date': dateStr,
    });
    widget.controller.commit();
    showAppToast(context, '已记一笔 ${finAmt(store, cents / 100.0)}');
    if (widget.popOnSaved && Navigator.of(context).canPop()) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _amountCtl.clear();
        _noteCtl.clear();
      });
    }
  }

  String _dateLabel() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(_date).inDays;
    if (diff == 0) return '今天';
    if (diff == 1) return '昨天';
    if (diff == 2) return '前天';
    return dateKey(_date);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const SizedBox.shrink();
    final sym = symbolOf(store.baseCurrency());
    final cat = _catId == null ? null : store.category(_catId!);
    final acc = _accountId == null ? null : store.account(_accountId!);
    final today = DateTime.now();
    final quickDates = [
      ('今天', DateTime(today.year, today.month, today.day)),
      ('昨天', DateTime(today.year, today.month, today.day - 1)),
      ('前天', DateTime(today.year, today.month, today.day - 2)),
    ];

    return IcosPage(
      title: '快捷记账',
      children: [
        const SizedBox(height: 2),
        icosSegmented(
          const [('expense', '支出'), ('income', '收入')],
          _type,
          (v) {
            setState(() {
              _type = v;
              _defaults();
            });
          },
        ),
        const SizedBox(height: 12),
        finCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('金额（$sym）', style: TextStyle(fontSize: 12, color: pal.secondary)),
              const SizedBox(height: 4),
              TextField(
                controller: _amountCtl,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w700,
                    color: _type == 'income' ? pal.green : pal.label),
                decoration: InputDecoration(
                  hintText: '0.00',
                  border: InputBorder.none,
                  filled: false,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final v in const [10, 20, 50, 100, 200])
                    pillChip(
                      label: '+$v',
                      onTap: () {
                        final cur = inputDouble(_amountCtl.text.trim());
                        setState(() => _amountCtl.text = (cur + v).toStringAsFixed(0));
                      },
                    ),
                  pillChip(
                    label: '清空',
                    onTap: () => setState(() => _amountCtl.clear()),
                  ),
                ],
              ),
            ],
          ),
        ),
        finCard(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: Column(
            children: [
              _row(
                icon: Icons.category_outlined,
                label: '分类',
                value: cat == null ? '未分类' : cat.name,
                onTap: () => _pickCategory(store),
                color: _type == 'income' ? pal.green : pal.red,
              ),
              Container(height: 0.5, color: pal.separator),
              _row(
                icon: Icons.account_balance_wallet_outlined,
                label: '账户',
                value: acc?.name ?? '不指定账户',
                onTap: () => _pickAccount(store),
                color: pal.tint,
              ),
              Container(height: 0.5, color: pal.separator),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Icon(Icons.event_outlined, size: 18, color: pal.secondary),
                    const SizedBox(width: 10),
                    Text('日期',
                        style: TextStyle(fontSize: 13.5, color: pal.secondary)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 6,
                        children: [
                          for (final q in quickDates)
                            pillChip(
                              label: q.$1,
                              selected: _dateLabel() == q.$1,
                              onTap: () => setState(() => _date = q.$2),
                            ),
                        ],
                      ),
                    ),
                    navArrow(Icons.calendar_today_outlined, _pickDate, size: 17),
                  ],
                ),
              ),
              Container(height: 0.5, color: pal.separator),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(Icons.notes_outlined, size: 18, color: pal.secondary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _noteCtl,
                        decoration: InputDecoration(
                          hintText: '备注（可选）',
                          border: InputBorder.none,
                          filled: false,
                          isDense: true,
                        ),
                        style: TextStyle(fontSize: 13.5, color: pal.label),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text('将记录到 ${_dateLabel()} · ${cat?.name ?? '未分类'}'
            '${acc == null ? '' : ' · ${acc.displayName}'}',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, color: pal.secondary)),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: ElevatedButton(
            onPressed: () => _save(store),
            style: ElevatedButton.styleFrom(
              backgroundColor: _type == 'income' ? pal.green : pal.tint,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
            child: Text(tr('保存${_type == 'income' ? '收入' : '支出'}'),
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          ),
        ),
        if (widget.popOnSaved && Navigator.of(context).canPop()) ...[
          const SizedBox(height: 8),
          Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(tr('取消'), style: TextStyle(color: pal.secondary)),
            ),
          ),
        ],
      ],
    );
  }

  Widget _row({
    required IconData icon,
    required String label,
    required String value,
    required VoidCallback onTap,
    required Color color,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 10),
            Text(label, style: TextStyle(fontSize: 13.5, color: pal.secondary)),
            const Spacer(),
            Flexible(
              child: Text(value,
                  style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: pal.label),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 2),
            Icon(Icons.chevron_right, size: 16, color: pal.chevron),
          ],
        ),
      ),
    );
  }
}