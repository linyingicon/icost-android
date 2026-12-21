import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/backup/backup_service.dart';
import 'package:youshu_app/core/backup/restore_guard.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';

/// 备份密码输入/设置弹层。返回 null 表示取消；返回空字符串表示清除密码。
Future<String?> askBackupPassword(
  BuildContext context, {
  String title = '备份加密密码',
  String? initial,
  String hint = '',
}) {
  final ctl = TextEditingController(text: initial ?? '');
  return showAppDialog<String>(
    context: context,
    builder: (ctx) => AppDialog(
      title: Text(title, style: const TextStyle(fontSize: 16)),
      icon: Icons.lock_outline_rounded,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hint.isNotEmpty) ...[
            Text(hint,
                style:
                    TextStyle(fontSize: 12, color: pal.secondary, height: 1.5)),
            const SizedBox(height: 10),
          ],
          TextField(
            controller: ctl,
            obscureText: true,
            autofocus: true,
            style: const TextStyle(fontSize: 14),
            decoration: const InputDecoration(
              hintText: '输入备份密码',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('取消'))),
        TextButton(
            onPressed: () => Navigator.pop(ctx, ctl.text.trim()),
            child: Text(tr('确定'))),
      ],
    ),
  );
}

/// 解析云端/外部备份：明文 JSON 或 YSBK1 加密备份，统一经 [RestoreGuard]
/// 做结构 + 模型版本校验。校验失败会提示具体原因并返回 null。
Future<IcostState?> decodeBackupTextWithPrompt(
  BuildContext context,
  AppController c,
  String body,
) async {
  Future<IcostState?> verify(String text, String password,
      {bool silent = false}) async {
    final r = await RestoreGuard.decodeVerified(text, password: password);
    if (r.error == null) return r.state;
    if (!silent && context.mounted) showAppToast(context, r.error!);
    return null;
  }

  if (!Exporter.isEncryptedBackup(body)) return verify(body, '');
  final stored = c.store?.backupPassword() ?? '';
  if (stored.isNotEmpty) {
    // 本机保存的密码只是「自动尝试」：失败时不提示，继续弹窗让用户输入。
    final r = await verify(body, stored, silent: true);
    if (r != null) return r;
  }
  if (!context.mounted) return null;
  final pass = await askBackupPassword(
    context,
    title: '输入备份密码',
    hint: '这份备份已加密，请输入导出时设置的备份密码。',
  );
  if (pass == null || pass.isEmpty) return null;
  return verify(body, pass);
}
