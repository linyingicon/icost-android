import 'dart:async';

import 'package:flutter/material.dart';

import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/webdav.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/core/sync/sync_conflict_page.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/backup_password.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/backup_picker.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/cloud_sync_tab.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 跨设备同步：WebDAV 单文件 + 腾讯云开发 CloudBase 双通道
///
/// 独立打开时显示两个通道分段；作为统一「备份与同步」页的分段时，
/// 通过 [embedded]+[channel] 只渲染指定通道，避免重复的分段外壳。
class SyncPage extends StatefulWidget {
  final AppController controller;
  final bool embedded;
  final String? channel;
  SyncPage({
    super.key,
    required this.controller,
    this.embedded = false,
    this.channel,
  });

  @override
  State<SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends State<SyncPage> {
  /// 当前通道：webdav / cloud
  String _channel = 'webdav';

  late final TextEditingController _url;
  late final TextEditingController _user;
  late final TextEditingController _pass;
  late final TextEditingController _path;
  String _status = '';
  bool _busy = false;

  /// 配置是否已齐全：齐全时默认收起表单，只显示「立即上传 / 从云端恢复」
  bool _editing = true;
  Timer? _cfgTimer;

  AppController get c => widget.controller;

  bool get _configured =>
      _url.text.trim().isNotEmpty &&
      _user.text.trim().isNotEmpty &&
      _pass.text.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (widget.channel != null) _channel = widget.channel!;
    final dav = c.store?.webdavMap() ?? <String, dynamic>{};
    _url = TextEditingController(text: '${dav['url'] ?? ''}');
    _user = TextEditingController(text: '${dav['user'] ?? ''}');
    _pass = TextEditingController(text: '${dav['pass'] ?? ''}');
    _path = TextEditingController(text: '${dav['path'] ?? 'icost-sync.json'}');
    final at = '${dav['lastAt'] ?? ''}';
    final info = '${dav['lastInfo'] ?? ''}';
    _status =
        at.isEmpty ? '还没有同步过' : '上次同步 $at${info.isEmpty ? '' : ' · $info'}';
    // 已配置过就默认收起表单，打开页面即可直接同步
    _editing = !_configured;
    for (final ctl in <TextEditingController>[_url, _user, _pass, _path]) {
      ctl.addListener(_onConfigChanged);
    }
  }

  @override
  void didUpdateWidget(covariant SyncPage old) {
    super.didUpdateWidget(old);
    if (widget.channel != null && widget.channel != old.channel) {
      setState(() => _channel = widget.channel!);
    }
  }

  /// 输入即保存（防抖 500ms）：第一次填完信息后不用点任何按钮，
  /// 只要不清除配置，下次打开就能直接快捷同步。
  void _onConfigChanged() {
    _cfgTimer?.cancel();
    _cfgTimer = Timer(const Duration(milliseconds: 500), () {
      _persist();
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _cfgTimer?.cancel();
    // 兜底保存最后一次输入（用户填完直接返回也能记住）
    _persist();
    _url.dispose();
    _user.dispose();
    _pass.dispose();
    _path.dispose();
    super.dispose();
  }

  WebDavConfig get _cfg => WebDavConfig(
        url: _url.text.trim(),
        user: _user.text.trim(),
        pass: _pass.text,
        path: _path.text.trim().isEmpty ? 'icost-sync.json' : _path.text.trim(),
      );

  void _persist() {
    c.store?.setWebDav({
      'url': _url.text.trim(),
      'user': _user.text.trim(),
      'pass': _pass.text,
      'path': _path.text.trim().isEmpty ? 'icost-sync.json' : _path.text.trim(),
    });
    // 配置输入是高频操作：静默落盘即可，不触发全局重建，也不标记业务数据变更。
    c.commitQuietly();
  }

  Future<void> _run(Future<DavResult> Function(WebDavClient) task) async {
    if (_busy) return;
    if (_cfg.url.trim().isEmpty) {
      setState(() => _status = '先填 WebDAV 服务器地址');
      return;
    }
    final insecure = _cfg.securityError;
    if (insecure != null) {
      setState(() => _status = insecure);
      return;
    }
    _persist();
    setState(() {
      _busy = true;
      _status = '处理中…';
    });
    final r = await task(WebDavClient(_cfg));
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = r.message;
    });
  }

