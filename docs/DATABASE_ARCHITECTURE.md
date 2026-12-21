# 数据库与持久化架构说明

## 1. 文件归属

| 文件 | 职责 |
| --- | --- |
| `lib/core/database/database_manager.dart` | 原 `state_store_io.dart`：SQLite 容器（`SqliteStateStore`）实现，主 payload 读写、快照、迁移历史、投影表刷新 |
| `lib/core/database/database_connection.dart` | 原 `state_store.dart`：按平台选择 SQLite / Web / 默认实现，对外 `createStateStore()` |
| `lib/core/database/database_connection_default.dart` / `_web.dart` | 非 IO / Web 平台的回退实现 |
| `lib/core/database/database_version.dart` | `kStateStoreSchemaVersion = 3`、`kLegacySqliteMigrationName` |
| `lib/core/database/database_transaction.dart` | `isSqliteBusyError()` 与 `runWithSqliteBusyRetry()`（最多 4 次退避重试） |
| `lib/core/storage/storage_manager.dart` | `StatePersistence` 抽象、`LoadStatus/LoadResult`、`parseIcostStateText()` |
| `lib/core/storage/json_storage_io.dart` / `_web.dart` / `_default.dart` | 旧 JSON 文件与 Web localStorage 存储实现 |
| `lib/core/storage/file_storage*.dart` | 应用数据路径、密钥路径、数据库路径、导出文件写入 |
| `lib/core/security/encryption_service.dart` | 原 `data_cipher.dart`：AES-256-GCM 密文封装（`YSC1:` 前缀保持兼容） |
| `lib/core/security/key_manager*.dart` | 原 `data_key*.dart`：密钥读取/生成（文件 / localStorage 平台实现） |

## 2. 连接生命周期

1. `AppController` 启动时创建 `createStateStore(dbPath, legacyJsonPath, keyPath: keyPath)`。
2. SQLite 首次访问通过 `_database` 延迟打开（`openDatabase` 15 秒超时），并发调用共享同一个
   `_dbOpening` Future，避免重复创建连接。
3. 打开时配置 `PRAGMA busy_timeout = 5000` 与 `PRAGMA journal_mode = WAL`（失败不阻断老设备）。
4. 写入路径全部通过单连接串行事务；遇到 `SQLITE_BUSY / SQLITE_LOCKED` 由
   `runWithSqliteBusyRetry` 退避重试。
5. 写失败默认直接抛出，**不删除、不清空数据库**；仅当明确识别为数据库文件损坏
   （malformed / not a database / disk image 等）且存在旧 JSON 源时，才先复制
   `*.corrupt-<ts>` 备份后再重建容器。

## 3. Schema 版本与迁移

- 当前 `version: kStateStoreSchemaVersion (3)`。
- v1：`app_state` / `backup_snapshots` / `migration_history` 与投影表。
- v2：新增投影表（`_createProjections`）。
- v3：`backup_snapshots.payload_hash`（备份校验和），升级兼容已存在列。
- 旧 JSON → SQLite 首次迁移在 `migration_history` 记录：
  `legacy_json_to_sqlite_v1`、`source_version`、`target_version = '3'`、`payload_hash`。
- 所有迁移 SQL 在事务内执行；旧 JSON、`.bak`、每日快照均保留作回退源，不删除。

## 4. 写入与备份一致性

- 每次写入计算业务指纹（排除 `syncMeta.updatedAt`），仅在业务数据变化时自动生成
  `auto-*` 快照，最多保留 7 份。
- 主 payload 以 AES-256-GCM 密文存 `app_state.payload`，并保存 `payload_hash`。
- 读取快照/本地备份时校验 `payload_hash`（历史无 hash 快照保持兼容）。
- 加解密、JSON 解析、哈希计算、压缩/解码均在后台 isolate（`core/isolate`）执行，
  失败/超时不会回退主线程解析大数据。
