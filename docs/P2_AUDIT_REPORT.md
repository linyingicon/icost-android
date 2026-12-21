# 有数（YouShu）P2 全面审计报告

> **最终状态（2026-12-20，v1.5.21+194）**：本报告为 2026-12-19 静态审计基线（当时环境无 Flutter 工具链）。后续已在 Flutter 3.50.2 环境完成全部 P2 剩余任务开发与验证：`flutter analyze` 0 error / 0 warning，全量 1493 项测试通过，Release APK 1.5.21+194 构建及签名校验通过。各项任务的最终完成记录见 `P2_FIX_LOG.md`（至第十三轮 #96）、`P2_REMAINING_TASKS.md`（全部完成）与 `P2_TEST_REPORT.md`。

- 审计对象：`youshu_app` v1.5.19+192（Flutter，lib 246 个 dart 文件 / 约 76,730 行）
- 审计方式：源码静态审计（逐模块通读 + 交叉验证），对照 `test/` 267 个测试文件与 `docs/audit/` 历史结论
- 审计日期：2026-12-19
- 环境限制：当前容器 **无 Flutter / Dart 工具链**（`flutter`、`dart` 均不存在），且 `android/gradle/wrapper/gradle-wrapper.properties` 指向 Windows 本地路径（`file:///C:/Users/...`），**本轮无法执行 `flutter analyze` / `flutter test` / Release APK 构建**。报告中所有测试结论均为「测试代码是否存在」的静态判断，不代表已运行通过。

状态定义：`IMPLEMENTED` 已实现 / `PARTIAL` 部分实现 / `MISSING` 未实现 / `NEEDS_TEST` 代码存在但缺测试证据。

---

## 1. 已有功能（按模块）

| 模块 | 已实现（IMPLEMENTED） | 部分实现（PARTIAL） |
|---|---|---|
| 1 记账管理 | 快速记账、支出/收入/转账、批量删除（非事务）、智能分类推荐、账户筛选、备注搜索、定期记账、标签、详细备注 | 金额搜索（子串误命中）、日期搜索（仅单人单日）、分类筛选（不含子分类）、详细备注（40 字/无限两套）、批量删除（无事务、失败仍提示成功） |
| 2 账户管理 | 多账户、现金/银行卡/支付宝/微信/储蓄/信用、账户间转账、余额校准（生成调整单）、收入/支出统计、账户流水、账户隐藏 | 启用/停用（归档入口单一）、余额校准（存在免留痕的直改路径） |
| 3 资产管理 | 资产总览、总资产/总负债/净资产、投资资产、资产价值调整、分类占比图 | 现金/银行存款（仅靠 typeName 文本）、房贷/车贷（仅 credit 子类）、资产历史（仅每日净资产快照）、净资产趋势（两套数据源） |
| 4 预算管理 | 月度总预算、分类预算、已用/剩余/百分比、超支提醒 | 多级预算（子类不可设）、预警阈值（固定 80%/100%）、预算结转（未实现）、历史预算/执行趋势/调整记录（未实现） |
| 5 财务报表 | 本周/本月/本年收支、月度/年度报表、收支趋势、同比、环比、结余、储蓄率、自定义时间范围、柱状/折线/饼图 | 今日收支（无「日」维度）、分类/账户统计（仅 Top6 且百分比按 Top6 归一）、自定义账户/分类范围（无） |
| 6 信用卡管理 | 添加信用卡、多卡管理、额度/已用/可用、账单日、还款日、本期账单、多卡负债汇总、消费流水 | 历史账单（仅当期 + 另一套账期算法）、还款提醒（仅页内文案）、还款记录（**实际为空**） |
| 7 分期管理 | 创建计划/总额/期数、自动生成还款计划、每期本金/利息、已还统计、剩余本金、提前还款 | 每期手续费（硬编码 0）、每期提醒（无通知）、提前结清（利息口径与文案矛盾）、历史记录（归档后无入口） |
| 8 股票投资 | 持仓/代码/名称/数量、平均成本、未实现盈亏、行情失败降级（不伪造行情） | 买入/卖出记录（不生成流水）、投资资产汇总（仅单账户）、已实现盈亏（未实现）、分红（未实现）、历史持仓（清仓即删） |
| 9 自动化 | 关键词匹配、定期记账、自动预算提醒 | 自动分类规则（无规则表）、定期财务汇总、规则优先级（隐式）、规则启用停用（无 UI）、自动标签/自定义规则/执行日志（未实现） |
| 10 云同步 | 多设备同步（整包新胜旧）、自动同步（45s 防抖）、手动同步、冲突检测 | 同步状态（仅字符串）、安全合并（仅 JSON 导入合并）、同步日志（内存 50 条无消费）、失败重试（无退避）、冲突处理/进度展示（未实现） |
| 11 备份恢复 | 手动备份、定时备份、多版本备份（本地 7 / 云 3 / WebDAV 3 槽）、完整性校验、加密备份、备份列表、选择历史备份 | 恢复前预览（仅条数）、恢复后核对（仅 toast）、选择性恢复（未实现）、恢复入口校验（主要入口绕过 RestoreService） |
| 12 数据中心 | CSV 导出（BOM+CRLF）、JSON 导出/导入、CSV 导入、导入预览 | 格式检查（日期失败落今天）、重复检测（批内不去重）、结果统计（仅计数）、错误报告（静默跳过）、Excel 导入导出（未实现）、导入撤销（仅确认弹窗） |

