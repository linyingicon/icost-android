import 'package:flutter/material.dart';

import 'package:youshu_app/data/datasources/cloudbase.dart';
import 'package:youshu_app/data/datasources/webdav.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// WebDAV 备份选择弹层：按服务器修改时间从新到旧，第一条就是最新一份。
/// 返回用户选中的备份文件；取消返回 null。
Future<DavFileInfo?> showDavBackupPicker(
  BuildContext context,
  List<DavFileInfo> files, {
  String title = '选择要恢复的备份',
  String subtitle = '按备份时间从新到旧排列，最新一份排第一条',
}) {
  return showAppSheet<DavFileInfo>(
      context: context,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.78,
      ),
      builder: (ctx) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                            color: pal.blueSoft,
                            borderRadius: BorderRadius.circular(13)),
                        child: Icon(Icons.cloud_download_outlined,
                            size: 20, color: pal.tint),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title,
                                style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: pal.label)),
                            const SizedBox(height: 4),
                            Text(subtitle,
                                style: TextStyle(
                                    fontSize: 12, color: pal.secondary)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: files.length,
                      itemBuilder: (_, i) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _DavBackupTile(
                          file: files[i],
                          latest: i == 0,
                          onTap: () => Navigator.pop(ctx, files[i]),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(Icons.info_outline, size: 13, color: pal.tertiary),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(tr('备份从新到旧排列，可选一份覆盖恢复（恢复前自动留 .bak）。'),
                            style:
                                TextStyle(fontSize: 10.5, color: pal.tertiary)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      style: TextButton.styleFrom(
                        backgroundColor: pal.surfaceAlt,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: Text(tr('取消'),
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: pal.secondary)),
                    ),
                  ),
                ],
              ),
            ),
          ));
}

class _DavBackupTile extends StatelessWidget {
  final DavFileInfo file;
  final bool latest;
  final VoidCallback onTap;

  const _DavBackupTile({
    required this.file,
    required this.latest,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
          decoration: BoxDecoration(
            color: pal.surfaceAlt,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: pal.separator, width: 0.6),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                    color: pal.blueSoft,
                    borderRadius: BorderRadius.circular(12)),
                child: Icon(Icons.insert_drive_file_outlined,
                    size: 19, color: pal.tint),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(file.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: pal.label)),
                        ),
                        if (latest) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                                color: pal.blueSoft,
                                borderRadius: BorderRadius.circular(6)),
                            child: Text(tr('最新'),
                                style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w600,
                                    color: pal.tint)),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                        '${fmtDavBackupAt(file.modified)} · ${fmtBackupBytes(file.bytes)}',
                        style: TextStyle(
                            fontSize: 11, height: 1.4, color: pal.secondary)),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.chevron_right, size: 18, color: pal.chevron),
            ],
          ),
        ),
      ),
    );
  }
}

String fmtDavBackupAt(DateTime? at) {
  if (at == null) return '时间未知';
  final dt = at.toLocal();
  String p(int v) => v.toString().padLeft(2, '0');
  return '${dt.year}-${p(dt.month)}-${p(dt.day)} ${p(dt.hour)}:${p(dt.minute)}';
}

/// 云端备份选择弹层：最多 3 份，新的在前。
/// 返回选中的备份下标；取消返回 null。
Future<int?> showCloudBackupPicker(
  BuildContext context,
  List<CloudBackup> backups, {
  String title = '选择云端备份',
  String subtitle = '选择要恢复到本机的备份',
  String cancelText = '取消',
}) {
  return showAppSheet<int>(
      context: context,
      builder: (ctx) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                            color: pal.blueSoft,
                            borderRadius: BorderRadius.circular(13)),
                        child: Icon(Icons.cloud_download_outlined,
                            size: 20, color: pal.tint),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title,
                                style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: pal.label)),
                            const SizedBox(height: 4),
                            Text(subtitle,
                                style: TextStyle(
                                    fontSize: 12, color: pal.secondary)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  for (int i = 0; i < backups.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _BackupTile(
                        backup: backups[i],
                        latest: i == 0,
                        onTap: () => Navigator.pop(ctx, i),
                      ),
                    ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(Icons.info_outline, size: 13, color: pal.tertiary),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(tr('云端最多保留 3 份，超出后自动覆盖日期最早的一份。'),
                            style:
                                TextStyle(fontSize: 10.5, color: pal.tertiary)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      style: TextButton.styleFrom(
                        backgroundColor: pal.surfaceAlt,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: Text(cancelText,
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: pal.secondary)),
                    ),
                  ),
                ],
              ),
            ),
          ));
}

class _BackupTile extends StatelessWidget {
  final CloudBackup backup;
  final bool latest;
  final VoidCallback onTap;

  const _BackupTile({
    required this.backup,
    required this.latest,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
          decoration: BoxDecoration(
            color: pal.surfaceAlt,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: pal.separator, width: 0.6),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                    color: pal.blueSoft,
                    borderRadius: BorderRadius.circular(12)),
                child: Icon(Icons.cloud_outlined, size: 19, color: pal.tint),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                            latest
                                ? '最近备份'
                                : (backup.auto
                                    ? '自动备份'
                                    : '备份 ${backup.index + 1}'),
                            style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: pal.label)),
                        if (backup.auto) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                                color: pal.green.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6)),
                            child: Text(tr('自动'),
                                style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w600,
                                    color: pal.green)),
                          ),
                        ],
                        if (latest) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                                color: pal.blueSoft,
                                borderRadius: BorderRadius.circular(6)),
                            child: Text(tr('最新'),
                                style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w600,
                                    color: pal.tint)),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                        '${fmtBackupAt(backup.at)} · ${backup.records} 条 · ${fmtBackupBytes(backup.bytes)}',
                        style: TextStyle(
                            fontSize: 11, height: 1.4, color: pal.secondary)),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.chevron_right, size: 18, color: pal.chevron),
            ],
          ),
        ),
      ),
    );
  }
}

String fmtBackupAt(String iso) {
  final dt = DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return '时间未知';
  String p(int v) => v.toString().padLeft(2, '0');
  return '${dt.year}-${p(dt.month)}-${p(dt.day)} ${p(dt.hour)}:${p(dt.minute)}';
}

String fmtBackupBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}
