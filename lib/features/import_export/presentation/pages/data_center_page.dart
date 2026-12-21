import 'package:flutter/material.dart';

import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:flutter/services.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/backup/backup_service.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/features/import_export/data/excel_io.dart';
import 'package:youshu_app/features/import_export/data/file_pick.dart';
import 'package:youshu_app/features/import_export/presentation/pages/csv_import_page.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/backup_password.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 导出 JSON 备份：写文件 + 复制剪贴板 + toast。
/// 「导入 / 导出中心」与全局载入异常横幅共用，保证文案与行为一致。
Future<void> exportJsonBackup(BuildContext context, AppController c,
    {String? password}) async {
  final text = await c.exportJsonTextAsync(password: password);
  final encrypted = Exporter.isEncryptedBackup(text);
  final name = Exporter.backupName(DateTime.now());
  String? saved;
  try {
    saved = await c.writeExport(name, text);
  } catch (_) {}
  await Clipboard.setData(ClipboardData(text: text));
  if (!context.mounted) return;
  final tail = encrypted ? '（已加密）' : '';
  showAppToast(
      context,
      saved == null
          ? '已复制 $name 到剪贴板$tail（Web 预览无文件系统）'
          : '已保存到 $saved，并复制到剪贴板$tail');
}

/// 导入 / 导出中心：JSON 全量备份、CSV 账单、粘贴导入、本地 .bak 恢复
class DataCenterPage extends StatefulWidget {
  final AppController controller;
  DataCenterPage({super.key, required this.controller});

  @override
  State<DataCenterPage> createState() => _DataCenterPageState();
}

