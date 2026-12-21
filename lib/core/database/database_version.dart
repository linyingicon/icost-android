/// SQLite 容器版本常量（P0-03 / 目录重构）。
library;

/// 主 payload 表 `app_state.schema_version` 与 sqflite `version` 当前值。
const int kStateStoreSchemaVersion = 4;

/// 旧 JSON → SQLite 首次迁移记录在 `migration_history` 中的名称。
const String kLegacySqliteMigrationName = 'legacy_json_to_sqlite_v1';