  Future<void> _upload() async {
    await _run((dav) async {
      final r = await dav.upload(await c.exportJsonTextAsync());
      if (!r.ok) return r;
      c.markSyncedNow(
          webdav: true, info: '已上传 ${c.store?.state.records.length ?? 0} 条');
      // 首次上传成功后自动拉起 WebDAV 自动同步（用户手动关掉后不再自动打开）
      c.enableWebdavAutoSyncOnFirstUpload();
      return r;
    });
  }

  Future<void> _download() async {
    await _run((dav) async {
      // 先列出网盘里的备份文件，按服务器修改时间从新到旧，第一条为最新。
      final candidates = await dav.listRestoreCandidates();
      DavResult r;
      String label;
      if (candidates.isNotEmpty) {
        if (!mounted) return DavResult(false, '已取消');
        final picked = await showDavBackupPicker(context, candidates);
        if (picked == null) return DavResult(false, '已取消恢复');
        r = await dav.downloadNamed(picked.name);
        label = '${fmtDavBackupAt(picked.modified)} · ${picked.name}';
      } else {
        // PROPFIND 不可用（或文件夹里没有 .json/.bak）时回退旧逻辑，取最新一份。
        r = await dav.downloadNewest();
        label = '云端最新备份';
      }
      if (!r.ok) return r;
      if (r.body == null || r.body!.isEmpty) {
        return DavResult(false, '云端备份内容为空');
      }
      // 明文与加密备份统一走 decodeBackupTextWithPrompt：
      // 内部经 RestoreGuard 做结构 + 模型版本校验，避免高版本/畸形备份被写入。
      if (!mounted) return DavResult(false, '已取消');
      final parsed = await decodeBackupTextWithPrompt(context, c, r.body!);
      if (parsed == null) {
        return DavResult(false, '备份校验未通过、密码错误或已取消');
      }
      if (!mounted) return DavResult(false, '已取消');
      final ok = await _confirm('恢复这份备份？',
          '将用 $label 的 ${parsed.records.length} 条记录覆盖本机（恢复前会自动保留一份快照）。');
      if (ok != true) return DavResult(false, '已取消恢复');
      c.replaceState(parsed, keepSecurity: true);
      c.markSyncedNow(webdav: true, info: '已恢复 ${parsed.records.length} 条');
      return DavResult(true, '已从云端恢复 ${parsed.records.length} 条记录');
    });
  }

  /// WebDAV 自动同步开关：开启后立即补一次上传；关闭只影响后续自动上传。
  void _setWebdavAutoSync(bool v) {
    c.store?.setWebDav({'autoSync': v});
    c.commitQuietly();
    c.rescheduleAutoSync();
    if (mounted) setState(() {});
    if (v) unawaited(c.webdavAutoSyncNow(force: true));
  }