---

## 2. 缺失功能（MISSING）

| 模块 | 缺失功能 | 位置证据 |
|---|---|---|
| 1 记账 | 批量编辑、账单图片附件入口、删除/修改撤销 | `bills_page.dart:559-594`（仅全选/删除）、`record_detail_main.dart:937-941`（仅展示 photo）、`bills_page.dart:633-643`（仅二次确认） |
| 2 账户 | 账户排序 | `account_picker.dart:31-53` 固定排序 |
| 3 资产 | 房产/车辆/其他固定资产分类、房贷/车贷独立负债、逐资产估值历史 | `account_pickers.dart:64,72`、`models.dart:175,246` |
| 4 预算 | 预算结转、历史预算查询、执行趋势、调整记录 | `models.dart:508-516` 仅 `enabled/monthly`；`budget_page.dart:43` 固定当月 |
| 5 报表 | 今日收支、自定义账户/分类范围 | `charts_page.dart:234` 无「日」；`charts_page.dart:30-34` 无账户/分类筛选 |
| 6 信用卡 | 还款记录落库与展示 | `store_accounts.dart:221-232` 依赖 `extra['repayment']`，`quick_repay.dart:117-127` 未写 |
| 7 分期 | 每期手续费、每期提醒 | `automation.dart:526` `'fee': 0.0` |
| 8 股票 | 已实现盈亏、分红、历史持仓、交易流水 | `stock_page.dart:220-241` 只改 shares/cost/cash |
| 9 自动化 | 自动标签、自定义规则、执行日志、优先级字段、启停 UI | `store_categories.dart:239` 词表 const |
| 10 同步 | 冲突处理 UI（保留哪侧）、同步进度 | `sync_engine.dart:294-296` 仅跳过；`sync_page.dart:141` 仅「处理中…」 |
| 11 备份 | 选择性恢复 | `backup_controller.dart:94` 一律整包 `replaceState` |
| 12 数据中心 | Excel 导入导出、导入错误报告、导入撤销/回滚 | 无 xlsx 依赖；`csv_import.dart:358` 静默跳过 |

---

## 3. 存在的问题（按严重度）

### 3.1 高危（数据安全 / 资金正确性）

