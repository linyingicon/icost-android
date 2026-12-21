# 有数 App 数据库审计报告

- 版本：v1.5.17+190
- 范围：SQLite 结构、查询、索引、事务并发、缓存、统计实现方式

## 1. 结构现状

| 表 | 用途 | 写入情况 |
|---|---|---|
| `app_state` | 单行（id=1）存整份加密状态：`schema_version`、`revision`、`payload`（AES-GCM 密文）、`payload_hash`、`updated_at` | 每次保存 upsert |
| `backup_snapshots` | 自动快照（最多 7 份 `auto-%`）与每日快照，存密文 payload、`record_count`、`payload_hash`、`created_at` | 保存/快照写入 |
| `migration_history` | 旧 JSON → SQLite 首次迁移记录 | 迁移时写入 1 行 |

Schema 版本 `kStateStoreSchemaVersion = 4`；升级逻辑：
- v1/v2/v3 → v4：`DROP TABLE IF EXISTS` 移除 7 张从未写入的预留投影表（`records_projection` 等，含 `raw_json` 字段的空壳）；v1→v3 期间补齐的 `backup_snapshots.payload_hash` 列逻辑保留。
- 全新安装只创建上述 3 张业务表；`wipeAsync` 清理这 3 张表。
- Android 上数据库由 SQLCipher 整库加密（见 `SECURITY_AUDIT.md`）；Linux 测试用普通 SQLite FFI 验证结构与迁移。

## 2. 状态标记

| 检查项 | 状态 | 说明 |
|---|---|---|
| 主要数据库查询 | **PASS** | 仅 `app_state`、`backup_snapshots` 的点查/列表；业务查询全部在内存 `Store`/`RecordIndex`，不查 SQLite |
| 分页 | **PASS（列表层）** | 账单列表新增增量分页（每页 200 笔 + 底部「加载更多」），超大账本同月账单不再一次构建全部行 Widget；`test/widget/records/bills_pagination_test.dart` 覆盖 450 条分页加载。无 SQL 分页（整包加密存储架构不适用） |
| 索引 | **PASS** | v4 移除 7 张空壳投影表及其无效索引；`RecordIndex` 自身提供 id/账户/RC 账户/账本/月份/待到账/从属指向分组索引 |
| 投影表死结构 | **PASS（已移除）** | v4 迁移清理，不再占空间、不再保留 `raw_json` 潜在明文副副本；升级测试验证原主数据完整 |
| 统计 SQL 聚合 | **不采用（已明确架构决策）** | 当前为「整包 AES-GCM 密文 + 内存索引」；统计在 Dart 内存执行并通过缓存/索引优化（见下）。已删除不具备收益的预留投影表，不再保留半成品 SQL 层 |
| 事务与原子性 | **PASS** | 所有写入在 `db.transaction` 内；先查旧值→插快照→更新主记录→裁剪快照，原子提交 |
| 并发与连接管理 | **PASS** | 单连接缓存；`_writeQueue` 串行化写；`PRAGMA busy_timeout=5000`、WAL、`runWithSqliteBusyRetry` 最多 4 次退避；打开数据库超时；失败不缓存 Future |
| 重复查询/重复读取 | **PASS** | 启动元数据只查 `id/record_count/length(payload)`，不解密旧快照；legacy `.bak/.daily` 仅一次后台懒扫描；保存时复用 `_lastRecordCount` 不重新解析密文 |
| 内存缓存策略 | **PASS** | `Store.index` 改为 O(1) 快路径：列表引用/长度 + 账本名匹配直接返回缓存；所有写路径显式 `markRecordsChanged()` 递增版本并丢弃缓存（含记录增删改、待到账翻转、AA 重建、RC 积分重算/到账、账本/分类/迁移、详情页改账本、保存后状态替换）；20 次访问 100k 条由 342ms→0ms；`SqliteStateStore` 移除常驻整份明文 JSON 的 `_payload` 字段（改为布尔 `_hasPayload`），100k 读取峰值 RSS 451MB→443MB |
| 真机数据库行为 | **NOT_VERIFIED** | 无 Android 真机/模拟器；WAL/锁竞争/低存储/断电恢复/Keystore+SQLCipher 组合仅桌面 FFI 与注入测试覆盖 |

## 3. 查询清单与风险

- `loadAsync()`：`SELECT app_state WHERE id=1 LIMIT 1` → 后台 isolate 解密/解析；无结果时从旧 JSON 迁移；异常走 `_recoverLegacy`。
- `_writePayload()`：事务内查询旧行、插入快照、upsert 主行、插入迁移记录。
- `_refreshCaches()`：`backup_snapshots` 按 `created_at DESC` 查询元数据 + `length(payload)`，不读 payload 本体。
- `readSnapshotTextAsync()` / `readBackupTextAsync()`：按 id / 排序 LIMIT 1 查密文，后台 isolate 解密并校验 `payload_hash`。
- `sqlite_store_audit_test.dart` 通过 `sqflite_common_ffi` 执行真实 SQLite 建库、v1→v4 升级、v3→v4 清理投影表、篡改、快照、迁移测试（Linux 桌面 SQLite，非 Android 真机）。

## 4. 已确认问题与处理结论

1. 空投影表死结构：**已修复**——v4 迁移删除 7 张空表；升级保留全部主数据/快照/迁移历史。
2. 100k 统计耗时：`monthBudgetSpend` 221ms→189ms、`summaryAll` 79ms→45ms、`search` 71ms→52ms、`recordsForMonth` 184ms→178ms（主机 debug JIT，非真机）；继续采用内存索引方案，不启用 SQL 聚合。
3. `store.index` O(n) 校验：**已修复**——改显式版本失效，补齐所有 store 写路径与详情页直接改账本路径；修复过程中发现并修正自动补丁造成的 4 处参数列表误插与 1 处无花括号 if 语义问题，相关测试与全量回归通过。
4. 真机 SQLite 行为：**NOT_VERIFIED**（无设备）。