  @override
  Widget build(BuildContext context) {
    final body = _channelBody();
    final banners = <Widget>[
      SyncConflictBanner(controller: c),
      SyncProgressCard(controller: c),
    ];
    if (widget.embedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [...banners, body],
      );
    }
    return IcosPage(
      title: '跨设备同步',
      center: icosSegmented(
        const <(String, String)>[('webdav', 'WebDAV'), ('cloud', '实时同步')],
        _channel,
        (v) => setState(() => _channel = v),
      ),
      children: [...banners, body],
    );
  }

  Widget _channelBody() {
    final dav = c.store?.webdavMap() ?? <String, dynamic>{};
    final at = '${dav['lastAt'] ?? ''}';

    if (_channel == 'cloud') return CloudSyncTab(controller: c);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (!_editing && _configured)
        _quickCard()
      else ...[
        _fieldCard(
            '服务器地址', _url, 'https://dav.example.com/remote.php/dav/files/me',
            hint: '仅支持 HTTPS（本机/局域网地址可用 HTTP）；坚果云、群晖、Nextcloud 等地址都行'),
        const SizedBox(height: 10),
        _fieldCard('账号', _user, '账号'),
        const SizedBox(height: 10),
        _fieldCard('密码', _pass, '密码',
            obscure: true, hint: '坚果云请填「应用密码」，不是登录密码'),
        const SizedBox(height: 10),
        _fieldCard('文件名', _path, 'icost-sync.json',
            hint: '备份会存放在网盘的「${WebDavConfig.defaultFolder}」文件夹里，文件夹会自动创建'),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            tr('填写后自动保存，下次打开可直接上传/恢复，无需重填。'),
            style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.5),
          ),
        ),
        if (_configured) ...[
          const SizedBox(height: 8),
          _ghostButton('收起配置，直接同步', () => setState(() => _editing = false)),
        ],
        const SizedBox(height: 14),
        _ghostButton('测试连接', _busy ? null : () => _run((d) => d.test())),
        const SizedBox(height: 8),
        _primaryButton('上传本机数据', _busy ? null : _upload),
        const SizedBox(height: 8),
        _ghostButton('从云端恢复', _busy ? null : _download),
      ],
      const SizedBox(height: 14),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child:
            Text(_status, style: TextStyle(fontSize: 12.5, color: pal.label)),
      ),
      const SizedBox(height: 6),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Text(
          at.isEmpty
              ? '文件存「${WebDavConfig.defaultFolder}」文件夹；手动留 1 份，自动留 3 份，满 3 份覆盖最早。恢复可选任意备份（最新在前，恢复前先备份）。'
              : '上次同步：$at。手动存「${WebDavConfig.defaultFolder}」，自动留 3 份满则覆盖最早；恢复可选任意一份（最新在前，覆盖前先备份）。',
          style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6),
        ),
      ),
    ]);
  }

  /// 已配置后的快捷同步卡片：不显示账号密码，只保留一个上传和一个恢复按钮
  Widget _quickCard() {
    final dav = c.store?.webdavMap() ?? <String, dynamic>{};
    final at = '${dav['lastAt'] ?? ''}';
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
          color: pal.surface, borderRadius: BorderRadius.circular(18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.cloud_done_outlined, size: 18, color: pal.tint),
              const SizedBox(width: 8),
              Expanded(
                child: Text(tr('WebDAV 已配置'),
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: pal.label)),
              ),
              GestureDetector(
                onTap: () => setState(() => _editing = true),
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Text(tr('修改'),
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: pal.tint)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(_serverLabel(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: pal.secondary)),
          if (at.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text('上次同步 $at',
                style: TextStyle(fontSize: 11, color: pal.tertiary)),
          ],
          const SizedBox(height: 6),
          settingRow(
            icon: Icons.cloud_sync_outlined,
            label: '自动同步',
            value: c.webdavAutoSyncEnabled
                ? (dav['lastAutoAt'] == null || '${dav['lastAutoAt']}'.isEmpty
                    ? '已开启'
                    : '上次 ${dav['lastAutoAt']}')
                : '未开启',
            toggle: icosSwitch(c.webdavAutoSyncEnabled, _setWebdavAutoSync),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: _primaryButton('立即上传', _busy ? null : _upload)),
              const SizedBox(width: 10),
              Expanded(child: _ghostButton('从云端恢复', _busy ? null : _download)),
            ],
          ),
        ],
      ),
    );
  }

  String _serverLabel() {
    final raw = _url.text.trim();
    try {
      final u = Uri.parse(raw);
      if (u.host.isNotEmpty) {
        return u.port > 0
            ? '${u.host}:${u.port}${u.path}'
            : '${u.host}${u.path}';
      }
    } catch (_) {}
    return raw;
  }

  Widget _ghostButton(String label, VoidCallback? onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(14)),
          child: Text(label,
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w600, color: pal.label)),
        ),
      );

  Widget _primaryButton(String label, VoidCallback? onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: pal.tint, borderRadius: BorderRadius.circular(14)),
          child: Text(label,
              style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Colors.white)),
        ),
      );

  Widget _fieldCard(String label, TextEditingController ctl, String hintText,
          {bool obscure = false, String? hint}) =>
      Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
            color: pal.surface, borderRadius: BorderRadius.circular(18)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: pal.secondary)),
            const SizedBox(height: 8),
            Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(
                  color: pal.surfaceAlt,
                  borderRadius: BorderRadius.circular(12)),
              child: TextField(
                controller: ctl,
                obscureText: obscure,
                style: TextStyle(fontSize: 14, color: pal.label),
                decoration: InputDecoration(
                  hintText: hintText,
                  hintStyle: TextStyle(fontSize: 12.5, color: pal.chevron),
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                  border: InputBorder.none,
                ),
              ),
            ),
            if (hint != null)
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Text(hint,
                    style: TextStyle(
                        fontSize: 11, color: pal.tertiary, height: 1.4)),
              ),
          ],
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
