import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/backup_page.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/sync_page.dart';

/// 数据备份与同步统一入口：本地备份 / WebDAV / 云同步 三分段。
///
/// 之前「备份与恢复」（本地 .bak 快照）在「我的」页、「跨设备同步」
/// （WebDAV + CloudBase）在账号中心，两处分散。这里合并为一页，
/// 两个旧入口都指向本页，深链 backup/sync 也可用 [initialTab] 落到对应分段。
class BackupSyncPage extends StatefulWidget {
  final AppController controller;
  final String initialTab;
  const BackupSyncPage({
    super.key,
    required this.controller,
    this.initialTab = 'local',
  });

  @override
  State<BackupSyncPage> createState() => _BackupSyncPageState();
}

class _BackupSyncPageState extends State<BackupSyncPage> {
  late String _tab;

  static const List<(String, String)> _tabs = <(String, String)>[
    ('local', '本地备份'),
    ('webdav', 'WebDAV'),
    ('cloud', '云同步'),
  ];

  @override
  void initState() {
    super.initState();
    _tab = _tabs.any((t) => t.$1 == widget.initialTab)
        ? widget.initialTab
        : 'local';
  }

  @override
  void didUpdateWidget(covariant BackupSyncPage old) {
    super.didUpdateWidget(old);
    if (widget.initialTab != old.initialTab &&
        _tabs.any((t) => t.$1 == widget.initialTab)) {
      setState(() => _tab = widget.initialTab);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return IcosPage(
      title: '备份与同步',
      center: icosSegmented(
        _tabs,
        _tab,
        (v) => setState(() => _tab = v),
      ),
      children: [
        _hint(),
        const SizedBox(height: 8),
        switch (_tab) {
          'webdav' => SyncPage(
              key: const ValueKey('sync-webdav'),
              controller: c,
              embedded: true,
              channel: 'webdav'),
          'cloud' => SyncPage(
              key: const ValueKey('sync-cloud'),
              controller: c,
              embedded: true,
              channel: 'cloud'),
          _ => BackupPage(
              key: const ValueKey('backup-local'),
              controller: c,
              embedded: true),
        },
      ],
    );
  }

  Widget _hint() {
    final text = switch (_tab) {
      'webdav' => 'WebDAV：备份到你自己的网盘（坚果云/Nextcloud 等），换设备填同账号即可恢复任选备份。',
      'cloud' => '云同步：数据存云端，登录同账号跨设备恢复，支持自动同步。',
      _ => '本地备份：每次保存自动留一份 .bak 快照，可随时恢复到最近备份点。',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Text(text,
          style: TextStyle(fontSize: 11.5, color: pal.secondary, height: 1.5)),
    );
  }
}
