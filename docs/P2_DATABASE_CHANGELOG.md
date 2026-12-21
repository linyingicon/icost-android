# 有数（YouShu）P2 数据库变更记录

- 日期：2026-12-19
- 结论：**本轮未修改 SQLite 表结构、未新增表、未修改 SQLCipher 配置、未修改 AES-256-GCM 流程、未提升模型版本号。**

## 1. 现有结构（未变）

| 对象 | 说明 |
|---|---|
| `app_state` | 单行（id=1）：`schema_version` / `revision` / `payload`（AES-GCM 密文）/ `payload_hash` / `updated_at` |
| `backup_snapshots` | 自动快照与每日快照：密文 payload、`record_count`、`payload_hash`、`created_at` |
| `migration_history` | 旧 JSON → SQLite 迁移记录 |
| `kStateStoreSchemaVersion` | **4**（未变） |
| `kModelSchemaVersion` | **2**（未变） |

## 2. 业务字段变化（全部位于 payload JSON 内，向后兼容）

| 字段 | 类型 | 写入 | 兼容策略 |
|---|---|---|---|
| `records[].arrivalBatches[]` | List<{amount, accountId, date}> | 既有逻辑写入，本轮改为**读取时逐批回退余额** | 缺失时回退旧的单账户口径，与历史数据一致 |
| `records[].refundArrivedAmount` / `claimArrivedAmount` | num | 本轮修正为按已收总额判定后同步 | 缺失视为 0 |
| `periodic[].installments[].refunded` | num | 本轮新增写入（部分退款冲减） | 缺失视为 0，不影响旧计划 |
| `periodic[].installments[].principal` | num | 部分退款时递减并置 `void` | 旧值原样可用 |
| `accounts[].deposit` | num | 本轮新建账户补写 | 缺失时按 0 展示 |
| `accounts[].fpsId` | String | 本轮新建账户补写 | 缺失为空串 |
| `accounts[].rcSourceAccountIds` | List<String> | 本轮新建账户补写 | 缺失时回退旧「按卡名识别」逻辑 |
| `records.extra.aaPaidAmount` | num | AA 收款时留痕账单币种金额 | 缺失时把转账金额换算回账单币种 |
| `settings.cloudbase.lastAt` / `settings.webdav.lastAt` | String | 自动同步也更新 | 旧数据只有 `lastAutoAt`，读取 `lastAt` 为空时行为与旧版一致（不做冲突判定） |
| `benefits` / `benefitSales` | List | 合并导入新增合并 | 旧备份无该键时等价于空列表 |

## 3. 迁移说明

- 以上字段均为**可选**，`IcostState.fromJson` 对缺失字段使用默认值，因此：
  - 旧备份可直接导入（不需要迁移脚本）；
  - 新数据被旧版本读取时，未知字段被忽略但不破坏结构。
- 因此本轮**没有**新增 `ModelSchemaUpgrader` 步骤，也没有提升 `kModelSchemaVersion`。
- 后续若实现「预算历史 `monthlyByMonth`」「固定资产 `assetKind`」等需要区分新旧语义的字段，**必须**：
  1. 提升 `kModelSchemaVersion`；
  2. 在 `lib/data/migrations/boot_migration.dart` 加幂等迁移（旧 `budget.monthly` 回填为当月值）；
  3. 保留旧字段读取兼容，不删除旧键。

## 4. 数据安全确认

| 保护项 | 状态 |
|---|---|
| 不删除用户账本数据 | 遵守：所有改动为增补字段或逻辑修正 |
| 旧版 JSON 兼容 | 遵守：未改 JSON 顶层结构 |
| SQLite 结构与迁移机制 | 未改动 |
| AES-256-GCM 加解密流程 | 未改动 |
| 备份与恢复 | 增强（统一校验 + 恢复前快照），未改变格式 |
| 云同步协议 | 未改变格式，仅修正判定逻辑 |
| 主 Isolate 大任务 | 未新增主线程大 JSON 处理；新增逻辑均为小对象遍历 |
