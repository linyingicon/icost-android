# 数据迁移与兼容性说明

## 1. 版本维度

| 维度 | 字段 | 当前值 / 位置 | 说明 |
| --- | --- | --- | --- |
| 存储容器 schema | `app_state.schema_version` | 3（`core/database/database_version.dart`） | SQLite 表结构版本 |
| 规则口径 | `raw['ruleSchemaVersion']` | 7（`data/migrations/schema.dart`） | 周期/到账/权益/RC 等业务规则迁移标记 |
| 品牌图标 | `raw['brandIconSchemaVersion']` | 2（同上） | 账户品牌图标映射版本 |
| 模型 schema | `raw['modelSchemaVersion']` | 2（同上） | 模型级升级标记（`ModelSchemaUpgrader.ensure` 幂等写入） |
| JSON 对外版本 | `raw['version']` | 保持 1 | 与历史导出/同步协议兼容 |

> 修复点：P0 阶段发现后台启动迁移硬编码规则版本 6，导致 v7 权益迁移被跳过；
> 现启动后台迁移（`data/migrations/boot_migration.dart`）与主线程迁移
> （`data/migrations/migration_controller.dart`）共用 `kRuleSchemaVersionConst = 7`。

## 2. 迁移执行顺序

1. 读取旧 JSON / SQLite payload → 后台 isolate 解密 + `jsonDecode` + `IcostState.fromJson`
   （`data/migrations/boot_migration.dart::runBootMigrations`）。
2. 后台 isolate 执行规则迁移：
   `fixThemeDefault` → `fixAccentDefault` → `fixAccountBrandIcons` → `fixHkCardRegion` →
   `fixDebtSign` → `linearizeDefaultCategoryIcons` → `fixSystemRecordFlags` →
   `clearBuiltinDemoCredential` → `fixRcChoiceRate` → `fixRcAccountName` →
   `syncRulesToCurrent` → `reconcileAllRcBalances` → `ensureModelSchema`。
3. 单项迁移用 `safe()` 包裹并收集错误，单步失败不阻断其他步骤，错误回主线程记录日志。
4. 主线程 `_applyBootMigrationsInBackground` 合并结果；有落盘需求时走受控保存。

## 3. 数据安全规则落实

- **不自动清空**：解析失败 / 超时 / 损坏进入只读保护（`readOnly`），绝不把空状态写回磁盘。
- **超时保护**：加载超时看门狗（UI 4 秒 / Controller 6 秒 / 硬超时 90 秒）仅装配内存只读兜底，
  且 `_flushSave` 在 `readOnly` 下直接返回。
- **失败回滚**：Repository 层提供 `RepositoryTransaction`（按分区分区 JSON 深拷贝快照，
  抛异常回滚），关键写操作可组合使用。
- **未知字段保留**：`IcostState` 以原始 `Map` 为事实来源，`fromJson` 不清洗未知字段；
  安全解析 `safe_json.dart` 对 NaN/Infinity/类型不符做回退，但不删除未知键。
- **幂等**：`ModelSchemaUpgrader.ensure` 重复执行不产生副作用；规则迁移重复执行不新增账单
  （已有测试覆盖“重复迁移幂等”）。
- **完整性检查**：`data/data_health.dart` 只读检测重复主键、非法金额、孤儿账户引用等，
  报告问题但不修改数据，异常横幅提供「重试加载 / 恢复备份」入口。

## 4. 备份 / 恢复兼容

- 导出 JSON 结构保持历史格式（`version` / `records` / `accounts` / `categories` /
  `ledgers` / `benefits` / `settings` / `syncMeta`），仅清空凭据字段后导出。
- 恢复前 `BackupValidator.isValidStateShape` 校验必需结构（`records` 必须为数组），
  再由 `RestoreService.validateParsed` 校验模型版本不超过 `kModelSchemaVersion`；
  失败不改状态、不覆盖现有账本。
- 恢复成功后 `replaceState(keepSecurity: true)` 保留本机锁屏与云同步登录凭据；
  恢复前自动保留当前数据副本（快照）。
- AES-256-GCM 密文格式（`YSC1:` 前缀）与旧密钥文件路径保持不变，旧数据无需重新加密。
