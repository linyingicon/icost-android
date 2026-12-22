import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/presentation/widgets/fin_common.dart';
import 'package:youshu_app/features/records/presentation/widgets/record_photo_field.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/widgets/record_photo_image.dart';

/// 发票与凭证管理：为账单关联小票 / 发票 / 其他凭证图片，支持凭证分类、
/// 查看原始图片、按标题 / 备注 / 发票号 / 金额 / 账单搜索，数据随加密账本整包备份恢复。
class VouchersPage extends StatefulWidget {
  final AppController controller;
  const VouchersPage({super.key, required this.controller});

  @override
  State<VouchersPage> createState() => _VouchersPageState();
}

class _VouchersPageState extends State<VouchersPage> {
  final _searchCtl = TextEditingController();
  String _kind = 'all';

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  dynamic _recordById(Store store, String id) {
    if (id.isEmpty) return null;
    for (final r in store.records) {
      if (r.id == id) return r;
    }
    return null;
  }

  static String kindLabel(String kind) {
    switch (kind) {
      case 'invoice':
        return '发票';
      case 'voucher':
        return '其他凭证';
      case 'receipt':
      default:
        return '小票';
    }
  }

  static Color _kindColor(String kind) {
    switch (kind) {
      case 'invoice':
        return pal.red;
      case 'voucher':
        return pal.orange;
      case 'receipt':
      default:
        return pal.tint;
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const SizedBox.shrink();
    final all = store.transactionAttachments;
    final q = _searchCtl.text.trim().toLowerCase();
    final shown = all.where((a) {
      final kind = '${a['kind'] ?? 'receipt'}';
      if (_kind != 'all' && kind != _kind) return false;
      if (q.isEmpty) return true;
      final rec = _recordById(store, '${a['recordId'] ?? ''}');
      final hay = [
        '${a['title'] ?? ''}',
        '${a['note'] ?? ''}',
        '${a['invoiceNo'] ?? ''}',
        '${a['date'] ?? ''}',
        (a['amountCents'] is num)
            ? ((a['amountCents'] as num) / 100.0).toStringAsFixed(2)
            : '',
        rec?.note ?? '',
      ].join(' ').toLowerCase();
      return hay.contains(q);
    }).toList();

    final linked = all.where((a) => '${a['recordId'] ?? ''}'.isNotEmpty).length;
    final totalCents = all.fold<int>(
        0,
        (s, a) => s + (a['amountCents'] is num ? (a['amountCents'] as num).toInt() : 0));

    return IcosPage(
      title: '凭证管理',
      actions: [
        tabAction(Icons.add_a_photo_outlined, () => _editor(context)),
      ],
      children: [
        const SizedBox(height: 2),
        finCard(
          title: '凭证总览',
          trailing: Text('随账本加密备份 / 恢复',
              style: TextStyle(fontSize: 11, color: pal.secondary)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              finMetrics([
                ('凭证总数', '${all.length} 张', null),
                ('已关联账单', '$linked 张', pal.tint),
                ('票面金额合计', finAmt(store, totalCents / 100.0), null),
              ]),
              const SizedBox(height: 8),
              Text(
                '支持小票（receipt）、发票（invoice）与其他凭证（voucher）。图片与凭证元数据保存在本机加密账本与文档目录中，'
                '随整包备份 / 恢复 / 同步一起迁移，不会上传到任何服务器。',
                style: TextStyle(fontSize: 11, color: pal.secondary, height: 1.55),
              ),
            ],
          ),
        ),
        TextField(
          controller: _searchCtl,
          onChanged: (_) => setState(() {}),
          decoration: appInputDecoration(
            hintText: '搜索标题、备注、发票号、金额、日期或关联账单',
          ).copyWith(
            prefixIcon: Icon(Icons.search, size: 18, color: pal.tertiary),
            suffixIcon: _searchCtl.text.isEmpty
                ? null
                : IconButton(
                    icon: Icon(Icons.close, size: 16, color: pal.tertiary),
                    onPressed: () => setState(() => _searchCtl.clear()),
                  ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in const [
              ('all', '全部'),
              ('receipt', '小票'),
              ('invoice', '发票'),
              ('voucher', '其他凭证'),
            ])
              pillChip(
                label: t.$2,
                selected: _kind == t.$1,
                onTap: () => setState(() => _kind = t.$1),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (shown.isEmpty)
          emptyState(
            icon: Icons.receipt_long_outlined,
            title: all.isEmpty ? '还没有凭证' : '没有找到匹配的凭证',
            text: all.isEmpty
                ? '点击右上角相机按钮，为账单拍照或从相册选择小票 / 发票，并填写凭证信息'
                : '换个关键词或切换上方分类试试',
            pad: 28,
          )
        else
          for (final a in shown) _voucherCard(store, a),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 30),
          child: Text(
            tr('小票 / 发票的自动识别（OCR）当前版本未集成，需要手动填写标题、金额与发票号；'
                '可在「AI 智能记账」里粘贴小票文字做本地解析。'),
            style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6),
          ),
        ),
      ],
    );
  }

