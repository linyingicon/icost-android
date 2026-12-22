import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/utils/date_keys.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/finance_center/domain/smart_bookkeeping.dart';
import 'package:youshu_app/features/finance_center/presentation/widgets/fin_common.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';

/// AI 智能记账：本地自然语言解析（「昨天中午麦当劳 35.5 元」「工资到账 12000」）
/// 与小票文字粘贴解析，解析结果可逐项修正、查重后一键入账。
///
/// 拍照 OCR 与语音转文字依赖外部 SDK / 原生插件，本版本未集成（页面内如实说明），
/// 不做任何假识别；识别出的文字可直接复用同一套解析引擎。
class AiBookkeepingPage extends StatefulWidget {
  final AppController controller;
  const AiBookkeepingPage({super.key, required this.controller});

  @override
  State<AiBookkeepingPage> createState() => _AiBookkeepingPageState();
}

class _AiBookkeepingPageState extends State<AiBookkeepingPage> {
  int _mode = 0; // 0 自然语言 1 小票文字
  final _input = TextEditingController();
  BookkeepingDraft? _draft;
  TextEditingController? _amountCtl;
  TextEditingController? _noteCtl;
  String _type = 'expense';
  String _date = '';
  String _catId = '';
  String? _accountId;
  List<DuplicateCandidate> _dups = const [];

  @override
  void dispose() {
    _input.dispose();
    _amountCtl?.dispose();
    _noteCtl?.dispose();
    super.dispose();
  }

  void _parse() {
    final store = widget.controller.store;
    if (store == null) return;
    final text = _input.text.trim();
    if (text.isEmpty) {
      showAppToast(context, '先输入一句话或粘贴小票文字');
      return;
    }
    final d = _mode == 0
        ? SmartBookkeeping.parseText(store, text)
        : SmartBookkeeping.parseReceiptText(store, text);
    _amountCtl?.dispose();
    _noteCtl?.dispose();
    _amountCtl = TextEditingController(
        text: d.amountCents > 0 ? (d.amountCents / 100.0).toStringAsFixed(2) : '');
    _noteCtl = TextEditingController(text: d.note);
    setState(() {
      _draft = d;
      _type = d.type;
      _date = d.date;
      _catId = d.catId;
      _dups = SmartBookkeeping.findDuplicates(store, d);
      if (_accountId == null) {
        for (final a in store.state.accounts) {
          if (a.id != 'saving' && !a.isDebt) {
            _accountId = a.id;
            break;
          }
        }
      }
    });
    if (d.amountCents <= 0) {
      showAppToast(context, '没有识别到金额，请补充金额后手动填写');
    }
  }

  void _recheckDuplicates(Store store) {
    final d = _draft;
    if (d == null) return;
    final cents = (inputDouble(_amountCtl?.text ?? '') * 100).round();
    final next = d.copyWith(amountCents: cents, date: _date, type: _type);
    setState(() {
      _dups = cents > 0 ? SmartBookkeeping.findDuplicates(store, next) : const [];
    });
  }

  Future<void> _pickCategory(Store store) async {
    final list = store.state.categories.where((c) => c.type == (_type == 'income' ? 'income' : 'expense')).toList();
    if (list.isEmpty) return;
    final picked = await showAppPickerSheet(
      context,
      title: '选择分类',
      options: [for (final c in list) (c.id, c.name)],
      selected: _catId,
    );
    if (picked != null) setState(() => _catId = picked);
  }

  Future<void> _pickAccount(Store store) async {
    final list = store.state.accounts.where((a) => a.id != 'saving' && !a.isDebt).toList();
    final picked = await showAppPickerSheet(
      context,
      title: '选择账户',
      options: [for (final a in list) (a.id, a.displayName)],
      selected: _accountId,
    );
    if (picked != null) setState(() => _accountId = picked);
  }

