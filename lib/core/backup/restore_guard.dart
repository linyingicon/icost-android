/// 恢复 / 导入统一入口：解析 + 结构校验 + 模型版本校验。
///
/// WebDAV、云同步、剪贴板导入、快照恢复都必须经过这里，避免某条入口
/// 只做了 JSON 解析而绕过 `RestoreService.validateParsed`，把高版本或
/// 畸形结构的备份写进当前账本。
library;

import 'package:youshu_app/core/backup/backup_service.dart';
import 'package:youshu_app/core/backup/backup_validator.dart';
import 'package:youshu_app/core/backup/restore_service.dart';
import 'package:youshu_app/data/models/models.dart';

class RestoreGuard {
  RestoreGuard._();

  /// 解析并校验备份文本（明文 JSON 或 `YSBK1:` 密码加密备份）。
  ///
  /// 成功返回 `state`；失败返回 `error`（可直接展示给用户），且不改动任何现有数据。
  static Future<({IcostState? state, String? error})> decodeVerified(
    String text, {
    String password = '',
  }) async {
    final parsed = await Exporter.decodeAsync(text, password: password);
    if (parsed == null) {
      return (state: null, error: '备份内容无效、密码错误或已损坏');
    }
    final error = RestoreService.validateParsed(
      parsed,
      isValidShape: BackupValidator.isValidStateShape,
    );
    if (error != null) return (state: null, error: error);
    return (state: parsed, error: null);
  }

  /// 同步版本：用于快照等已是明文的场景。
  static ({IcostState? state, String? error}) decodeVerifiedSync(String? text) {
    final parsed = BackupValidator.decodeValidatedPayload(text);
    if (parsed == null) {
      return (state: null, error: '备份内容无效或已损坏');
    }
    final error = RestoreService.validateParsed(
      parsed,
      isValidShape: BackupValidator.isValidStateShape,
    );
    if (error != null) return (state: null, error: error);
    return (state: parsed, error: null);
  }
}
