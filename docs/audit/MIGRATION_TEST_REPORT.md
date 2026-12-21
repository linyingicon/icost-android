# 有数 App 数据迁移测试报告

- 版本：v1.5.17+190
- 方式：自动化测试（临时目录、独立测试库、模拟旧数据）；不触碰用户真实账本；所有测试先写临时文件/数据库并在 `tearDown` 清理。

## 1. 测试矩阵

| 场景 | 状态 | 证据/结果 |
|---|---|---|
| 旧 JSON 明文读取 | **PASS** | `migration_audit_test.dart`：无 `YSC1:` 前缀的旧明文 JSON 可直接读取，7 条记录完整 |
| 旧 JSON 密文读取（未压缩 YSC1） | **PASS** | `security_audit_test.dart` 构造历史未压缩 YSC1 密文可解密；`migration_audit_test.dart` 旧密文 JSON 读取前后数量与金额一致 |
| 旧 SQLite 数据升级（v1→v4） | **PASS** | `sqlite_store_audit_test.dart`：v1 旧结构升级后 `payload_hash` 列存在、投影表为空（已移除）、`user_version=4`、原 3 条数据完整读出 |
| SQLite v3→v4 清理投影表 | **PASS** | 新增用例：v3 库含 7 张空投影表与主数据/快照，打开后投影表全部移除、`payload_hash` 一致、4 条记录完整、`user_version=4` |
| SQLite 明文 → SQLCipher 加密库迁移 | **PASS（桌面模拟）** | `sqlcipher_migration_test.dart` 用独立文件模拟加密目标：表结构/索引/数据/`user_version` 完整拷贝，原明文库重命名为 `.plain-legacy-*` 且字节保留；失败时清理临时文件原库不变；非明文/不存在跳过 |
| SQLCipher 页面密钥派生 | **PASS** | `DataCipher.deriveSubkey` 64 位 hex 稳定、不同 purpose 隔离 |
| 新增字段兼容 | **PASS** | `ModelSchemaUpgrader.ensure` 幂等补齐 `modelSchemaVersion=2`；未知字段原样保留 |
| 启动迁移幂等/重复执行 | **PASS** | `runBootMigrations` 连续执行两次，记录数一致、`ruleSchemaVersion`/`brandIconSchemaVersion` 已落位、新增记录不重复生成 |
| 后台迁移版本标记补齐 | **PASS** | 后台 `boot_migration` 已补 `ModelSchemaUpgrader.ensure(st)` 并测试验证 |
| 迁移中断/失败不破坏原始数据 | **PASS** | 旧 JSON 首次迁移原文件字节不变；SQLite 加密迁移失败保留原库；存储阻塞场景旧 JSON 仍可完整读取 |
| 旧 JSON → SQLite 迁移记录 | **PASS** | `migration_history` 写入 1 条 `legacy_json_to_sqlite_v1`，状态 `completed`；第二次启动不重复写入 |
| 脏数据容错 | **PASS** | `NaN`/`Infinity`/非法金额字符串回退 0；`runBootMigrationsEntry` 不抛出未捕获异常 |
| 真实老版本设备数据迁移（含真机 SQLCipher/Keystore） | **NOT_VERIFIED** | 无历史真机备份样本/真机环境；Keystore 解封失败行为仅通过注入桩单测验证 |

## 2. 关键实现位置

- `lib/data/migrations/boot_migration.dart`：后台启动迁移（主题/图标/债务符号/系统账单标记/演示凭据清理/RC 规则/模型版本/到期补记）。
- `lib/data/migrations/migration_controller.dart`、`schema.dart`：前台版本化迁移与模型版本。
- `lib/core/database/database_manager.dart`：SQLite schema v4、v1→v4 `onUpgrade`、旧 JSON 首次迁移与 `migration_history`。
- `lib/core/database/sqlite_encryption_migration.dart`：明文 SQLite → SQLCipher 加密库原位迁移（ATTACH 拷贝 + 原子换入 + `.plain-legacy-*` 保留）。
- `lib/core/security/key_manager_io.dart`：`YSK2:` Keystore 封装密钥加载/旧明文密钥升级。
- `lib/core/storage/json_storage_io.dart`：旧 JSON/`.bak`/`.daily` 读取与 `.tmp` 原子写入。

## 3. 结论

迁移相关可验证项全部 **PASS**（全量 1430 用例）；v4 清理投影表不丢失任何主数据。真实旧版本数据（尤其是 Android 真机上的历史文件、Keystore/SQLCipher 组合）迁移仍标记 `NOT_VERIFIED`，建议发布前用脱敏历史备份做一次覆盖安装冒烟测试。
