/// 恢复前校验服务（P0-06 / 目录重构）：校验解析后的完整状态是否可安全应用。
library;

import '../../data/migrations/schema.dart';
import '../../data/models/models.dart';

class RestoreService {
  RestoreService._();

  /// 校验失败返回面向用户的错误原因；可安全恢复时返回 null。
  static String? validateParsed(
    IcostState parsed, {
    required bool Function(Map<String, dynamic> raw) isValidShape,
  }) {
    if (!isValidShape(parsed.raw)) {
      return '备份缺少必要的数据结构（records 等），已拒绝恢复';
    }
    if (parsed.modelSchemaVersion > kModelSchemaVersion) {
      return '备份数据版本（${parsed.modelSchemaVersion}）高于当前应用支持的版本（$kModelSchemaVersion），已拒绝恢复';
    }
    return null;
  }
}