| # | 问题 | 证据 |
|---|---|---|
| H1 | **保存队列自锁**：保存期间的新修改可能永久不落盘（`_flushFuture` 未清空时 `_flushSave` 直接复用旧任务，`_saveScheduled` 保持 true 后 `commit()` 全部提前返回） | `app_controller.dart:625-644,662-710` |
| H2 | **冷启动锁屏可绕过**：`_lockComputed` 只算一次，看门狗/「跳过加载」的兜底空状态（`passwordOn=false`）会把锁屏永久固定为关；`?screen=` 参数在正式构建也直接跳过锁屏 | `app.dart:311-330`、`app_controller.dart:832-862` |
| H3 | **密钥文件异常会被新密钥覆盖**：读取异常/空文件直接 `generateKey()` 并覆盖原文件，已有数据可能永久不可解密 | `key_manager_io.dart:38-62,70-113` |
| H4 | **SQLite 启动 8 秒超时与底层 20/30 秒冲突**：超时后静默回退旧 JSON 且 `_active=_json`，无只读保护；旧 JSON mtime 更新后 SQLite 新数据永不读取 | `database_manager.dart:894-903,906-942` |
| H5 | **后台启动迁移覆盖迁移窗口内的用户修改**：只用 `identical(_state, st)` 判定，就地修改不改变实例身份 | `app_controller.dart:476-511` |
| H6 | **只读保护态 `resetAll` 不解除只读**；`wipe` 只清当前 active 存储，另一套旧库会在下次启动复活 | `app_controller.dart:989-1001`、`database_manager.dart:989-999` |
| H7 | **WebDAV 局域网白名单可被域名前缀绕过**（`10.`/`192.168.`/`172.x` 前缀匹配），可明文发送 Basic 凭据 | `webdav.dart:47-75` |
| H8 | **主要导入/恢复入口绕过 `RestoreService` 校验**（不检查 `modelSchemaVersion` 与顶层结构），且未在恢复前生成快照；文案却称「覆盖前已有 .bak」 | `backup_service.dart:33-41,198-205`、`backup_password.dart:58-77`、`sync_page.dart:184-209`、`cloud_sync_tab.dart:117-132`、`data_center_page.dart:271-293` |
| H9 | **批量删除/批量操作无事务**，`deleteRecord` 在封账账本返回 false 被忽略，界面仍提示「已删除 N 笔」 | `bills_page.dart:616-654` |
| H10 | **删除账户先删后校验且忽略返回值**：封账账单删不掉但账户已移除 → 孤儿账单、余额已变 | `store_accounts.dart:165-190` |
| H11 | 分批到账后编辑/删除/取消待到账按单一账户回退余额（忽略 `arrivalBatches`） | `store_records.dart:278-335`、`store_arrival.dart:141-247` |
| H12 | 多次部分退款累计满额后编辑原单，所有关联退款收入被改成全额（凭空多入账） | `store_records.dart:932-964` |
| H13 | 分期退款无上限、部分退款不回写期次 → 可反复超额退款 | `automation.dart:1103-1165` |
| H14 | 详情页局部编辑转账丢 `toCurrency/toAmount/toAmountManual`，到账金额被默认汇率重算 | `record_detail_main.dart:439-465` |
| H15 | 多币种信用卡「快速还款」未传 `toCurrency`，款项可能入错币种子账户 | `quick_repay.dart:111-127`、`editor_page.dart:205-220` |
| H16 | 应收/应付结算用本位币余额与原币金额比较，外币账户无法结清或超额结算 | `store_arrival.dart:594-611` |
| H17 | 封账只读被直接改 `raw['ledger']` 绕过；`addRecord` 无封账兜底 | `record_detail_main.dart:1365-1403`、`store_records.dart:12-123` |
| H18 | 缓存失败的 `_keyFuture` 不重置，Keystore 瞬时失败后本次会话重试永远失败 | `database_manager.dart:161-167,290-294` |
| H19 | 头像路径直接删除任意文件（导入备份可构造 `profile.avatarPath` 指向数据库/密钥） | `avatar_io.dart:34-40` |
| H20 | 更新包响应体流无超时/无上限；补丁 `sha256` 缺失不回退清单摘要；`bspatch` 未限制 `newSize` | `app_update_client_io.dart:109-131,211-235`、`bspatch.dart:32-46` |

