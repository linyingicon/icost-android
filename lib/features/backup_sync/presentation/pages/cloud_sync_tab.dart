import 'dart:async';

import 'package:flutter/material.dart';

import 'package:youshu_app/shared/theme/app_colors.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/cloudbase.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/core/sync/sync_conflict_page.dart';
import 'package:youshu_app/features/accounts/presentation/pages/account_page.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/backup_password.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/backup_picker.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 云同步（CloudBase）Tab：账号统一来自「账号中心」，本页不再重复填写账号密码。
/// 同一个账号同时用于：顶部身份、云同步、在线热更新、在线更新下载。
class CloudSyncTab extends StatefulWidget {
  final AppController controller;
  const CloudSyncTab({super.key, required this.controller});

  @override
  State<CloudSyncTab> createState() => _CloudSyncTabState();
}

class _CloudSyncTabState extends State<CloudSyncTab> {
  String _status = '';
  bool _busy = false;

  AppController get c => widget.controller;
  Store? get _store => c.store;

  bool get _logged => _store?.cloudbaseMap()['loggedIn'] == true;
  String get _user => '${_store?.cloudbaseMap()['username'] ?? ''}';

  /// 从账号中心的登录态构造配置，本页不持有任何账号输入。
  CloudBaseConfig get _cfg {
    final m = _store?.cloudbaseMap() ?? <String, dynamic>{};
    return CloudBaseConfig.fromMap(<String, dynamic>{
      'env': m['env'] ?? '',
      'region': m['region'] ?? 'cn',
      'username': m['username'] ?? '',
      'password': m['password'] ?? '',
      'deviceId': _store?.cloudbaseDeviceId() ?? 'icost-device',
    });
  }

  @override
  void initState() {
    super.initState();
    final cb = c.store?.cloudbaseMap() ?? <String, dynamic>{};
    final at = '${cb['lastAt'] ?? ''}';
    final info = '${cb['lastInfo'] ?? ''}';
    _status =
        at.isEmpty ? '还没有云同步过' : '上次云同步 $at${info.isEmpty ? '' : ' · $info'}';
  }

