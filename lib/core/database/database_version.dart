/// SQLite 容器版本常量（P0-03 / 目录重构）。
library;

/// 主 payload 表 `app_state.schema_version` 与 sqflite `version` 当前值。
///
/// 版本演进：
/// - v1/v2：初版加密 payload + 空投影表；
/// - v3：`backup_snapshots` 增加 `payload_hash` 校验列；
/// - v4：移除从未写入的 7 张空投影表（避免明文副副本）；
/// - v5（v1.5.22 财务中心）：**不改动任何旧表结构**，新增 `finance_index`
///   （各新增业务集合条数的派生索引，随主 payload 同一事务原子写入）与
///   `finance_meta`（财务中心 schema 元信息）。旧数据原样保留，迁移幂等。
const int kStateStoreSchemaVersion = 5;

/// 财务中心派生索引结构版本（写入 `finance_meta.finance_schema_version`）。
const String kFinanceIndexSchemaVersion = '1';

/// `finance_index` 集合名 → payload 顶层集合键。
/// 集合名采用与业务表设计一致的 snake_case，便于与开发文档 / 报告对应。
const Map<String, String> kFinanceIndexSources = {
  'financial_goals': 'savingPlans',
  'subscriptions': 'subscriptions',
  'subscription_records': 'subscriptionRecords',
  'debt_accounts': 'debtAccounts',
  'debt_repayment_plans': 'debtRepaymentPlans',
  'debt_repayment_records': 'debtRepaymentRecords',
  'transaction_attachments': 'transactionAttachments',
  'exchange_rates': 'exchangeRates',
  'household_members': 'householdMembers',
  'cashflow_forecasts': 'cashflowForecasts',
  'financial_reports': 'financialReports',
  'health_score_history': 'healthScoreHistory',
  'import_batches': 'importBatches',
};

/// 旧 JSON → SQLite 首次迁移记录在 `migration_history` 中的名称。
const String kLegacySqliteMigrationName = 'legacy_json_to_sqlite_v1';

/// 从待写入的 payload 统计财务中心各新增集合条数（纯 Map 遍历，不做业务解析；
/// 在后台 isolate 内执行，不阻塞主线程）。
Map<String, int> financeIndexFromData(Map<String, dynamic> data) {
  final out = <String, int>{};
  kFinanceIndexSources.forEach((collection, key) {
    final v = data[key];
    out[collection] = v is List ? v.length : 0;
  });
  return out;
}