### 3.2 中危（统计口径 / 状态一致性）

| # | 问题 | 证据 |
|---|---|---|
| M1 | 自动同步把「远端无法解密」当作「远端不更新」→ 覆盖云端可用备份 | `sync_engine.dart:284-306,389-401` |
| M2 | 自动同步不更新 `lastAt`，冲突检测失效或误判 | `sync_engine.dart:151-164,366-418` |
| M3 | 手动恢复丢失 WebDAV/CloudBase 凭据，自动同步静默停止 | `store_settings.dart:63-83`、`sync_page.dart:194-208` |
| M4 | 合并导入白名单缺 `benefits`/`benefitSales`，且 `newRecords` 浅拷贝会在确认前污染当前状态 | `backup_service.dart:214-322` |
| M5 | 新建账户丢 `deposit`/`fpsId`/`rcSourceAccountIds` | `store_accounts.dart:33-74` |
| M6 | 分类写操作误用 `category()` 兜底（无效 id 改坏第一个分类） | `store.dart:339-345`、`store_categories.dart:28-54` |
| M7 | 账本改名/删除不迁移 `accounts[*].ledger` → 账户变成全账本可见 | `store_ledgers.dart:19-66` |
| M8 | DB 恢复路径清空快照缓存导致 SQLite 快照不可达；空库被误判「读取超时损坏」；`SQLite 数据结构无效` 未纳入只读判定 | `database_manager.dart:345-351,408-426,922-935`、`app_controller.dart:411-417` |
| M9 | Web 存储无 `_healthy` 保护，回退 `.bak` 后会把损坏主文件覆盖唯一好备份 | `json_storage_web.dart:41-104` |
| M10 | CSV 导入页面表头识别与解析器不一致（页面取首行，解析器扫前 12 行） | `csv_import_page.dart:47-81`、`csv_import.dart:317-345` |
| M11 | CSV 导入无事务、批内不去重、无错误报告 | `csv_import_page.dart:96-136`、`csv_import.dart:296-376` |
| M12 | AA 回款删除按转账币种金额回退参与人已收（跨币种错误） | `store_aa.dart:386-400` |
| M13 | 代充确认退款覆盖 `selfPay`（预存小于自付时少记成本） | `store_benefits.dart:641-649` |
| M14 | `monthTotalsAvg` 未处理退款冲抵/未到账，健康分与账单统计不一致 | `store_records.dart:1036-1064`、`store_analytics.dart:147-166` |
| M15 | 跨境多笔回程重复匹配同一笔去程，盈亏失真 | `store_xborder.dart:90-126` |
| M16 | 撤销退款/报销未删随单手续费/优惠；`cancelRefund`/删除退款收入/`setClaim` 回退清理不完整 | `store_arrival.dart:303-452,575-589`、`store_records.dart:536-556` |
| M17 | 净资产趋势（`netTrend` 反推）与资产页净资产不一致 | `store.dart:1273-1296` vs `store.dart:479-506` |
| M18 | 分类/账户占比截断 Top6 后仍用截断和做分母，Top6 外支出消失、百分比被放大 | `charts_page.dart:182,185,1042,1059` |
| M19 | 统计页硬编码周一起，不读 `weekStart` 设置 | `charts_page.dart:54-55`、`models.dart:472` |
| M20 | 预算单值 `monthly`，改预算会改写全部历史月份 | `models.dart:508-516`、`budget_page.dart:43` |
| M21 | 信用卡还款记录恒为空（`quick_repay` 未写 `extra.repayment`） | `store_accounts.dart:221-232` |
| M22 | 股票买入/卖出只改持仓不生成流水，已实现盈亏不落库，清仓即丢失 | `stock_page.dart:220-241` |
| M23 | 提前结清 `bill` 模式把剩余全部利息一次性计费，与「仅还剩余本金」文案矛盾 | `automation.dart:1019-1039` |
| M24 | 归档分期无任何入口可查看 | `recurring_page.dart:71` |

