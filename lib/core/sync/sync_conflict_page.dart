import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/common.dart';

/// P2 F4：同步冲突处理页。
/// 当本机与云端都在上次同步后修改过时，自动同步会保留双方数据并跳到这里，
/// 由用户明确选择保留本机 / 采用云端 / 合并双方。
class SyncConflictPage extends StatefulWidget {
  final AppController controller;
  const SyncConflictPage({super.key, required this.controller});

  @override
  State<SyncConflictPage> createState() => _SyncConflictPageState();
}

class _SyncConflictPageState extends State<SyncConflictPage> {
  bool _busy = false;
  String _message = '';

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

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _choose(String choice, String title, String detail) async {
    if (_busy) return;
    final ok = await askConfirm(context, title, detail,
        okText: choice == 'remote' ? '采用云端' : (choice == 'local' ? '保留本机' : '合并'));
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _message = '处理中…';
    });
    String msg;
    try {
      msg = await c.resolveSyncConflict(choice);
    } catch (e) {
      msg = '处理失败：$e';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = msg;
    });
    showAppToast(context, msg);
  }

  @override
  Widget build(BuildContext context) {
    final conflict = c.pendingSyncConflict;
    return IcosPage(
      title: '同步冲突处理',
      children: [
        if (conflict == null)
          emptyState(
            icon: Icons.check_circle_outline,
            title: '没有待处理的同步冲突',
            text: '本机与云端已同步一致，或冲突已处理完成。',
            pad: 40,
          )
        else ...[
          card([
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.warning_amber_rounded,
                          size: 20, color: pal.orange),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('${conflict['channel'] == 'webdav' ? 'WebDAV' : '云开发'} 同步冲突',
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: pal.label)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '本机与云端在上次同步后都有新的改动，自动同步已暂停，'
                    '以免任一方的数据被静默覆盖。请选择如何处理：',
                    style: TextStyle(
                        fontSize: 12, color: pal.secondary, height: 1.6),
                  ),
                  const SizedBox(height: 10),
                  _rowInfo('本机', '${conflict['localRecords']} 条记录',
                      '${conflict['localUpdatedAt'] ?? ''}'),
                  const SizedBox(height: 4),
                  _rowInfo('云端', '${conflict['remoteRecords']} 条记录',
                      '${conflict['remoteUpdatedAt'] ?? ''}'),
                ],
              ),
            ),
          ]),
          const SizedBox(height: 14),
          card([
            optionRow(
              icon: Icons.phone_android_outlined,
              title: '保留本机版本',
              sub: '用本机当前数据上传覆盖云端（云端较新的记录会被替换）',
              onTap: _busy
                  ? null
                  : () => _choose(
                      'local',
                      '保留本机版本？',
                      '将把本机现有数据上传到云端并覆盖云端备份；'
                          '若云端有本机没有的新记录，这些记录会被替换。'),
            ),
            optionRow(
              icon: Icons.cloud_outlined,
              title: '采用云端版本',
              sub: '用云端备份覆盖本机（本机较新的改动会被替换）',
              onTap: _busy
                  ? null
                  : () => _choose(
                      'remote',
                      '采用云端版本？',
                      '将用云端备份覆盖本机数据（覆盖前会自动保留一份本机快照）。'
                          '本机有而云端没有的改动会被替换。'),
            ),
            optionRow(
              icon: Icons.merge_type_rounded,
              title: '合并双方',
              sub: '本机与云端的新增记录都保留，同一条以本机为准，再上传云端',
              iconColor: pal.tint,
              onTap: _busy
                  ? null
                  : () => _choose(
                      'merge',
                      '合并双方数据？',
                      '把云端有而本机没有的账单 / 账户 / 分类 / 标签追加到本机，'
                          '同一条记录以本机版本为准；合并结果随后上传到云端。'),
            ),
          ]),
          if (_message.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 12, 6, 0),
              child: Text(_message,
                  style: TextStyle(fontSize: 12.5, color: pal.label)),
            ),
          fieldHint('处理完成后会更新上次同步时间，后续自动同步恢复正常。'),
        ],
      ],
    );
  }

  Widget _rowInfo(String label, String value, String time) => Row(
        children: [
          SizedBox(
              width: 40,
              child: Text(label,
                  style: TextStyle(fontSize: 11.5, color: pal.secondary))),
          Expanded(
            child: Text(value,
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: pal.label)),
          ),
          if (time.isNotEmpty)
            Text(time.length > 16 ? time.substring(0, 16) : time,
                style: TextStyle(fontSize: 10.5, color: pal.tertiary)),
        ],
      );
}

/// 同步页 / 云同步页顶部的冲突提示条：有冲突时显示并可进入处理页。
class SyncConflictBanner extends StatefulWidget {
  final AppController controller;
  const SyncConflictBanner({super.key, required this.controller});

  @override
  State<SyncConflictBanner> createState() => _SyncConflictBannerState();
}

class _SyncConflictBannerState extends State<SyncConflictBanner> {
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

  @override
  Widget build(BuildContext context) {
    if (!widget.controller.hasPendingSyncConflict) {
      return const SizedBox.shrink();
    }
    final info = widget.controller.pendingSyncConflict!;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.orange.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.orange.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded, size: 20, color: pal.orange),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '检测到同步冲突：本机 ${info['localRecords']} 条 · 云端 ${info['remoteRecords']} 条，需手动决定保留哪侧',
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: pal.label,
                  height: 1.4),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => SyncConflictPage(controller: widget.controller))),
            child: Text(tr('去处理'),
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: pal.orange)),
          ),
        ],
      ),
    );
  }
}

/// 同步进度 + 退避重试状态条：同步中显示阶段与进度条，失败待重试时显示倒计时。
class SyncProgressCard extends StatefulWidget {
  final AppController controller;
  const SyncProgressCard({super.key, required this.controller});

  @override
  State<SyncProgressCard> createState() => _SyncProgressCardState();
}

class _SyncProgressCardState extends State<SyncProgressCard> {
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

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final busy = c.syncInProgress;
    final retry = c.retryScheduled;
    if (!busy && !retry) return const SizedBox.shrink();
    final next = c.nextSyncRetryAt;
    String retryText = '';
    if (retry && next != null) {
      final left = next.difference(DateTime.now());
      final secs = left.inSeconds < 0 ? 0 : left.inSeconds;
      retryText = secs >= 60
          ? '${(secs / 60).ceil()} 分钟后自动重试'
          : '$secs 秒后自动重试';
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (busy)
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: pal.tint),
                )
              else
                Icon(Icons.schedule, size: 16, color: pal.orange),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  busy
                      ? (c.syncStage.isEmpty ? '同步中…' : c.syncStage)
                      : '同步失败，第 ${c.syncRetryAttempt} 次重试 · $retryText',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: pal.label),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: busy ? c.syncProgress : 0,
              minHeight: 5,
              backgroundColor: pal.bg,
              valueColor: AlwaysStoppedAnimation<Color>(pal.tint),
            ),
          ),
        ],
      ),
    );
  }
}
