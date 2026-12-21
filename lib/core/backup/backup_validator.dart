/// 备份完整性校验（P0-06 / 目录重构）：结构检查与安全解析。
library;

import '../../data/models/models.dart';
import '../utils/safe_json.dart';

class BackupValidator {
  BackupValidator._();

  /// 结构校验：状态 JSON 必须是对象且 `records` 为数组，关键集合若存在则类型必须正确。
  static bool isValidStateShape(Map<String, dynamic> raw) {
    if (raw['records'] is! List) return false;
    if (raw.containsKey('accounts') && raw['accounts'] is! List) return false;
    if (raw.containsKey('categories') && raw['categories'] is! List)
      return false;
    if (raw.containsKey('ledgers') && raw['ledgers'] is! List) return false;
    if (raw.containsKey('benefits') && raw['benefits'] is! List) return false;
    return true;
  }

  /// 解析并校验备份 / 快照内容：必须是 JSON 对象且含 `records` 数组。
  /// 校验失败返回 null（不修改任何现有数据）。
  static IcostState? decodeValidatedPayload(String? text) {
    if (text == null || text.trim().isEmpty) return null;
    try {
      final data = decodeJsonObjectOrNull(text);
      if (data == null) return null;
      if (!isValidStateShape(data)) return null;
      return IcostState.fromJson(data);
    } catch (_) {
      return null;
    }
  }
}
