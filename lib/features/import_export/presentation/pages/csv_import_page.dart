import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/finance_center/domain/bank_import_service.dart';
import 'package:youshu_app/features/import_export/domain/usecases/csv_import.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 微信 / 支付宝 / 银行 CSV 账单导入向导。
///
/// 流程：粘贴文本 → 字段映射 → 预览确认 → 批量入账。
/// 用户从账单 App 导出 CSV 后用文本编辑器打开复制，粘贴至此（自动转 UTF-8）。
class CsvImportPage extends StatefulWidget {
  final AppController controller;

  /// P2 E6：从 Excel（.xlsx）读出的二维表格直接进入字段映射步骤。
  final List<List<String>>? initialRows;

  /// 预填粘贴框文本（CSV / 其他表格文本）。
  final String? initialText;
  const CsvImportPage(
      {super.key, required this.controller, this.initialRows, this.initialText});

  @override
  State<CsvImportPage> createState() => _CsvImportPageState();
}

class _CsvImportPageState extends State<CsvImportPage> {
  AppController get c => widget.controller;

  int _step = 0; // 0 输入 1 映射 2 预览
  final _textCtl = TextEditingController();
  List<List<String>> _rows = const [];
  late Map<String, int> _mapping;
  CsvParseResult? _result;
  String _format = '通用 CSV';
  bool _importing = false;
  final Map<CsvBill, String> _billCats = {};

  @override
  void initState() {
    super.initState();
    if (widget.initialText != null) _textCtl.text = widget.initialText!;
    final rows = widget.initialRows;
    if (rows != null && rows.length >= 2) {
      _rows = rows;
      _mapping = CsvBills.guessMapping(rows.first);
      _format = CsvBills.detectFormat(rows.first);
      _textCtl.text = _rowsToCsv(rows);
      _step = 1;
    }
  }