### 3.3 低危

日志脱敏漏 `Authorization: Basic` 与带空格密码（`log_config.dart:22-28`）；生命周期仅 `paused/detached` 记录后台时间（`app_lifecycle_manager.dart:24-53`）；信用卡编辑表单欠款回填负数（`account_form.dart:93-138`）；`ensureTag` 不创建标签（`store_tags.dart:4-9`）；通知时区按当前 UTC 偏移匹配，跨夏令时漂移（`notifications_io.dart:42-52`）；券包编号迁移就地改 id 不失效索引（`models.dart:536-603`、`store_migration.dart:148-168`）。

---

## 4. 数据库影响

- 现有结构：`app_state`（单行整包 AES-GCM 密文）、`backup_snapshots`、`migration_history`，`kStateStoreSchemaVersion = 4`，`kModelSchemaVersion = 2`。
- **业务数据全部是 `app_state.payload` 内的 JSON**，新增业务字段不需要改 SQL 表，只需在 `store_migration.syncRulesToCurrent` 里做幂等默认值规范化，并按需递增 `kModelSchemaVersion`（模型版本）。
- 仅当需要**可查询的独立日志**（自动化执行日志 `automation_runs`、同步日志 `sync_logs`）时才需要新增 SQL 表，并必须提供 `v4 → v5` 向前兼容迁移（`database_manager.dart` 的 `onUpgradeDb` + `_createSchema` 同步）。
- 预算历史建议放在 payload 内：`budget.monthlyByMonth{yyyy-MM: amount}`、`budget.carryover`、`budget.alertPct`；旧 `budget.monthly` 必须回填为当月值，避免改写历史。
- 资产分类建议放在 payload 内：`accounts[].assetKind`（cash/deposit/invest/property/vehicle/other/loan），旧账户按 `type` 推导默认值。
- 撤销机制**不需要改数据库**：用内存快照栈即可；恢复/导入前的安全快照复用现有 `snapshot()`。
- 结论：P2 的绝大部分改动是 **payload 字段级增量 + 幂等迁移**，不触碰 SQLCipher 结构与加密流程。

---

## 5. 需要新增的文件

| 文件 | 用途 | 所属批次 |
|---|---|---|
| `lib/features/records/application/record_undo_service.dart` | 删除/修改撤销栈（内存快照 + 还原） | 1 |
| `lib/features/records/presentation/widgets/record_photo_field.dart` | 账单图片附件选择/预览 | 1 |
| `lib/features/records/application/batch_edit_sheet.dart` | 多选批量编辑（分类/账户/账本/标签/排除统计） | 1 |
| `lib/features/assets/domain/entities/fixed_asset.dart` | 固定资产/负债 kind 与估值历史 | 2 |
| `lib/features/budgets/domain/entities/budget_period.dart` | 预算周期、结转、阈值 | 2 |
| `lib/features/analytics/domain/usecases/report_period.dart` | 统一期间（日/周/月/年/自定义）与同比环比、账户/分类范围 | 2 |
| `lib/features/installments/domain/installment_rules.dart` | 退款上限、结清口径、尾期误差纯函数 | 3 |
| `lib/features/investments/domain/stock_trade.dart` | 成交记录 + 已实现盈亏 + 平均成本 | 3/6 |
| `lib/core/backup/restore_guard.dart` | 恢复统一入口（校验 + 自动快照 + 事务式替换） | 4 |
| `lib/features/import_export/domain/usecases/import_session.dart` | 导入会话（预校验、批内去重、回滚、错误报告） | 4 |
| `lib/features/import_export/data/excel_io.dart` | Excel（xlsx）导入导出适配 | 4 |
| `lib/features/automation/domain/entities/automation_rule.dart` | 规则表实体（priority/enabled/条件/动作） | 5 |
| `lib/features/automation/presentation/pages/rule_editor_page.dart` | 规则编辑 UI | 5 |
| `lib/core/sync/sync_conflict_page.dart` | 冲突处理（保留本机/云端/合并）UI | 5 |