class _DataCenterPageState extends State<DataCenterPage> {
  AppController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_refresh);
  }

  @override
  void dispose() {
    c.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final store = c.store;
    if (store == null) return Scaffold(body: SizedBox.shrink());
    final state = store.state;
    final info = c.backupInfo;

    return IcosPage(
      title: '导入 / 导出中心',
      subtitle:
          '账单 ${state.records.length} · 账户 ${state.accounts.length} · 本地备份 ${info == null ? '无' : '有'} · 仅存本机',
      children: [
        groupTitle('导入 / 恢复'),
        card([
          optionRow(
            icon: Icons.description_outlined,
            title: '导入账单文件',
            sub: '微信 / 支付宝 CSV · 自动分类 · 智能去重',
            iconColor: pal.tint,
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => CsvImportPage(controller: c),
            )),
          ),
          optionRow(
            icon: Icons.table_chart_outlined,
            title: '导入 Excel（.xlsx）',
            sub: '选择本机 Excel 文件 · 中文表头自动识别 · 同一预览/去重流程',
            iconColor: pal.tint,
            onTap: _importExcel,
          ),
          optionRow(
            icon: Icons.restore_rounded,
            title: '导入 / 恢复备份',
            sub: info == null
                ? 'JSON 覆盖或合并 · 暂无本地备份'
                : 'JSON 覆盖或合并 · 本地备份 ${info.count} 条',
            onTap: _showImportMenu,
          ),
        ]),
        groupTitle('导出'),
        card([
          optionRow(
            icon: Icons.archive_outlined,
            title: '导出数据',
            sub: 'CSV 账单 / JSON 完整备份（自动复制到剪贴板）',
            iconColor: pal.tint,
            onTap: _showExportMenu,
          ),
        ]),
        groupTitle('数据维护'),
        card([
          optionRow(
            icon: Icons.lock_outline_rounded,
            title: '备份加密密码',
            sub: (c.store?.backupPassword() ?? '').isNotEmpty
                ? '已开启 · 导出与云端/WebDAV 备份均使用密码加密'
                : '未开启 · 备份为明文 JSON（可在导出时单独加密）',
            iconColor: pal.tint,
            onTap: _editBackupPassword,
          ),
          optionRow(
            icon: Icons.auto_fix_high_outlined,
            title: '同步历史数据到最新规则',
            sub: '规则更新后，把老账单补到当前口径（缺币种 / 收支预算标记等）',
            iconColor: pal.tint,
            onTap: _syncRules,
          ),
          optionRow(
            icon: Icons.restart_alt,
            title: '重置为示例数据',
            sub: '清空本机账单并载入演示数据',
            iconColor: pal.red,
            onTap: _reset,
          ),
        ]),
        fieldHint('导入会覆盖当前数据且不可撤销，建议先导出 JSON 备份。'),
      ],
    );
  }

  void _toast(String msg) {
    showAppToast(context, msg);
  }

  Future<void> _syncRules() async {
    final ok = await askConfirm(
      context,
      '同步历史数据到最新规则？',
      '会把老账单补齐到当前规则口径（缺失币种、收支 / 预算标记等）。'
          '不会改动已到账金额、积分明细和历史时间。',
      okText: '开始同步',
    );
    if (ok != true || !mounted) return;
    final changed = c.syncLegacyDataToCurrentRules();
    _toast(changed ? '已同步历史数据到最新规则' : '数据已是最新规则，无需更改');
  }

  /// 覆盖导入 / 合并导入 / 本地 .bak 恢复本质都是「把旧数据带回来」，
  /// 在主列表各占一行没有必要，收进同一个二级菜单。
  Future<void> _showImportMenu() async {
    final mode = await showAppPickerSheet(
      context,
      title: '导入 / 恢复数据',
      options: const [
        ('replace', '粘贴 JSON · 覆盖当前数据'),
        ('merge', '粘贴 JSON · 合并到当前数据'),
        ('local', '恢复本地 .bak 备份'),
      ],
    );
    if (mode == null || !mounted) return;
    if (mode == 'merge') {
      await _importDialog(mode: 'merge');
    } else if (mode == 'local') {
      await _restoreBackup();
    } else {
      await _importDialog();
    }
  }

  /// CSV 与 JSON 导出共用入口；JSON 导出本身已保存文件并复制到剪贴板，
  /// 原「复制 JSON 到剪贴板」是重复入口，不再单独列出。
  Future<void> _showExportMenu() async {
    final store = c.store;
    if (store == null) return;
    final mode = await showAppPickerSheet(
      context,
      title: '导出数据',
      options: const [
        ('csv', 'CSV 账单 · Excel 可直接打开'),
        ('xlsx', 'Excel 账单（.xlsx）· 中文不乱码'),
        ('json', 'JSON 完整备份 · 保存并复制'),
        ('encrypted', '加密 JSON 备份 · 密码保护'),
      ],
    );
    if (mode == null || !mounted) return;
    if (mode == 'csv') {
      await _exportCsv(store);
    } else if (mode == 'xlsx') {
      await _exportXlsx(store);
    } else if (mode == 'encrypted') {
      var pass = c.store?.backupPassword() ?? '';
      if (pass.isEmpty) {
        pass = await askBackupPassword(
              context,
              title: '设置备份密码',
              hint: '备份将用此密码加密，恢复时需要输入同一密码；请牢记，忘记无法恢复。',
            ) ??
            '';
      }
      if (pass.isEmpty || !mounted) return;
      await exportJsonBackup(context, c, password: pass);
    } else {
      await _exportJson();
    }
  }

  Future<void> _exportJson() => exportJsonBackup(context, c);

  Future<void> _editBackupPassword() async {
    final cur = c.store?.backupPassword() ?? '';
    final pass = await askBackupPassword(
      context,
      title: '备份加密密码',
      initial: cur,
      hint: '留空保存 = 关闭加密（备份恢复为明文 JSON）；开启后导出与云端/WebDAV 上传都会加密，恢复时需输入此密码。',
    );
    if (pass == null || !mounted) return;
    c.store?.setBackupPassword(pass);
    c.commit();
    _toast(pass.isEmpty ? '已关闭备份加密' : '备份加密已开启');
  }

  Future<void> _exportCsv(Object store) async {
    final s = c.store!;
    final text = Exporter.csv(s);
    final name = Exporter.csvName(s, DateTime.now());
    String? saved;
    try {
      saved = await c.writeExport(name, text);
    } catch (_) {}
    await Clipboard.setData(ClipboardData(text: text));
    _toast(saved == null ? '已复制 $name 到剪贴板' : '已保存到 $saved');
  }

  Future<void> _importDialog({String mode = 'replace'}) async {
    final ctl = TextEditingController();
    final isMerge = mode == 'merge';
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        title: Text(isMerge ? '合并导入（跨设备）' : '粘贴 JSON 恢复',
            style: TextStyle(fontSize: 16)),
        icon: isMerge ? Icons.merge_type_rounded : Icons.restore_rounded,
        content: SizedBox(
          height: 180,
          child: TextField(
            controller: ctl,
            maxLines: null,
            expands: true,
            textAlignVertical: TextAlignVertical.top,
            style: TextStyle(fontSize: 11),
            decoration: InputDecoration(
              hintText:
                  isMerge ? '把另一台设备的有数备份 JSON 整段粘贴进来…' : '把有数备份 JSON 整段粘贴进来…',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('取消'))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(isMerge ? '合并' : '导入')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final parsed = await decodeBackupTextWithPrompt(context, c, ctl.text);
    if (parsed == null) {
      _toast('导入失败：备份内容无效、密码错误或已取消');
      return;
    }
    if (!mounted) return;
    if (isMerge) {
      final result = Exporter.merge(c.store!.state.raw, parsed.toJson());
      final confirm = await _confirm(
        '合并导入？',
        '新数据 ${parsed.records.length} 条记录。预计新增 ${result.$1} 条、跳过重复 ${result.$2} 条，当前账单会保留。',
      );
      if (confirm != true) return;
      c.replaceState(IcostState.fromJson(result.$3), keepSecurity: true);
      _toast('合并完成：新增 ${result.$1} 条，跳过 ${result.$2} 条');
    } else {
      final confirm = await _confirm('导入并覆盖？',
          '将用 ${parsed.records.length} 条记录、${parsed.accounts.length} 个账户覆盖本机数据，不可撤销。');
      if (confirm != true) return;
      c.replaceState(parsed, keepSecurity: true);
      _toast('已导入 ${parsed.records.length} 条记录');
    }
  }

  Future<void> _restoreBackup() async {
    final info = c.backupInfo;
    if (info == null) {
      _toast('暂无本地备份');
      return;
    }
    final ok =
        await _confirm('恢复本地备份？', '将用 .bak 里的 ${info.count} 条记录覆盖当前数据，不可撤销。');
    if (ok != true) return;
    final done = await c.restoreBackupAsync();
    if (!mounted) return;
    _toast(done ? '已恢复 ${info.count} 条记录' : '备份文件损坏，未恢复');
  }

  Future<void> _reset() async {
    final ok = await _confirm('重置为示例数据？', '本机账单会被清空并换成演示数据。建议先导出 JSON。');
    if (ok != true) return;
    await c.resetToSample();
    _toast('已重置为示例数据');
  }

  Future<bool?> _confirm(String title, String message) => showAppDialog<bool>(
        context: context,
        builder: (ctx) => AppDialog(
          title: Text(title, style: TextStyle(fontSize: 16)),
          content: Text(message, style: TextStyle(fontSize: 13, height: 1.6)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('取消'))),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr('确定'), style: TextStyle(color: pal.red))),
          ],
        ),
      );
  /// P2 E6：选择本机 .xlsx 文件，读出表格后进入统一字段映射 / 预览 / 导入流程。
  Future<void> _importExcel() async {
    final bytes = await pickXlsxBytes();
    if (!mounted) return;
    if (bytes == null) {
      _toast('未选择文件（当前平台不支持文件选择时，可先用 CSV 导入）');
      return;
    }
    List<List<String>> rows;
    try {
      rows = ExcelIo.readXlsx(bytes);
    } catch (e) {
      _toast('Excel 解析失败：文件损坏或不是有效的 .xlsx');
      return;
    }
    if (rows.length < 2) {
      _toast('Excel 中没有可导入的数据行');
      return;
    }
    if (!mounted) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CsvImportPage(controller: c, initialRows: rows),
    ));
  }

  /// P2 E6：导出 .xlsx（UTF-8 OOXML，中文表头 / 备注不乱码）。
  Future<void> _exportXlsx(Object store) async {
    final s = c.store!;
    final rows = Exporter.csvRows(s);
    final bytes = ExcelIo.writeXlsx(rows);
    final name = Exporter.csvName(s, DateTime.now())
        .replaceAll(RegExp(r'\.csv$'), '.xlsx');
    String? saved;
    try {
      saved = await c.writeExportBytes(name, bytes);
    } catch (_) {}
    _toast(saved == null
        ? '已生成 $name（当前平台无文件系统，可改用 CSV）'
        : '已保存到 $saved（${rows.length - 1} 条账单）');
  }

}