  /// 把表格行重新序列化为 CSV 文本，复用后续预览 / 去重逻辑。
  String _rowsToCsv(List<List<String>> rows) => rows
      .map((r) => r
          .map((c) => '"${c.replaceAll('"', '""')}"')
          .join(','))
      .join('\r\n');

  @override
  void dispose() {
    _textCtl.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    showAppToast(context, msg);
  }

  void _parse() {
    final text = _textCtl.text.trim();
    if (text.isEmpty) {
      _toast('请先粘贴账单内容');
      return;
    }
    final table = CsvBills.split(text);
    if (table.length < 2) {
      _toast('未识别到有效数据行，请检查格式');
      return;
    }
    _rows = table;
    // 与解析器共用表头识别：带前置说明行的微信/支付宝账单也能正确取列名，
    // 并把表头整理到第 0 行供映射页展示。
    final headerIdx = CsvBills.headerIndex(table);
    final headers = table[headerIdx];
    _rows = [headers, ...table.skip(headerIdx + 1)];
    _mapping = CsvBills.guessMapping(headers);
    _format = CsvBills.detectFormat(headers);
    setState(() => _step = 1);
  }

  void _preview() {
    final store = c.store;
    if (store == null) return;
    final existing = store.state.records
        .map((r) => '${r.date.substring(0, r.date.length.clamp(0, 10))}|'
            '${r.amount.toStringAsFixed(2)}|${r.note}')
        .toList();
    _result = CsvBills.parse(
      _textCtl.text,
      mappingOverride: _mapping,
      existingFingerprints: existing,
    );
    if (_result!.isEmpty) {
      _toast('没有解析出有效账单，请检查字段映射');
      return;
    }
    _billCats.clear();
    for (final b in _result!.bills) {
      _billCats[b] = BankImportService.resolveCategory(store, b);
    }
    setState(() => _step = 2);
  }

  String _catName(Store store, CsvBill b) =>
      store.category(_billCats[b] ?? '')?.name ?? '未分类';

  Future<void> _pickBillCategory(Store store, CsvBill b) async {
    final list = store.state.categories
        .where((c) => c.type == (b.type == 'income' ? 'income' : 'expense'))
        .toList();
    if (list.isEmpty) return;
    final picked = await showAppPickerSheet(
      context,
      title: '选择分类 · ${b.note.isEmpty ? b.date : b.note}',
      options: [for (final c in list) (c.id, c.name)],
      selected: _billCats[b],
    );
    if (picked == null || !mounted) return;
    setState(() => _billCats[b] = picked);
  }

  /// 批量分类：选择一个分类应用到全部已勾选账单（按收支类型匹配）；
  /// 也可一键重新执行智能分类。
  Future<void> _batchCategorySheet(Store store) async {
    final selected = (_result?.bills ?? const <CsvBill>[])
        .where((b) => b.selected && !b.duplicate)
        .toList();
    if (selected.isEmpty) {
      _toast('没有勾选可导入的账单');
      return;
    }
    final cats = <String, String>{}; // id -> label
    for (final b in selected) {
      final type = b.type == 'income' ? 'income' : 'expense';
      final n = selected.where((e) => (e.type == 'income' ? 'income' : 'expense') == type).length;
      for (final c in store.state.categories.where((c) => c.type == type)) {
        cats[c.id] = '${c.name}（用于 $n 笔${type == 'income' ? '收入' : '支出'}）';
      }
    }
    await showAppSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            pickerHeader(title: '批量分类（${selected.length} 笔已勾选）'),
            pickerGroup([
              pickRow(
                title: '重新执行智能分类',
                sub: '按备注关键词重新猜测全部账单分类',
                icon: Icons.auto_awesome_outlined,
                iconColor: pal.tint,
                selected: false,
                onTap: () {
                  setState(() {
                    for (final b in (_result?.bills ?? const <CsvBill>[])) {
                      _billCats[b] = BankImportService.resolveCategory(store, b);
                    }
                  });
                  Navigator.pop(ctx);
                  _toast('已重新智能分类');
                },
              ),
              for (final e in cats.entries)
                pickRow(
                  title: e.value,
                  selected: _billCats.values.isNotEmpty &&
                      (_result?.bills ?? const <CsvBill>[])
                          .where((b) => b.selected && !b.duplicate)
                          .every((b) => _billCats[b] == e.key),
                  onTap: () {
                    final cat = store.category(e.key);
                    final type = cat?.type ?? 'expense';
                    var n = 0;
                    setState(() {
                      for (final b in (_result?.bills ?? const <CsvBill>[])) {
                        if (!b.selected || b.duplicate) continue;
                        if ((b.type == 'income' ? 'income' : 'expense') != type) continue;
                        _billCats[b] = e.key;
                        n++;
                      }
                    });
                    Navigator.pop(ctx);
                    _toast('已将 $n 笔账单分类设为「${cat?.name ?? e.key}」');
                  },
                ),
            ]),
          ],
        ),
      ),
    );
  }

  Future<void> _import() async {
    final store = c.store;
    final result = _result;
    if (store == null || result == null || _importing) return;
    final selected =
        result.bills.where((b) => b.selected && !b.duplicate).toList();
    if (selected.isEmpty) {
      _toast('没有勾选可导入的账单');
      return;
    }
    setState(() => _importing = true);

    // 原子导入：服务内预校验 → 写入 → 任一失败回滚已写入记录，不污染账本；
    // 解析阶段的无效行与重复项在结果页逐项列明，不应静默跳过账单。
    final outcome = BankImportService.importBills(
      store,
      bills: selected,
      format: _format,
      source: widget.initialRows != null ? 'excel' : 'csv',
      categoryOverrides: <String, String>{
        for (final b in selected) CsvBills.fingerprint(b): _billCats[b] ?? '',
      },
    );
    if (outcome.ok) c.commit();
    if (!mounted) return;
    setState(() {
      _importing = false;
      if (outcome.ok) {
        _result = null;
        _step = 0;
      }
    });
    if (!outcome.ok) {
      _toast(outcome.message);
      return;
    }
    await _showResult(outcome, result);
  }

  /// 导入结果：统计 + 跳过行错误报告 + 撤销入口（按导入批次原子撤销）。
  Future<void> _showResult(
    BankImportOutcome outcome,
    CsvParseResult result,
  ) async {
    final ok = outcome.importedCount;
    final dup = result.bills.where((b) => b.duplicate).length;
    final skipped = result.skipped;
    final batchId = '${outcome.batch?['id'] ?? ''}';
    if (!mounted) return;
    final action = await showAppSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('导入完成',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: pal.label)),
              const SizedBox(height: 10),
              Text('成功导入 $ok 笔账单（已记录导入批次，可整批撤销）',
                  style: TextStyle(fontSize: 14, color: pal.posGreen)),
              if (dup > 0)
                Text('检测到 $dup 笔重复账单（已默认不勾选）',
                    style: TextStyle(fontSize: 13, color: pal.orange)),
              if (skipped.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text('跳过 ${skipped.length} 行：',
                    style: TextStyle(fontSize: 13, color: pal.tertiary)),
                const SizedBox(height: 4),
                for (final s in skipped.take(8))
                  Text('· 第 ${s.row} 行：${s.reason}',
                      style: TextStyle(fontSize: 12, color: pal.tertiary)),
                if (skipped.length > 8)
                  Text('· ……共 ${skipped.length} 行',
                      style: TextStyle(fontSize: 12, color: pal.tertiary)),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: ok > 0 && batchId.isNotEmpty
                          ? () => Navigator.pop(ctx, 'undo')
                          : null,
                      style: OutlinedButton.styleFrom(foregroundColor: pal.red),
                      child: const Text('撤销导入'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(ctx, 'done'),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: pal.tint,
                          foregroundColor: Colors.white),
                      child: const Text('完成'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'undo') {
      final store = c.store;
      var removed = 0;
      if (store != null && batchId.isNotEmpty) {
        removed = BankImportService.undoBatch(store, batchId);
        c.commit();
      }
      if (mounted) _toast('已撤销导入，移除 $removed 笔账单');
      if (mounted) Navigator.of(context).pop();
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return IcosPage(
      title: '账单导入',
      subtitle: _step == 0
          ? '微信 / 支付宝 / 银行 CSV · Excel'
          : '$_format · ${_rows.length} 行',
      actions: [
        IconButton(
          icon: const Icon(Icons.help_outline, size: 20),
          tooltip: '如何使用',
          onPressed: _showHelp,
        ),
      ],
      footer: (_step == 2 && _result != null) ? _previewFooter() : null,
      children: [
        _stepper(),
        if (_step == 0) _inputStep(),
        if (_step == 1) _mappingStep(),
        if (_step == 2 && _result != null) _previewStep(),
      ],
    );
  }

  /// 预览步骤的底部固定操作栏：账单列表较长时按钮始终可见，便于直接确认导入。
  Widget _previewFooter() {
    final bills = _result!.bills;
    final selCount = bills.where((b) => b.selected && !b.duplicate).length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => setState(() => _step = 1),
                child: Text(tr('上一步')),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _importing ? null : _import,
                icon: _importing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check, size: 16),
                label: Text(_importing ? '导入中…' : '导入 $selCount 笔'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        fieldHint('默认按备注关键词智能分类；导入为原子操作，任一记录写入失败会回滚全部并保留原账本；重复项按「日期+金额+备注」判定。'),
      ],
    );
  }

  Widget _stepper() {
    final labels = ['粘贴账单', '字段映射', '确认导入'];
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
      child: Row(
        children: [
          for (int i = 0; i < 3; i++) ...[
            Expanded(
              child: Column(
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: i < _step
                          ? pal.green
                          : (i == _step ? pal.tint : pal.iconTile),
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      i < _step ? '✓' : '${i + 1}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: i <= _step ? Colors.white : pal.secondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(labels[i],
                      style: TextStyle(
                          fontSize: 11,
                          color: i == _step ? pal.tint : pal.tertiary)),
                ],
              ),
            ),
            if (i < 2) Container(width: 1, height: 1),
          ],
        ],
      ),
    );
  }

  Widget _inputStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        groupTitle('粘贴 CSV 内容'),
        card([
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _textCtl,
              maxLines: 9,
              style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
              decoration: appInputDecoration(
                hintText: '用文本编辑器打开微信 / 支付宝导出的 CSV，全选复制后粘贴到这里…',
              ),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () {
                  _textCtl.text = CsvBills.demoWechat();
                  setState(() {});
                },
                icon: const Icon(Icons.science_outlined, size: 16),
                label: Text(tr('填入示例')),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _parse,
                icon: const Icon(Icons.arrow_forward, size: 16),
                label: Text(tr('下一步')),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        fieldHint(
          '支持微信、支付宝、银行流水及通用 CSV，也可在「数据与系统 → 导入导出」选择 Excel（.xlsx）；解析在本机完成，不上传。',
        ),
        _batchesSection(),
      ],
    );
  }

  /// 最近导入批次：可整批撤销（原子删除该批次写入的全部账单）。
  Widget _batchesSection() {
    final store = c.store;
    if (store == null) return const SizedBox.shrink();
    final batches = store.importBatches;
    if (batches.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 14),
        groupTitle('最近导入批次（${batches.length}）'),
        card([
          for (final b in batches.take(8))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${b['format'] ?? 'CSV'} · ${b['count'] ?? 0} 笔',
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: pal.label),
                        ),
                        Text(
                          '${'${b['at'] ?? ''}'.replaceFirst('T', ' ').split('.').first}'
                          '${b['undone'] == true ? ' · 已撤销' : ''}',
                          style: TextStyle(fontSize: 11, color: pal.tertiary),
                        ),
                      ],
                    ),
                  ),
                  if (b['undone'] == true)
                    Text(tr('已撤销'),
                        style: TextStyle(fontSize: 12, color: pal.tertiary))
                  else
                    TextButton(
                      onPressed: () async {
                        final n = (b['count'] is num)
                            ? (b['count'] as num).toInt()
                            : 0;
                        final ok = await appConfirm(
                            context,
                            '撤销该批次',
                            '将删除该批次导入的 $n 笔账单，并把批次标记为已撤销。确定撤销吗？');
                        if (ok != true) return;
                        final removed =
                            BankImportService.undoBatch(store, '${b['id']}');
                        c.commit();
                        if (!mounted) return;
                        setState(() {});
                        _toast('已撤销，移除 $removed 笔账单');
                      },
                      child: Text(tr('撤销'),
                          style: TextStyle(fontSize: 12, color: pal.red)),
                    ),
                ],
              ),
            ),
        ]),
      ],
    );
  }

  Widget _mappingStep() {
    if (_rows.isEmpty) return const SizedBox.shrink();
    final headers = _rows.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        groupTitle('字段映射 · 已识别 $_format'),
        card([
          for (final key in csvFields) _mappingRow(key, headers),
        ]),
        const SizedBox(height: 10),
        groupTitle('数据预览（前 3 行）'),
        card(_rows.skip(1).take(3).map((r) => _rawRow(r)).toList()),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => setState(() => _step = 0),
                child: Text(tr('上一步')),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton(
                onPressed: _preview,
                child: Text(tr('解析并预览')),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _mappingRow(String key, List<String> headers) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text(csvFieldLabels[key] ?? key,
                style: TextStyle(fontSize: 13, color: pal.label)),
          ),
          Expanded(
            child: DropdownButton<int>(
              value: (_mapping[key] ?? -1) >= 0 ? _mapping[key] : -1,
              isExpanded: true,
              underline: const SizedBox.shrink(),
              items: [
                DropdownMenuItem<int>(value: -1, child: Text(tr('— 不导入 —'))),
                for (int i = 0; i < headers.length; i++)
                  DropdownMenuItem<int>(
                    value: i,
                    child: Text(headers[i],
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12)),
                  ),
              ],
              onChanged: (v) => setState(() => _mapping[key] = v ?? -1),
            ),
          ),
        ],
      ),
    );
  }

  Widget _rawRow(List<String> row) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Text(
        row.join('  |  '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
      ),
    );
  }

  Widget _previewStep() {
    final bills = _result!.bills;
    final dupCount = bills.where((b) => b.duplicate).length;
    final selCount = bills.where((b) => b.selected && !b.duplicate).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        groupTitle('确认账单'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Text(
            '共 ${bills.length} 笔 · 可导入 $selCount 笔 · 疑似重复 $dupCount 笔（默认跳过）',
            style: TextStyle(fontSize: 12, color: pal.secondary),
          ),
        ),
        if (_result != null)
          Builder(builder: (context) {
            final store = c.store;
            if (store == null) return const SizedBox.shrink();
            final counts = <String, int>{};
            for (final b in bills) {
              if (!b.selected || b.duplicate) continue;
              final name = _catName(store, b);
              counts[name] = (counts[name] ?? 0) + 1;
            }
            if (counts.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final e in counts.entries)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: pal.tint.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text('${e.key} ${e.value}',
                          style: TextStyle(fontSize: 11.5, color: pal.tint)),
                    ),
                ],
              ),
            );
          }),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
          child: Row(
            children: [
              Expanded(
                child: Text('点击账单上的分类标签可单独修改，或使用「批量分类」对已勾选账单统一分类。',
                    style: TextStyle(fontSize: 11, color: pal.secondary)),
              ),
              TextButton.icon(
                onPressed: c.store == null
                    ? null
                    : () => _batchCategorySheet(c.store!),
                icon: const Icon(Icons.category_outlined, size: 15),
                label: Text(tr('批量分类')),
              ),
            ],
          ),
        ),
        const SizedBox(height: 2),
        card([
          for (final b in bills.take(60)) _billRow(b),
        ]),
      ],
    );
  }

  Widget _billRow(CsvBill b) {
    final symbol = symbolOf(b.currency);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Row(
        children: [
          SizedBox(
            width: 24,
            child: Checkbox(
              value: b.selected && !b.duplicate,
              onChanged: b.duplicate
                  ? null
                  : (v) => setState(() => b.selected = v ?? false),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  b.note.isEmpty ? CsvBills.guessCategory(b.note) : b.note,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: b.duplicate ? pal.tertiary : pal.label,
                  ),
                ),
                Text(
                  '${b.date.replaceFirst('T', ' ')} · ${b.type == 'income' ? '收入' : '支出'}${b.duplicate ? ' · 重复' : ''}',
                  style: TextStyle(fontSize: 11, color: pal.tertiary),
                ),
                if (c.store != null && !b.duplicate) ...[
                  const SizedBox(height: 4),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _pickBillCategory(c.store!, b),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: pal.surfaceAlt,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${_catName(c.store!, b)} ▾',
                        style: TextStyle(fontSize: 10.5, color: pal.secondary),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Text(
            '${b.type == 'income' ? '+' : '-'}$symbol${fmtMoney(b.amount)}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: b.type == 'income' ? pal.green : pal.red,
            ),
          ),
        ],
      ),
    );
  }

  void _showHelp() {
    showAppDialog<void>(
      context: context,
      builder: (ctx) => AppDialog(
        title: Text(tr('如何导入账单'), style: TextStyle(fontSize: 16)),
        icon: Icons.help_outline_rounded,
        content: SingleChildScrollView(
          child: Text(
            '1. 在微信「我 - 服务 - 钱包 - 账单」或支付宝「账单」中导出 CSV 账单。\n\n'
            '2. 用手机自带文本编辑器或 WPS 打开该 CSV，全选并复制。\n\n'
            '3. 回到此页粘贴，点击「下一步」，核对字段映射。\n\n'
            '4. 预览确认后即可批量导入。重复账单会自动跳过。\n\n'
            '所有解析都在本机完成，不会上传你的账单数据。',
            style: const TextStyle(fontSize: 13, height: 1.6),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('知道了')),
          ),
        ],
      ),
    );
  }
}
