/// 数据模型版本管理与兼容解析规范（P1-03）。
///
/// 数据结构以 JSON 为准、模型为只读视图（见 `data/models.dart`）：
/// - 未知字段与缺失字段都不会导致读取失败（原始 Map 原样保留，未知字段不丢弃）；
/// - 模型结构升级通过 [kModelSchemaVersion] 递增标记，写入 `raw['modelSchemaVersion']`；
/// - 标记只做「幂等补齐」，不删除、不改写任何历史业务字段，保证旧版本 JSON 可读。
library;

import 'package:youshu_app/core/logging/app_logger.dart';
import 'package:youshu_app/data/models/models.dart';

/// 当前数据模型结构版本。
/// v1：历史默认（无标记）；v2：P1 规范化（统一金额精度工具、安全解析入口、模型版本字段）。
const int kModelSchemaVersion = 2;

/// 规则口径迁移版本（与 `raw['ruleSchemaVersion']` 对应）。
/// v2 RC 到账明细；v4 RC 余数修复；v5 rcCreditOf 关联；v6 清理系统账单积分；
/// v7 权益历史数据安全迁移；v8 2027 内地/澳门特别奖赏（登记/月门槛/月封顶）重算待到账积分。
/// 启动后台迁移与主线程迁移必须共用同一常量。
const int kRuleSchemaVersionConst = 8;

/// 品牌图标迁移版本（与 `raw['brandIconSchemaVersion']` 对应）。
const int kBrandIconSchemaVersionConst = 2;

/// `raw` 中记录模型结构版本的键名。
const String kModelSchemaVersionKey = 'modelSchemaVersion';

/// 模型版本升级器：只补齐版本标记，不做破坏性改写。
class ModelSchemaUpgrader {
  ModelSchemaUpgrader._();

  /// 确保 [st] 带有当前模型版本标记；返回是否改动了数据。
  ///
  /// 幂等：已是最新版本时直接返回 false。
  static bool ensure(IcostState st) {
    final applied = st.modelSchemaVersion;
    if (applied >= kModelSchemaVersion) return false;
    st.raw[kModelSchemaVersionKey] = kModelSchemaVersion;
    if (applied > 0) {
      AppLogger.info('模型版本升级 $applied -> $kModelSchemaVersion',
          scope: 'migration');
    }
    return true;
  }
}

/// 判断一个对象是否可作为合法的状态 JSON 读取（必须为 Map）。
/// 未知字段保留，不要求特定键存在；空 Map 也视为合法（会用默认值）。
bool isReadableStateJson(dynamic value) => value is Map;
