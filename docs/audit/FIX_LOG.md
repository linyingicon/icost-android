# 有数 App 问题修复记录（第三部分）

版本：v1.5.20+193（含 v1.5.16+189 审计遗留修复与 v1.5.17/18/19/20 功能修复）

| # | 严重度 | 问题 | 位置 | 修复 | 验证 |
|---|---|---|---|---|---|
| 1 | 高 | 大型 JSON 编码/AES 加密在后台 isolate 失败或超时后回退主线程执行，违反隔离原则并会冻结 UI | `lib/core/database/database_manager.dart::_encodeInBackground`、`lib/core/storage/json_storage_io.dart::_sealInBackground` | 删除主线程回退分支；isolate 失败/超时直接抛出错误，原磁盘密文与内存数据均不覆盖 | `sqlite_store_audit_test.dart`；全量回归 |
| 2 | 高（性能/可靠性） | 100k 条账本保存/读取在 JIT 下约 24s，接近 30s 超时阈值 | `lib/core/security/encryption_service.dart` | AES-256-GCM 前增加 gzip 压缩；读取按魔数兼容历史未压缩 YSC1 与旧明文 JSON | 基准：100k 保存 24.4s→1.47s、读取 23.8s→1.41s；`security_audit_test.dart` |
| 3 | 中 | `AppLogger` 输出 `developer.log` 时原始 `error` 对象未脱敏 | `lib/core/logging/app_logger.dart` | 统一传递脱敏后的 `safeError` | `security_audit_test.dart` |
| 4 | 中 | Android 默认允许系统自动备份，可能同时备份密文数据与明文密钥文件 | `android/app/src/main/AndroidManifest.xml` | `android:allowBackup="false"`、`android:fullBackupContent="false"` | Release 构建成功；设备行为 NOT_VERIFIED |
| 5 | 中 | 后台启动迁移未写 `modelSchemaVersion` | `lib/data/migrations/boot_migration.dart` | 在 `_migrateState` 调用 `ModelSchemaUpgrader.ensure(st)` | `migration_audit_test.dart` 断言 `modelSchemaVersion=2` |
| 6 | 低（测试能力） | 无真实 SQLite 引擎的单测覆盖 | `pubspec.yaml`、`test/integration/database/` | 新增 dev 依赖 `sqflite_common_ffi`，真实 SQLite 执行升级/迁移/篡改测试 | 7→8 项 SQLite 测试通过 |
| 7 | 高 | 数据库密钥为明文文件，未使用 Android Keystore 封装 | `lib/core/security/key_manager_io.dart`、`secure_key_wrapper.dart`、`MainActivity.kt` | AndroidKeyStore 不可导出 AES-256-GCM 密钥封装数据密钥（`YSK2:`）；旧明文密钥自动升级；解封失败保留原文件；无 Keystore 环境兼容明文 | `keystore_key_wrap_test.dart` 5 项通过；真机 NOT_VERIFIED |
| 8 | 高 | SQLite 页面与表结构明文（仅 payload 加密） | `pubspec.yaml`、`lib/core/database/database_manager.dart`、`sqlite_encryption_migration.dart` | 引入 `sqflite_sqlcipher`；主密钥派生页面密钥；旧明文库原位迁移到加密库并保留 `.plain-legacy-*`；失败降级明文不删库 | `sqlcipher_migration_test.dart` 4 项通过；真机 NOT_VERIFIED |
| 9 | 中 | WebDAV 允许 HTTP + Basic 明文传输凭据/备份 | `lib/data/datasources/webdav.dart`、`sync_engine.dart`、`sync_page.dart` | `securityError` 强制 HTTPS（仅本机/局域网放行 HTTP）；配置层与方法层双拦截零请求；自动/手动同步同样校验 | `webdav_https_test.dart` 2 项通过 |
| 10 | 中 | 导出 JSON / 云端备份为明文 | `lib/core/backup/backup_cipher.dart`、`backup_service.dart`、`backup_controller.dart`、`backup_password.dart` | 新增 `YSBK1:` 密码加密备份（PBKDF2-SHA256 60000 + gzip + AES-GCM）；设置备份密码后导出/上传自动加密；导入/云恢复自动尝试或弹窗输入；旧明文兼容；导出清凭据 | `encrypted_backup_test.dart` 6 项通过 |
| 11 | 中（性能） | `store.index` 每次访问做 O(n) 快照校验（100k 20 次约 342ms） | `lib/data/datasources/store.dart`、`record_index.dart` 及各 store 写路径 | 改 O(1) 快路径 + `markRecordsChanged()` 显式版本失效；补齐记录/到账/AA/RC/账本/分类/迁移/详情页写路径 | `record_index_cache_test.dart` 7 项；基准 20 次 342ms→0ms |
| 12 | 中（内存） | `SqliteStateStore._payload` 常驻整份明文 JSON | `database_manager.dart` | 移除 `_payload`，改布尔 `_hasPayload`；启动/恢复不再保留明文副本 | 100k 读取峰值 RSS 451MB→443MB；全量回归 |
| 13 | 中（结构） | 7 张预留投影表永不写入（死结构 + 潜在 `raw_json` 明文副本） | `database_version.dart`、`database_manager.dart` | schema v4 迁移移除投影表；新建库不再创建；wipe 清理列表同步更新 | `sqlite_store_audit_test.dart` v1→v4 / v3→v4 用例通过 |
| 14 | 中（性能/交互） | 账单页整月全量构建，无分页 | `bills_page.dart` | 列表增量分页（每页 200 笔 + 加载更多；切月/搜索/清筛选重置） | `bills_pagination_test.dart` 通过 |