  Future<void> _pickDate() async {
    final cur = DateTime.tryParse(_date) ?? DateTime.now();
    final picked = await showAppDatePicker(
      context: context,
      initialDate: cur,
      firstDate: DateTime(cur.year - 5),
      lastDate: DateTime(cur.year + 2),
    );
    if (picked != null) {
      setState(() => _date = dateKey(picked));
      final store = widget.controller.store;
      if (store != null) _recheckDuplicates(store);
    }
  }

  Future<void> _save() async {
    final store = widget.controller.store;
    final d = _draft;
    if (store == null || d == null) return;
    final cents = (inputDouble(_amountCtl?.text.trim() ?? '') * 100).round();
    if (cents <= 0) {
      showAppToast(context, '请输入大于 0 的金额');
      return;
    }
    final draft = d.copyWith(
      amountCents: cents,
      date: _date,
      type: _type,
      catId: _catId,
      note: (_noteCtl?.text ?? '').trim(),
    );
    final dups = SmartBookkeeping.findDuplicates(store, draft);
    if (dups.isNotEmpty) {
      final ok = await appConfirm(
          context,
          '可能重复',
          '账本里已有 ${dups.length} 笔相似记录（${dups.first.date} · ${dups.first.note} · '
              '${symbolOf(store.baseCurrency())}${dups.first.amount.toStringAsFixed(2)}，${dups.first.reason}）。仍然要再记一笔吗？');
      if (ok != true) return;
    }
    final now = DateTime.now();
    store.addRecord(<String, dynamic>{
      'type': _type,
      'amount': cents / 100.0,
      'currency': draft.currency.isEmpty ? store.baseCurrency() : draft.currency,
      'catId': _catId,
      'accountId': _accountId,
      'note': draft.note,
      'date': '${draft.date}T${pad2(now.hour)}:${pad2(now.minute)}',
      'extra': <String, dynamic>{
        'aiBookkeeping': true,
        'rawInput': draft.raw,
        'confidence': draft.confidence,
        if (draft.merchant.isNotEmpty) 'merchant': draft.merchant,
      },
    });
    widget.controller.commit();
    if (!mounted) return;
    setState(() {
      _draft = null;
      _input.clear();
      _dups = const [];
    });
    showAppToast(context, '已记一笔 ${finAmt(store, cents / 100.0)}');
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const SizedBox.shrink();

    return IcosPage(
      title: 'AI 智能记账',
      children: [
        finCard(
          title: '输入内容',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              icosSegmented(
                const [('0', '一句话记账'), ('1', '小票文字粘贴')],
                '$_mode',
                (v) => setState(() => _mode = int.parse(v)),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _input,
                maxLines: _mode == 0 ? 2 : 6,
                minLines: _mode == 0 ? 1 : 4,
                decoration: appInputDecoration(
                  hintText: _mode == 0
                      ? '例如：昨天中午麦当劳 35.5 元 / 工资到账 12000 / 打车 28'
                      : '把小票或发票上的文字粘贴到这里（含商户、金额、日期即可）',
                ),
              ),
              const SizedBox(height: 8),
              if (_mode == 0)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in const [
                      '昨天中午麦当劳 35.5 元',
                      '打车 28 元',
                      '工资到账 12000',
                      '星巴克 一杯 32',
                    ])
                      pillChip(
                        label: s,
                        onTap: () => setState(() => _input.text = s),
                      ),
                  ],
                ),
              const SizedBox(height: 10),
              primaryButton('开始解析', _parse),
            ],
          ),
        ),
        if (_draft != null) _resultCard(store, _draft!),
        finCard(
          title: '能力说明',
          subtitle: '如实告知当前版本支持与未集成的能力',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _capRow('本地文本解析', '已支持', pal.green),
              _capRow('小票文字粘贴解析', '已支持', pal.green),
              _capRow('重复消费提醒', '已支持', pal.green),
              _capRow('拍照识别小票（OCR）', SmartBookkeepingDependencies.ocrStatus, pal.orange),
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 2, 0, 8),
                child: Text(SmartBookkeepingDependencies.ocrReason,
                    style: TextStyle(fontSize: 11.5, color: pal.secondary, height: 1.55)),
              ),
              _capRow('语音记账（语音转文字）', SmartBookkeepingDependencies.voiceStatus, pal.orange),
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(SmartBookkeepingDependencies.voiceReason,
                    style: TextStyle(fontSize: 11.5, color: pal.secondary, height: 1.55)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _capRow(String name, String status, Color c) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Expanded(child: Text(name, style: TextStyle(fontSize: 13, color: pal.label))),
            finBadge(status, color: c),
          ],
        ),
      );

  Widget _resultCard(Store store, BookkeepingDraft d) {
    final sym = symbolOf(store.baseCurrency());
    final catName = store.state.categoryById[_catId]?.name ?? '未分类';
    final accName = store.state.accounts.where((a) => a.id == _accountId).map((a) => a.displayName).firstOrNull;
    final conf = d.confidence;
    final confColor = conf >= 0.8 ? pal.green : (conf >= 0.55 ? pal.orange : pal.red);
    return finCard(
      title: '解析结果',
      trailing: finBadge('置信度 ${(conf * 100).round()}%', color: confColor),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          finFormLabel('类型'),
          Row(
            children: [
              pillChip(
                label: '支出',
                selected: _type == 'expense',
                color: pal.red,
                onTap: () => setState(() => _type = 'expense'),
              ),
              const SizedBox(width: 8),
              pillChip(
                label: '收入',
                selected: _type == 'income',
                color: pal.green,
                onTap: () => setState(() => _type = 'income'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          finFormLabel('金额（$sym）'),
          finTextField(
            _amountCtl!,
            hint: '0.00',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => _recheckDuplicates(store),
          ),
          finFormLabel('日期'),
          Pressable(
            onTap: _pickDate,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: pal.surfaceAlt,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(_date.isEmpty ? '选择日期' : _date,
                        style: TextStyle(fontSize: 14, color: pal.label)),
                  ),
                  Icon(Icons.calendar_today_outlined, size: 15, color: pal.tertiary),
                ],
              ),
            ),
          ),
          finFormLabel('分类'),
          Pressable(
            onTap: () => _pickCategory(store),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: pal.surfaceAlt,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(catName,
                        style: TextStyle(fontSize: 14, color: pal.label)),
                  ),
                  Icon(Icons.keyboard_arrow_down, size: 18, color: pal.tertiary),
                ],
              ),
            ),
          ),
          finFormLabel('账户'),
          Pressable(
            onTap: () => _pickAccount(store),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: pal.surfaceAlt,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(accName ?? '不指定账户',
                        style: TextStyle(fontSize: 14, color: pal.label)),
                  ),
                  Icon(Icons.keyboard_arrow_down, size: 18, color: pal.tertiary),
                ],
              ),
            ),
          ),
          finFormLabel('备注'),
          finTextField(_noteCtl!, hint: '例如：午餐'),
          if (d.merchant.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('识别到的商户：${d.merchant}',
                style: TextStyle(fontSize: 11.5, color: pal.secondary)),
          ],
          if (_dups.isNotEmpty) ...[
            const SizedBox(height: 10),
            finNote(
              '发现 ${_dups.length} 笔疑似重复：${_dups.map((e) => '${e.date} ${e.note} ${e.amount.toStringAsFixed(2)}（${e.reason}）').join('；')}。'
              '保存前会再次确认。',
              color: pal.orange,
              icon: Icons.copy_all_outlined,
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Pressable(
                  onTap: () => setState(() {
                    _draft = null;
                    _dups = const [];
                  }),
                  child: Container(
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: pal.surfaceAlt,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text('放弃', style: TextStyle(fontSize: 14, color: pal.secondary)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: primaryButton('确认记账', _save),
              ),
            ],
          ),
        ],
      ),
    );
  }
}