---

## 6. 需要修改的文件（按批次）

**批次 1 记账 / 账户**
- `lib/app/app_controller.dart`（H1 H5 H6）
- `lib/app/app.dart`（H2）
- `lib/features/records/presentation/pages/bills_page.dart`（批量编辑/删除事务、失败统计、搜索传月、分类含子类、撤销入口）
- `lib/features/records/presentation/pages/record_detail_main.dart`（H14/H17、图片附件、撤销）
- `lib/data/datasources/store_records.dart`（H11 H12、addRecord 封账）
- `lib/data/datasources/store_accounts.dart`（H10、M5、余额调整留痕）
- `lib/data/datasources/store_categories.dart`（M6、子分类筛选辅助）
- `lib/data/datasources/store_ledgers.dart`（M7）

**批次 2 资产 / 预算 / 报表**
- `lib/data/datasources/store.dart`（净资产/趋势一致、按 kind 分组、预算历史）
- `lib/data/datasources/store_analytics.dart`（健康分统一口径）
- `lib/features/analytics/presentation/pages/charts_page.dart`（今日维度、Top6 其他聚合、weekStart、账户/分类范围）
- `lib/features/budgets/presentation/pages/budget_page.dart`（历史、结转、阈值）
- `lib/features/assets/presentation/pages/assets_page.dart`（分项统计、估值历史）
- `lib/app/app_controller_checks.dart`（预算阈值可配）
- `lib/data/models/models.dart`（budget/account 新字段）
- `lib/data/migrations/schema.dart` + `boot_migration.dart`（模型版本迁移）

**批次 3 信用卡 / 分期**
- `lib/data/datasources/store_accounts.dart`（还款记录 M21）
- `lib/features/credit_cards/presentation/widgets/quick_repay.dart`（H15、repayment 标记）
- `lib/features/records/presentation/pages/editor_page.dart`（preset `toCurrency`）
- `lib/features/automation/domain/usecases/automation.dart`（H13、M23）
- `lib/features/installments/presentation/pages/*`（手续费字段、退款/结清校验）

**批次 4 备份 / 数据中心**
- `lib/core/backup/backup_service.dart`（M4、统一校验）
- `lib/features/backup_sync/presentation/pages/{sync_page,cloud_sync_tab,cloud_login_page}.dart`（H8、M3）
- `lib/features/import_export/presentation/pages/{data_center_page,csv_import_page}.dart`（H8、M10、M11）
- `lib/features/import_export/domain/usecases/csv_import.dart`（表头统一、批内去重、错误报告）
- `lib/core/database/database_manager.dart`（H4 H6 H18 M8）
- `lib/core/storage/json_storage_web.dart`（M9）

**批次 5 自动化 / 同步 / 安全**
- `lib/core/sync/sync_engine.dart`（M1 M2、冲突三态）
- `lib/core/security/key_manager_io.dart`（H3）
- `lib/data/datasources/webdav.dart`（H7）
- `lib/data/datasources/avatar_io.dart`（H19）
- `lib/data/datasources/{store_aa,store_benefits,store_xborder}.dart`（M12 M13 M15）
- `lib/core/utils/bspatch.dart`、`lib/data/datasources/app_update_client_io.dart`（H20）
- `lib/core/logging/log_config.dart`、`lib/app/lifecycle/app_lifecycle_manager.dart`（低危）

**批次 6 股票**
- `lib/features/investments/presentation/pages/stock_page.dart`（M22）
- `lib/features/investments/data/stock.dart`（成交流水、已实现盈亏）