  Future<void> _openAccount() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => AccountPage(controller: c),
    ));
    if (mounted) setState(() {});
  }

  Future<void> _run(Future<CloudResult> Function(CloudBaseClient) task) async {
    if (!kCloudBaseEnabled) {
      setState(() => _status = kCloudBaseDisabledMessage);
      return;
    }
    if (_busy) return;
    if (!_logged) {
      setState(() => _status = '请先在「账号中心」登录账号');
      return;
    }
    final cfg = _cfg;
    if (cfg.env.trim().isEmpty) {
      setState(() => _status = '云开发环境 ID 未配置，请在账号中心重新登录');
      return;
    }
    setState(() {
      _busy = true;
      _status = '处理中…';
    });
    final client = CloudBaseClient(cfg);
    final r = await task(client);
    client.close();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = r.message;
    });
  }

  Future<void> _upload() async {
    await _run((cloud) async {
      final r = await cloud.upload(await c.exportJsonTextAsync());
      if (r.ok)
        c.markSyncedNow(info: '已上传 ${c.store?.state.records.length ?? 0} 条');
      return r;
    });
  }

  Future<void> _download() async {
    await _run((cloud) async {
      final list = await cloud.listBackups();
      if (!list.ok) return CloudResult(false, list.message);
      if (list.backups.isEmpty) {
        return const CloudResult(false, '云端还没有备份，先在另一台设备上传');
      }
      if (!mounted) return const CloudResult(false, '已取消');
      final picked = await showCloudBackupPicker(context, list.backups);
      if (picked == null || !mounted) {
        return const CloudResult(false, '已取消恢复');
      }
      final bk = list.backups[picked];
      final parsed = await decodeBackupTextWithPrompt(context, c, bk.payload);
      if (parsed == null) {
        return const CloudResult(false, '所选备份密码错误、内容无效或已取消');
      }
      if (!mounted) return const CloudResult(false, '已取消');
      final ok = await _confirm(
        '恢复这份备份？',
        '${fmtBackupAt(bk.at)} · ${bk.records} 条记录\n'
            '包含账单、资产账户与「我的」设置，将覆盖本机数据（覆盖前已有 .bak 快照）。',
      );
      if (ok != true) return const CloudResult(false, '已取消恢复');
      // 恢复会替换整包 settings，先保留当前登录态，避免恢复后掉登录
      final auth = Map<String, dynamic>.from(c.store?.cloudbaseMap() ?? {});
      c.replaceState(parsed, keepSecurity: true);
      if (auth.isNotEmpty) c.store?.setCloudBase(auth);
      c.markSyncedNow(info: '已恢复 ${parsed.records.length} 条');
      return CloudResult(true, '已从云端恢复整包数据（${parsed.records.length} 条记录）');
    });
  }

  /// 自动同步开关：开启后立即补一次上传；关闭只影响后续自动上传。
  void _setAutoSync(bool v) {
    if (!kCloudBaseEnabled) {
      setState(() => _status = kCloudBaseDisabledMessage);
      return;
    }
    c.store?.setCloudBase({'autoSync': v});
    c.commitQuietly();
    c.rescheduleAutoSync();
    if (mounted) setState(() {});
    if (v) unawaited(c.autoSyncNow(force: true));
  }

  /// 选择每天定时同步的时间
  Future<void> _pickAutoSyncTime() async {
    if (!kCloudBaseEnabled) {
      setState(() => _status = kCloudBaseDisabledMessage);
      return;
    }
    final parts = c.autoSyncTime.split(':');
    final picked = await showAppTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.parse(parts[0]),
        minute: int.parse(parts[1]),
      ),
    );
    if (picked == null || !mounted) return;
    String p(int v) => v.toString().padLeft(2, '0');
    c.store?.setCloudBase(
        {'autoSyncTime': '${p(picked.hour)}:${p(picked.minute)}'});
    c.commitQuietly();
    c.rescheduleAutoSync();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cb = c.store?.cloudbaseMap() ?? <String, dynamic>{};
    final at = '${cb['lastAt'] ?? ''}';

    return ListView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        SyncConflictBanner(controller: c),
        SyncProgressCard(controller: c),
        if (!kCloudBaseEnabled)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: pal.blueSoft, borderRadius: BorderRadius.circular(12)),
            child: Text(
              '$kCloudBaseDisabledMessage：不会登录、上传、拉取或自动同步；已有云端备份不受影响。',
              style: TextStyle(fontSize: 12, color: pal.tint, height: 1.5),
            ),
          ),
        _accountCard(),
        // 云开发的上传 / 恢复 / 测试连接需登录账号，未登录时隐藏
        if (_logged) ...[
          _autoSyncCard(),
          const SizedBox(height: 12),
          _ghostButton(
              '测试连接', _busy ? null : () => _run((cloud) => cloud.test())),
          const SizedBox(height: 8),
          _primaryButton('上传本机数据', _busy ? null : _upload),
          const SizedBox(height: 8),
          _ghostButton('选择备份恢复', _busy ? null : _download),
        ],
        const SizedBox(height: 14),
        if (_status.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(_status,
                style: TextStyle(fontSize: 12.5, color: pal.label)),
          ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            at.isEmpty
                ? '与身份、热更新、在线更新共用同一账号；另一设备登录同账号即可上传/恢复整包数据（含资产账户），云端最多留 3 份。'
                : '上次同步：$at。上传最多留 3 份，超出覆盖最早；恢复可选任意一份，覆盖前先备份。',
            style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6),
          ),
        ),
      ],
    );
  }

  /// 自动同步开关：开启后本机每次落盘都会在防抖后上传整包
  Widget _autoSyncCard() {
    final cb = c.store?.cloudbaseMap() ?? <String, dynamic>{};
    final on = cb['autoSync'] == true;
    final lastAt = '${cb['lastAutoAt'] ?? ''}';
    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
          color: pal.surface, borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          settingRow(
            icon: Icons.cloud_sync_outlined,
            label: '自动同步',
            value: on ? (lastAt.isEmpty ? '已开启' : '上次 $lastAt') : '未开启',
            toggle: icosSwitch(on, _setAutoSync),
          ),
          if (on) ...[
            Divider(
              height: 0.5,
              indent: 57,
              endIndent: 16,
              color: pal.separator.withValues(alpha: 0.6),
            ),
            settingRow(
              icon: Icons.schedule_outlined,
              label: '同步时间',
              value: '每天 ${c.autoSyncTime}',
              onTap: _pickAutoSyncTime,
            ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              on
                  ? '到点或记账/改资产后自动备份（切后台立即同步）；自动备份单独一份，不覆盖手动备份。'
                  : '自动备份账单、资产、分类预算、模板、存钱计划、周期账单及全部设置；可按天设同步时间。',
              style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _accountCard() => Container(
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
        decoration: BoxDecoration(
            color: pal.surface, borderRadius: BorderRadius.circular(18)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                    _logged
                        ? Icons.cloud_done_outlined
                        : Icons.account_circle_outlined,
                    size: 20,
                    color: _logged ? pal.tint : pal.secondary),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_logged ? '已登录 $_user' : '尚未登录',
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: pal.label)),
                      const SizedBox(height: 2),
                      Text(
                          _logged
                              ? '此账号同时用于身份 / 同步 / 热更新 / 在线更新'
                              : '登录后在另一台设备用同一账号即可同步',
                          style: TextStyle(fontSize: 11, color: pal.secondary)),
                    ],
                  ),
                ),
              ],
            ),
            if (!_logged) ...[
              const SizedBox(height: 12),
              _ghostButton('去账号中心登录', _openAccount),
            ],
          ],
        ),
      );

  Widget _ghostButton(String label, VoidCallback? onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: onTap == null ? pal.surfaceAlt : pal.surface,
              borderRadius: BorderRadius.circular(14)),
          child: Text(label,
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: onTap == null ? pal.secondary : pal.label)),
        ),
      );

  Widget _primaryButton(String label, VoidCallback? onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: onTap == null ? pal.surfaceAlt : pal.tint,
              borderRadius: BorderRadius.circular(14)),
          child: Text(label,
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: onTap == null ? pal.secondary : Colors.white)),
        ),
      );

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
                child: Text(tr('恢复'), style: TextStyle(color: pal.red))),
          ],
        ),
      );
}