  Widget _voucherCard(Store store, Map<String, dynamic> a) {
    final kind = '${a['kind'] ?? 'receipt'}';
    final c = _kindColor(kind);
    final rec = _recordById(store, '${a['recordId'] ?? ''}');
    final img = recordPhotoImage('${a['imagePath'] ?? ''}',
        width: 60, height: 60, cacheWidth: 180);
    final cents = a['amountCents'] is num ? (a['amountCents'] as num).toInt() : 0;
    return finCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: () => _viewImage(store, a),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    width: 60,
                    height: 60,
                    color: pal.surfaceAlt,
                    alignment: Alignment.center,
                    child: img ??
                        Icon(Icons.receipt_long_outlined, size: 24, color: pal.tertiary),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${a['title'] ?? ''}'.isEmpty ? '未命名凭证' : '${a['title']}',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: pal.label),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        finBadge(kindLabel(kind), color: c),
                        finBadge('${a['date'] ?? ''}', color: pal.secondary),
                        if (cents > 0)
                          finBadge('¥${(cents / 100.0).toStringAsFixed(2)}',
                              color: pal.label),
                      ],
                    ),
                    if ('${a['invoiceNo'] ?? ''}'.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text('发票号：${a['invoiceNo']}',
                          style: TextStyle(fontSize: 11.5, color: pal.secondary)),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            rec == null
                ? '未关联账单'
                : '关联账单：${rec.date.length >= 10 ? rec.date.substring(0, 10) : rec.date} · '
                    '${rec.note.isEmpty ? (store.category(rec.catId)?.name ?? '未分类') : rec.note} · '
                    '${symbolOf(rec.currency.isEmpty ? store.baseCurrency() : rec.currency)}${fmtMoney(rec.amount)}',
            style: TextStyle(
                fontSize: 11.5,
                color: rec == null ? pal.orange : pal.secondary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if ('${a['note'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text('${a['note']}',
                style: TextStyle(fontSize: 11.5, color: pal.secondary),
                maxLines: 2,
                overflow: TextOverflow.ellipsis),
          ],
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: () => _viewImage(store, a),
                icon: const Icon(Icons.zoom_in, size: 15),
                label: Text(tr('查看原图'), style: const TextStyle(fontSize: 12)),
              ),
              TextButton.icon(
                onPressed: () => _editor(context, editing: a),
                icon: const Icon(Icons.edit_outlined, size: 15),
                label: Text(tr('编辑'), style: const TextStyle(fontSize: 12)),
              ),
              TextButton.icon(
                onPressed: () async {
                  final ok = await appConfirm(context, '删除凭证', '确定删除「${a['title'] ?? ''}」这张凭证吗？（关联的账单不会被删除）');
                  if (ok != true) return;
                  store.removeAttachment('${a['id']}');
                  widget.controller.commit();
                  if (mounted) setState(() {});
                },
                icon: Icon(Icons.delete_outline, size: 15, color: pal.red),
                label: Text(tr('删除'),
                    style: TextStyle(fontSize: 12, color: pal.red)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _viewImage(Store store, Map<String, dynamic> a) async {
    final path = '${a['imagePath'] ?? ''}';
    await showAppDialog<void>(
      context: context,
      builder: (ctx) => AppDialog(
        title: Text('${a['title'] ?? '凭证原图'}', style: const TextStyle(fontSize: 16)),
        icon: Icons.image_outlined,
        content: SizedBox(
          width: double.maxFinite,
          height: 340,
          child: path.isEmpty
              ? Center(
                  child: Text('该凭证没有保存图片',
                      style: TextStyle(fontSize: 13, color: pal.secondary)))
              : InteractiveViewer(
                  maxScale: 4,
                  child: Center(
                    child: recordPhotoImage(path,
                            fit: BoxFit.contain, cacheWidth: 1200) ??
                        Text('图片无法加载（文件可能已丢失）',
                            style: TextStyle(fontSize: 13, color: pal.secondary)),
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('关闭')),
          ),
        ],
      ),
    );
  }

  Future<void> _editor(BuildContext context, {Map<String, dynamic>? editing}) async {
    final store = widget.controller.store!;
    final titleCtl = TextEditingController(text: editing == null ? '' : '${editing['title'] ?? ''}');
    final amountCtl = TextEditingController(
        text: editing == null
            ? ''
            : ((editing['amountCents'] is num ? (editing['amountCents'] as num) / 100.0 : 0) == 0
                ? ''
                : ((editing['amountCents'] as num) / 100.0).toStringAsFixed(2)));
    final invoiceCtl = TextEditingController(text: editing == null ? '' : '${editing['invoiceNo'] ?? ''}');
    final noteCtl = TextEditingController(text: editing == null ? '' : '${editing['note'] ?? ''}');
    String kind = editing == null ? 'receipt' : '${editing['kind'] ?? 'receipt'}';
    String date = editing == null ? dateKey(DateTime.now()) : '${editing['date'] ?? dateKey(DateTime.now())}';
    String? recordId = editing == null || '${editing['recordId'] ?? ''}'.isEmpty
        ? null
        : '${editing['recordId']}';
    String imagePath = editing == null ? '' : '${editing['imagePath'] ?? ''}';

    await showFinSheet<void>(context, title: editing == null ? '新增凭证' : '编辑凭证', builder: (ctx) {
      return StatefulBuilder(builder: (ctx, setSheet) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            finFormLabel('凭证图片'),
            RecordPhotoField(
              value: imagePath.isEmpty ? null : imagePath,
              onChanged: (v) => setSheet(() => imagePath = v ?? ''),
            ),
            finFormLabel('凭证分类'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in const [
                  ('receipt', '小票'),
                  ('invoice', '发票'),
                  ('voucher', '其他凭证'),
                ])
                  pillChip(
                    label: t.$2,
                    color: _kindColor(t.$1),
                    selected: kind == t.$1,
                    onTap: () => setSheet(() => kind = t.$1),
                  ),
              ],
            ),
            finFormLabel('标题'),
            finTextField(titleCtl, hint: '例如：超市小票 / 电子发票'),
            finFormLabel('金额（元，可选）'),
            finTextField(amountCtl,
                hint: '0.00',
                keyboardType: const TextInputType.numberWithOptions(decimal: true)),
            finFormLabel('发票号码（发票必填，可选）'),
            finTextField(invoiceCtl, hint: '例如：26112000000012345678'),
            finFormLabel('凭证日期'),
            Pressable(
              onTap: () async {
                final cur = DateTime.tryParse(date) ?? DateTime.now();
                final picked = await showAppDatePicker(
                  context: ctx,
                  initialDate: cur,
                  firstDate: DateTime(cur.year - 10),
                  lastDate: DateTime(cur.year + 2),
                );
                if (picked != null) setSheet(() => date = dateKey(picked));
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: pal.surfaceAlt,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(date, style: TextStyle(fontSize: 14, color: pal.label)),
                    ),
                    Icon(Icons.calendar_today_outlined, size: 15, color: pal.tertiary),
                  ],
                ),
              ),
            ),
            finFormLabel('关联账单（可选）'),
            Pressable(
              onTap: () async {
                final picked = await _pickRecord(store);
                if (picked == null) return;
                setSheet(() {
                  recordId = picked == '__none__' ? null : picked;
                  final rec = recordId == null ? null : _recordById(store, recordId!);
                  if (rec != null) {
                    if (titleCtl.text.trim().isEmpty) {
                      titleCtl.text = rec.note.isEmpty
                          ? (store.category(rec.catId)?.name ?? '账单凭证')
                          : rec.note;
                    }
                    if (amountCtl.text.trim().isEmpty) {
                      amountCtl.text = rec.amount.toStringAsFixed(2);
                    }
                  }
                });
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: pal.surfaceAlt,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        recordId == null
                            ? '不关联账单'
                            : (() {
                                final rec = _recordById(store, recordId!);
                                if (rec == null) return '已删除的账单';
                                return '${rec.date.length >= 10 ? rec.date.substring(0, 10) : rec.date} · '
                                    '${rec.note.isEmpty ? (store.category(rec.catId)?.name ?? '未分类') : rec.note} · '
                                    '${symbolOf(rec.currency.isEmpty ? store.baseCurrency() : rec.currency)}${fmtMoney(rec.amount)}';
                              })(),
                        style: TextStyle(fontSize: 13, color: pal.label),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Icon(Icons.keyboard_arrow_down, size: 18, color: pal.tertiary),
                  ],
                ),
              ),
            ),
            finFormLabel('备注（可选）'),
            finTextField(noteCtl, hint: '例如：报销用 / 保修凭证'),
            finSheetActions(ctx, okText: editing == null ? '保存凭证' : '保存修改', onOk: () {
              final title = titleCtl.text.trim();
              if (title.isEmpty) {
                showAppToast(context, '请输入凭证标题');
                return;
              }
              final cents = (inputDouble(amountCtl.text.trim()) * 100).round();
              if (cents > 0 && invoiceCtl.text.trim().isEmpty && kind == 'invoice') {
                // 发票不强制发票号，避免阻断录入；只做轻提示
              }
              final payload = <String, dynamic>{
                'recordId': recordId ?? '',
                'kind': kind,
                'title': title,
                'note': noteCtl.text.trim(),
                'amountCents': cents,
                'invoiceNo': invoiceCtl.text.trim(),
                'date': date,
                'imagePath': imagePath,
              };
              if (editing == null) {
                store.addAttachment(payload);
                showAppToast(context, '已保存凭证');
              } else {
                store.updateAttachment('${editing['id']}', payload);
                showAppToast(context, '已保存修改');
              }
              widget.controller.commit();
              if (mounted) setState(() {});
              Navigator.pop(ctx);
            }),
          ],
        );
      });
    });
  }

  Future<String?> _pickRecord(Store store) async {
    final recs = store.records.take(40).toList();
    final options = <(String, String)>[
      ('__none__', '不关联账单'),
      for (final r in recs)
        (
          r.id,
          '${r.date.length >= 10 ? r.date.substring(0, 10) : r.date} · '
              '${r.note.isEmpty ? (store.category(r.catId)?.name ?? '未分类') : r.note} · '
              '${symbolOf(r.currency.isEmpty ? store.baseCurrency() : r.currency)}${fmtMoney(r.amount)}'
        ),
    ];
    return showAppPickerSheet(context, title: '关联到账单', options: options);
  }
}