| 16 | 中（功能） | 反向同类误判：双区银行的内地实体（汇丰/花旗/渣打/星展/东亚/恒生银行(中国)）名称含香港关键词，被误判为香港卡 | `lib/data/datasources/store_helpers.dart`、`store_xborder.dart`（`regionByName`） | 新增 `_cnSubsidiaryPattern`（大小写不敏感）在香港关键词之前判定内地实体；补全银行预设对齐守卫测试，60+ 预设全部与识别模式核对 | `hk_card_region_repay_test.dart` 9 项通过；全量 1439 用例通过 |
| 15 | 中（功能） | 「建行亚洲」等名称含内地关键词的香港银行被误判为内地卡，港币账单还款时选不了香港储蓄卡的港币账户 | `lib/data/datasources/store_helpers.dart`（`_hkNamePattern`） | 香港名称模式补齐建行亚洲/建设银行(亚洲)/建亚/CCB Asia、中信银行(国际)/信银国际、平安数字/平安壹账通；旧数据 region 误存 cn 时运行时按名称自愈，无需迁移 | `hk_card_region_repay_test.dart` 4 项通过；全量 1434 用例通过 |
| 17 | 中（功能） | 自用核销只能选已登记券包，无法像转卖一样使用「券包以外」的满减券 | `store_benefits.dart`、`benefit_repository.dart`、`benefit_controller.dart`、`benefit_selfuse.dart` | `recordBenefitSelfUse` 支持无券包 + 满减券（门槛/抵扣校验与转卖同口径、不占用券包/回本）；自用页新增「不关联券包（满减券）」选择、填写/清除与实时抵扣展示；流水记录满减券参数 | `benefit_selfuse_standalone_test.dart` 6 项通过；全量 1471 用例通过 |

## 其余已知限制 / 未真机验证

- 真机稳定性、低内存/OOM、各 Android 版本、Android Keystore 原生运行时、SQLCipher 原生库、真机断电/WAL 恢复均 `NOT_VERIFIED`（无真机/模拟器）。
- 统计 SQL 聚合未采用：架构为「整包 AES-GCM 密文 + 内存索引」，已移除无收益的预留投影表；统计通过内存索引与缓存优化，不再保留半成品 SQL 层。
- 未设置「备份密码」时导出/云端备份仍为明文 JSON（已清本机凭据）以兼容旧流程；设置后自动加密。
- WebDAV 证书固定、应用内更新独立签名指纹/哈希强校验未实现；生物识别/锁屏流程未真机验证。
| 18 | 中（功能） | 信用卡无历史各期账单可查，历史期金额随删改流水漂移 | `store_credit_bills.dart`、`credit_manager_page.dart` | 逐期推导 + 持久化冻结已出账金额，新增历史账单弹层 | `bill_history_test.dart` 3 项通过 |
| 19 | 中（功能） | 信用卡还款日与分期每期到期无通知提醒 | `app_controller_checks.dart`、`notifications_io.dart`、`reminder_page.dart` | 启动每日一次检查并推送，通知页新增开关 | `credit_installment_reminder_test.dart` 7 项通过 |
| 20 | 中（功能） | 选择性恢复只能按日期，无法按账户/账本过滤；恢复前仅条数无逐条差异 | `backup_diff.dart`、`backup_controller.dart`、`backup_page.dart` | `BackupDiff.compare` 逐条 diff；恢复范围支持账户/账本维度与样本确认 | `backup_diff_range_test.dart` 3 项通过 |
| 21 | 中（功能） | 账单无法导入导出 Excel | `excel_io.dart`、`file_pick*.dart`、`MainActivity.kt`、`data_center_page.dart` | 手写最小 OOXML xlsx 读写 + Android 文件选择，复用 CSV 预览导入 | `excel_io_test.dart` 2 项通过 |
| 22 | 中（功能） | 无自动化规则引擎与执行日志 | `automation_rule.dart`、`store_automation.dart`、`rule_editor_page.dart` | 条件/动作规则表 + 优先级排序 + 落库前执行 + 最多 200 条执行日志 | `automation_rule_test.dart` 4 项通过 |
| 23 | 中（功能） | 同步冲突无用户决策 UI，失败后无退避重试与进度 | `sync_engine.dart`、`sync_conflict_page.dart`、`sync_page.dart` | 冲突三选一（本机/云端/合并）+ 横幅；阶段进度 + 30s/2m/10m 三次退避重试 | `sync_conflict_retry_test.dart` 4 项通过 |
| 24 | 低（功能） | 通知时区变化后已排每日/每月通知未按新时区重排 | `reminder_schedule.dart`、`notifications_io.dart`、`app.dart` | 保存偏移 + 回前台检测漂移并按已保存设置重排 | `credit_installment_reminder_test.dart` 配置/漂移 2 项通过 |