---

## 7. 测试方案

| 批次 | 新增测试文件 | 关键用例 |
|---|---|---|
| 1 | `test/unit/features/records/batch_delete_atomic_test.dart`、`record_undo_test.dart`、`search_scope_test.dart`、`category_filter_children_test.dart`；`test/unit/features/accounts/delete_with_records_safe_test.dart`、`account_create_fields_test.dart` | 批量中途失败回滚；删除后撤销还原余额；搜索带 month 不串月；父分类筛选含子类；删除账户遇封账不产生孤儿；新建账户保留 deposit/fpsId/rcSourceAccountIds |
| 2 | `test/unit/features/assets/net_trend_consistency_test.dart`、`budget_history_test.dart`、`budget_carryover_test.dart`；`test/unit/features/analytics/chart_slices_test.dart`、`week_start_stats_test.dart` | 净资产趋势末值 = 资产页净资产；改预算不改历史；结转跨月；Top6 外聚合为「其他」且占比和为 100%；weekStart=0 起止正确 |
| 3 | `test/unit/features/installments/refund_cap_test.dart`、`settle_interest_test.dart`；`test/unit/features/credit_cards/repayment_record_test.dart` | 退款 > 剩余本金被拒；部分退款递减期次金额；结清金额 = 剩余本金；快速还款生成 repayment 标记且币种正确 |
| 4 | `test/integration/backup/restore_guard_matrix_test.dart`、`test/unit/features/import_export/import_rollback_test.dart`、`csv_dedupe_test.dart` | 高版本/缺 records 经 WebDAV/云/粘贴三路径均拒绝且现场不变；导入第 3 条抛错后无前 2 条；批内重复被标记；BOM/CRLF/中文正确 |
| 5 | `test/integration/sync/remote_undecryptable_test.dart`、`auto_sync_lastat_test.dart`；`test/security/webdav_lan_spoof_test.dart`、`key_file_corrupt_test.dart` | 远端密文无法解密时不上传覆盖；自动同步更新 lastAt；`10.evil.com` 不走 HTTP；密钥文件损坏不生成新密钥 |
| 6 | `test/unit/features/investments/stock_trade_test.dart` | 加仓加权成本、减仓成本不变、清仓保留已实现盈亏、行情失败价格不变 |

运行方式（需有 Flutter 环境）：
```bash
flutter analyze
flutter test --reporter expanded
flutter build apk --release
```

---

## 8. 推荐开发顺序

1. **批次 0（前置，优先于一切）**：修复高危 H1–H6、H18 与 M8（保存/锁屏/密钥/启动回退/只读/DB 缓存）。理由：这些是所有 P2 功能的数据安全底座，且上一轮 P0/P1 修复被中断，代码中仍是原状。
2. **批次 1（记账 + 账户）**：批量编辑/删除事务化、撤销机制、搜索分页与月份、分类含子类、删除账户加固、新建账户字段、余额调整留痕、图片附件。
3. **批次 2（资产 + 预算 + 报表）**：报表期间统一、净资产趋势一致、Top6 聚合、weekStart、预算历史/结转/阈值、资产 kind 与估值历史。
4. **批次 3（信用卡 + 分期）**：还款记录、分期手续费、退款上限与期次回写、结清口径。
5. **批次 4（备份 + 数据中心）**：恢复统一入口与快照、CSV 事务/去重/错误报告、导入回滚、Excel 适配。
6. **批次 5（自动化 + 云同步 + 安全）**：规则表/优先级/日志、同步三态与冲突 UI、WebDAV/头像/更新包/密钥加固。
7. **批次 6（股票）**：成交流水、已实现盈亏、分红、历史持仓。

每批完成后：静态检查 → 补测试 → 更新文档 → 保留阶段备份。**本报告之后立即按此顺序开始实际改码，不停留在报告阶段。**
