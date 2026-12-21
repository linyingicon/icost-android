import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:youshu_app/app/app_controller.dart';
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
    setState(() => _step = 2);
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

    int ok = 0;
    final importedIds = <String>[];
    for (final b in selected) {
      // 分类：优先用户映射，其次关键词
      var catId = CsvBills.guessCategory(b.note);
      if (store.category(catId) == null) {
        catId = b.type == 'income' ? 'salary' : 'other';
      }
      // 账户：按支付方式 / 账户文本匹配，否则用默认账户
      String? accId;
      for (final a in store.state.accounts) {
        if (b.accountHint.isNotEmpty &&
            (a.name == b.accountHint ||
                a.name.contains(b.accountHint) ||
                b.accountHint.contains(a.name))) {
          accId = a.id;
          break;
        }
      }
      accId ??= b.type == 'income'
          ? (store.state.settings.raw['priorityIncomeAccount'] ?? '').toString()
          : (store.state.settings.raw['priorityExpenseAccount'] ?? '')
              .toString();
      if (store.account(accId) == null) {
        accId = store.state.accounts.isNotEmpty
            ? store.state.accounts.first.id
            : null;
      }
      // 与手动记账保持一致：没有账户时也允许导入为「未关联账户」账单，
      // 不应静默跳过账单，导致用户看到导入成功却丢失所选记录。
      final rec = store.addRecord({
        'type': b.type,
        'amount': b.amount,
        'currency': b.currency,
        'catId': catId,
        'accountId': accId,
        'note': b.note,
        'date': b.date,
        'tagIds': <String>[],
      });
      ok++;
      // 记录本次导入的 id：撤销时精确删除这些账单，不整包回滚
      importedIds.add(rec.id);
    }
    c.commit();
    if (!mounted) return;
    setState(() => _importing = false);
    await _showResult(ok, importedIds, result);
  }

  /// 导入结果：统计 + 跳过行错误报告 + 撤销入口。
  Future<void> _showResult(
    int ok,
    List<String> importedIds,
    CsvParseResult result,
  ) async {
    final dup = result.bills.where((b) => b.duplicate).length;
    final skipped = result.skipped;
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
              Text('成功导入 $ok 笔账单',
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
                      onPressed:
                          ok > 0 ? () => Navigator.pop(ctx, 'undo') : null,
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
      var removed = 0;
      final store = c.store;
      if (store != null) {
        for (final id in importedIds) {
          if (store.deleteRecord(id)) removed++;
        }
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
      children: [
        _stepper(),
        if (_step == 0) _inputStep(),
        if (_step == 1) _mappingStep(),
        if (_step == 2 && _result != null) _previewStep(),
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
        const SizedBox(height: 6),
        card([
          for (final b in bills.take(60)) _billRow(b),
        ]),
        const SizedBox(height: 12),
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
        fieldHint('按备注自动匹配分类，可稍后修改；重复项按「日期+金额+备注」判定。'),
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
