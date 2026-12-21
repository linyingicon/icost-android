# 有数（YouShu）P2 开发执行报告

> **最终状态（2026-12-20，v1.5.21+194）**：P2 全部功能已完成并在 Flutter 3.50.2 环境验证——`flutter analyze` 0 error / 0 warning，全量 1493 项测试通过，Release APK 构建成功（versionName 1.5.21 / versionCode 194，V2 签名 CN=iCost）。下方「环境限制」「静态修改」等章节为 2026-12-19 初次静态执行时的历史记录；后续十二、十三轮已补齐 Flutter 环境验证，新增功能详见 `P2_FIX_LOG.md` 第十二/十三轮与 `REFACTORING_LOG.md` 第 16/17 节，最新测试结果见 `P2_TEST_REPORT.md`。

- 项目：`/workspace/youshu`（`youshu_app` v1.5.19+192）
- 本轮日期：2026-12-19
- 执行方式：源码级修改（未运行构建/测试，原因见下）

## 0. 环境限制（必须明确）

| 项目 | 状态 | 说明 |
|---|---|---|
| Flutter / Dart 工具链 | **不可用** | 容器内 `flutter`、`dart` 均不存在（`command not found`） |
| `flutter analyze` | **未执行** | 无工具链 |
| `flutter test` | **未执行** | 无工具链；现有 267 个测试文件未被运行 |
| Release APK | **未构建** | 无 Flutter SDK；当前 Wrapper 实际配置为 `https\://services.gradle.org/distributions/gradle-9.5.0-all.zip`，尚未验证该版本与项目 Android 插件的构建兼容性 |
| 代码正确性证据 | 仅静态 | 已对全部改动文件做括号/结构平衡检查（与原文件对比无新增不平衡） |

因此本报告中的「已完成」= **代码已修改并落盘**，不代表已编译或测试通过。

## 1. 本轮实际完成的修改

### 1.1 数据安全底座（原 P0，前置）

| 编号 | 修改 | 文件 |
|---|---|---|
| F1 | 保存队列改为循环排空脏版本，移除 `_flushFuture` 自引用导致的永久不落盘；新增 `_scheduleFlush()` | `lib/app/app_controller.dart` |
| F2 | 锁屏判定改为「首次 + 兜底只读态→真实数据」时重算；`?screen=` 仅在 `kDebugMode` 放行 | `lib/app/app.dart` |
| F3 | 密钥文件「存在但读取失败/为空/格式非法」一律抛错保留原文件，不再生成新密钥覆盖（同步 + 异步两条路径） | `lib/core/security/key_manager_io.dart` |
| F4 | SQLite 启动超时由 8s 对齐到 90s；`preferSqlite` 时读失败按损坏保护，不再静默回退旧 JSON 并切走写路径；空库返回 `empty` 而非 `corrupt` | `lib/core/database/database_manager.dart` |
| F5 | 后台启动迁移记录 `_saveDirtyVersion`，迁移期间有写入则放弃回填 | `lib/app/app_controller.dart` |
| F6 | `resetAll` 解除只读并立即 `flush()`；`wipe/wipeAsync` 无条件清理 JSON + SQLite 两套存储 | `lib/app/app_controller.dart`、`lib/core/database/database_manager.dart` |
| F7 | 失败不缓存 `_keyFuture`，Keystore 瞬时失败后重试可用 | `lib/core/database/database_manager.dart` |
| F8 | 只读判定纳入「SQLite 数据结构无效」「本地数据库读取超时」 | `lib/app/app_controller.dart` |
| F9 | 主 payload 不可用时仍从 SQLite 查询快照元数据，快照不再在 UI 中不可达 | `lib/core/database/database_manager.dart` |
| F10 | WebDAV 局域网判定改为严格 IPv4 字面量解析，`10.attacker.com` 等公网域名不再被当作局域网放行 HTTP | `lib/data/datasources/webdav.dart` |
| F11 | 头像删除限制为应用文档目录下的固定文件，导入备份无法借此删除数据库/密钥 | `lib/data/datasources/avatar_io.dart` |

### 1.2 备份 / 导入统一校验

| 编号 | 修改 | 文件 |
|---|---|---|
| F12 | 新增统一入口 `RestoreGuard.decodeVerified / decodeVerifiedSync`：结构 + 模型版本校验 | `lib/core/backup/restore_guard.dart`（新增） |
| F13 | WebDAV / 云 / 剪贴板导入统一走 `RestoreGuard`，失败给出具体原因 | `lib/features/backup_sync/presentation/pages/backup_password.dart`、`sync_page.dart` |
| F14 | 同步路径 `decodeValidatedPayload` 增加模型版本校验 | `lib/data/repositories/backup_repository.dart` |
| F15 | `replaceState` 前自动生成快照（所有恢复/导入/合并路径共享） | `lib/app/app_controller.dart` |
| F16 | 合并导入补齐 `benefits` / `benefitSales`，并对本机记录深拷贝，避免确认前污染当前状态 | `lib/core/backup/backup_service.dart` |

### 1.3 余额与统计正确性

| 编号 | 修改 | 文件 |
|---|---|---|
| F17 | `_apply` 改为批次感知：分批到账按 `arrivalBatches` 逐批落到各自账户（收支与转账两侧） | `lib/data/datasources/store_records.dart` |
| F18 | 退款/报销关联收入同步改为「按已到账总额判定」+ 按比例分摊、末条吸收误差；类型变更清空到账残留字段 | `lib/data/datasources/store_records.dart` |
| F19 | 分期退款限制为 ≤ 剩余本金，部分退款冲减最早待还期次并留痕 | `lib/features/automation/domain/usecases/automation.dart` |
| F20 | 详情页局部编辑转账补齐 `toCurrency`（手动金额时才带 `toAmount`） | `lib/features/records/presentation/pages/record_detail_main.dart` |
| F21 | 信用卡快速还款预设补 `toCurrency`；编辑器支持读取预设到账币种 | `lib/features/credit_cards/presentation/widgets/quick_repay.dart`、`editor_page.dart` |
| F22 | 应收/应付结算改用账户币种余额比较 | `lib/data/datasources/store_arrival.dart` |
| F23 | AA 收款留痕账单币种金额，删除收款按账单币种回退 | `lib/data/datasources/store_aa.dart` |
| F24 | 代充确认退款以创建时自付反推可退金额，不再覆盖 `selfPay` | `lib/data/datasources/store_benefits.dart` |

### 1.4 封账只读与批量操作

| 编号 | 修改 | 文件 |
|---|---|---|
| F25 | 详情页切换账本：封账源/目标拦截、目标列表排除封账账本、关联流水同步换账本 | `lib/features/records/presentation/pages/record_detail_main.dart` |
| F26 | 到账类写入口（转账/收支到账、取消待到账、退款、取消退款、到账附加、应收结算）统一封账拦截 | `lib/data/datasources/store_arrival.dart` |
| F27 | 删除账户：先完成全部校验再删账单，逐条检查 `deleteRecord` 返回值，失败则中止并保留账户 | `lib/data/datasources/store_accounts.dart` |
| F28 | 批量删除统计成功/失败笔数，失败项保留选中并如实提示 | `lib/features/records/presentation/pages/bills_page.dart` |
| F29 | 搜索限定当前月份；分类筛选包含二级分类 | `lib/features/records/presentation/pages/bills_page.dart` |
| F30 | 新建账户补写 `deposit` / `fpsId` / `rcSourceAccountIds` | `lib/data/datasources/store_accounts.dart` |
| F31 | 分类写操作改用 `state.categoryById` 严格查找，无效 id 不再改坏第一个分类 | `lib/data/datasources/store_categories.dart` |
| F32 | 账本改名/删除同步迁移 `accounts[*].ledger` | `lib/data/datasources/store_ledgers.dart` |

### 1.5 同步与存储

| 编号 | 修改 | 文件 |
|---|---|---|
| F33 | 远端密文无法解密时标记 `lastRemoteUnreadable`，自动同步跳过上传，不再覆盖云端可用备份 | `lib/core/sync/sync_engine.dart` |
| F34 | 自动同步成功同时推进 `lastAt`，冲突检测不再失效/误判 | `lib/core/sync/sync_engine.dart` |
| F35 | Web 存储新增 `_healthy`：主文件损坏回退 `.bak` 后不再把损坏内容滚动进备份/快照 | `lib/core/storage/json_storage_web.dart` |
| F36 | CSV 表头识别抽为 `CsvBills.headerIndex` 供页面与解析器共用；批内重复同样标记 | `lib/features/import_export/domain/usecases/csv_import.dart`、`csv_import_page.dart` |

## 2. P2 十二模块进度

标记：PASS 代码已完成（未运行测试）/ PARTIAL 部分完成 / NOT_IMPLEMENTED 未开始。

| 模块 | 进度 | 已完成部分 | 未完成部分 |
|---|---|---|---|
| 1 记账 | PARTIAL | 转账双账户、转账不计收支、批量删除（含失败统计）、搜索按月与分类含子类、标签、备注 | 批量编辑、删除撤销、图片附件入口、搜索分页 |
| 2 账户 | PARTIAL | 多账户/转账/余额校准/收入支出统计/流水/隐藏、NEW 新建字段、删除安全 | 账户排序、余额调整全路径留痕 |
| 3 资产 | PARTIAL | 总览/净资产/占比图（原有） | 固定资产分类、房贷车贷独立、逐资产估值历史、趋势口径统一 |
| 4 预算 | PARTIAL | 月预算/分类预算/预警（原有） | 预算历史、结转、阈值配置、执行趋势、调整记录 |
| 5 报表 | PARTIAL | 周/月/年、同比环比、储蓄率、图表（原有） | 今日维度、自定义账户/分类范围、Top6 外「其他」聚合、weekStart 接入 |
| 6 信用卡 | PARTIAL | 额度/账单日/还款日/本期账单/负债汇总（原有）、还款币种修正 | 还款记录落库与展示、历史账单逐期、还款提醒接入 |
| 7 分期 | PARTIAL | 计划/期次/本金利息/提前还款（原有）、退款上限与期次回写 | 每期手续费、每期提醒、结清利息口径、归档入口 |
| 8 股票 | PARTIAL | 持仓/成本/未实现盈亏/行情降级（原有） | 成交流水、已实现盈亏、分红、历史持仓 |
| 9 自动化 | PARTIAL | 关键词/定期记账/预算提醒（原有） | 规则表/优先级/启停 UI/执行日志/自动标签 |
| 10 云同步 | PARTIAL | 双向同步/自动/手动/冲突检测（原有）、不可解密保护、lastAt | 冲突处理 UI、进度展示、退避重试、同步日志页 |
| 11 备份恢复 | PARTIAL | 手动/定时/多版本/校验/加密/列表（原有）、统一校验入口、恢复前快照 | 选择性恢复、恢复前差异预览、恢复后逐项核对 |
| 12 数据中心 | PARTIAL | CSV/JSON 导入导出/预览（原有）、表头统一、批内去重 | Excel 导入导出、导入错误报告、导入撤销/回滚 |

## 3. 架构变化

新增 `lib/core/backup/restore_guard.dart`，把「解析 + 结构校验 + 模型版本校验」收敛为唯一入口，UI 与 Repository 均不再直接调用 `Exporter.parseAsync` 做恢复。依赖方向：`features/presentation → core/backup`，未引入反向依赖。

## 4. 未做与风险

- 未运行任何测试，**不能宣称功能通过验证**。
- 未新增数据库表，未改 SQLCipher 结构与 AES-GCM 流程；模型版本 `kModelSchemaVersion` 未提升（本轮新字段均为可选、缺失有默认值）。
- 批次 2 起的多数新功能（预算历史、固定资产、Excel、规则表、股票流水）仍未实现，详见 `P2_REMAINING_TASKS.md`。

## 5. 追加批次（第二轮实际改动）

| 编号 | 内容 | 文件 |
|---|---|---|
| A1 | 账单页新增「批量编辑」：分类 / 账户 / 账本 / 追加标签 / 不计收支，逐笔走 `updateRecord` 以保证余额正确迁移；分类类型不匹配自动跳过 | `lib/features/records/presentation/pages/bills_page.dart`（新增 `_BatchEditSheet`） |
| A2 | 删除撤销：单笔与批量删除后弹 SnackBar，6 秒内可撤销；撤销把原始 raw 放回并恢复余额影响 | `bills_page.dart`、`lib/data/datasources/store_records.dart`（`restoreDeletedRecord`） |
| A3 | 统计页「本周」改读设置里的每周起始日（0=周日 / 1=周一） | `lib/features/analytics/presentation/pages/charts_page.dart` |
| A4 | 日志脱敏补 `Authorization: Basic/Digest` 与「引号包裹且含空格」的敏感值 | `lib/core/logging/log_config.dart` |
| A5 | 券包编号迁移后强制索引失效，新编号可正常查询 | `lib/data/datasources/store_migration.dart` |
| A6 | 撤销退款 / 报销到账时一并删除随单手续费与优惠从账单 | `lib/data/datasources/store_arrival.dart` |

对应模块进度更新：模块 1（记账）批量编辑与撤销从 MISSING → **已完成（未验证）**；模块 5（报表）周起始日口径修正。

## 6. 第三轮追加：账单图片附件（B3）

| 编号 | 内容 | 文件 |
|---|---|---|
| A7 | 凭证照片服务（条件导入）：移动端选图压缩落 `documents/bill_photos/`，Web 转 data URL；删除仅限该目录内路径 | 新增 `lib/data/datasources/record_photo_io.dart` / `record_photo_web.dart` / `record_photo.dart` |
| A8 | 凭证照片渲染组件（条件导入）：data URL / http(s) / 本地文件三态统一渲染 | 新增 `lib/shared/widgets/record_photo_image{,_io,_web,_stub}.dart` |
| A9 | 通用组件 `RecordPhotoField` + `showRecordPhotoMenu` + `RecordPhotoMenuButton`：相册 / 拍照 / 查看大图 / 替换 / 移除，编辑器与详情页共用一套菜单 | 新增 `lib/features/records/presentation/widgets/record_photo_field.dart` |
| A10 | 记账编辑器工具行新增「照片」入口；保存 payload 带 `photo`；保存成功后清理被替换的旧照片文件（仍被其他账单引用时保留） | `editor_page.dart` |
| A11 | 账单详情凭证照片区：原 `Image.network`（本地路径必裂）改为通用渲染，支持查看 / 替换 / 移除；无图时可直接添加 | `record_detail_main.dart`、`record_detail_page.dart` |

模块 1（记账管理）「账单图片附件」由 MISSING → **已完成（未验证）**。

安全说明：`photo` 可能来自被导入/恢复的整包状态，删除操作被限制在 `bill_photos/` 目录内（同 `avatar_io` 口径），无法借删除清掉数据库或密钥文件；移除/替换前先判断是否仍有其他账单引用该路径。

## 7. 第四轮追加：账户排序（B5）与信用卡还款记录落库（D1）

| 编号 | 内容 | 文件 |
|---|---|---|
| A12 | `reorderAccounts` 把顺序写入 `accounts[].ord`；`Store.compareAccounts` 统一比较（自定义序优先，未设置回退类型→名称） | `store_accounts.dart` |
| A13 | 新增「账户排序」拖动页，账户管理页加入口 | 新增 `account_order_page.dart`、`accounts_list.dart`、`accounts_page.dart` |
| A14 | 记账账户选择器接入自定义排序 | `account_picker.dart` |
| A15 | 快速还款写入 `extra.repayment` / `creditAccountId`，编辑器合并 preset `extra`（此前查询逻辑存在但从未写入，还款记录恒为空） | `quick_repay.dart`、`editor_page.dart` |

模块 2「账户排序」由 MISSING → **已完成（未验证）**；模块 6「还款记录」数据落库已完成，专门的记录列表页仍待做（当前可在账户流水中查看还款转账）。

## 8. 第五轮追加：CSV 导入错误报告与导入回滚（E4/E5）

| 编号 | 内容 | 文件 |
|---|---|---|
| A16 | `CsvParseResult` 新增 `skipped`（行号 + 原因）：区分空行 / 缺列 / 金额无法解析，不再静默丢弃 | `csv_import.dart` |
| A17 | 导入结果弹层：成功数、重复数、跳过行明细（最多列 8 条）、**撤销导入**按钮 | `csv_import_page.dart` |
| A18 | 撤销导入：按本次导入的 record id 精确删除（不整包回滚），失败项如实计数 | `csv_import_page.dart` |

模块 12「导入错误报告」「导入撤销或安全回滚」由 MISSING → **已完成（未验证）**。

## 9. 第六轮追加（B4/B6/B7/C3/D6/D7/D8/F7/F11/F14）

| 项 | 内容 | 文件 |
|---|---|---|
| B4 | 确认已有 UI 分页（`_visibleLimit` 200/页 + 加载更多，搜索共用），无需新增 | `bills_page.dart`（既有） |
| B6 | 余额留痕下沉为 `updateAccountWithBalanceTrace`，账户详情 / 账户管理 / 隐藏账户页三处入口统一（原先后两处直改余额不生成调整流水） | `store_accounts.dart`、`account_detail.dart`、`hidden_accounts_page.dart`、`accounts_list.dart` |
| B7 | 删账户清理 `aaBills[].receivableAccountId` 与 `aaReceivableId` 引用（否则回款记入已删账户静默失败） | `store_accounts.dart` |
| C3 | 预算提醒阈值可配（50-90%，默认 80）：检查逻辑读 `budgetAlertPct`，预算设置页加选择行 | `app_controller_checks.dart`、`budget_setting_page.dart` |
| D6 | 提前结清只收「已到期未还」期次利息，未来期次利息免除，与「仅还剩余本金」文案一致 | `automation.dart` |
| D7 | 分期页新增「已归档」查看开关（归档计划此前无任何入口） | `recurring_page.dart` |
| D8 | 多币种卡未配额度但有欠款的币种不再从使用率列表消失；除零防护 | `store.dart` |
| F7 | 生命周期记录 `inactive/hidden` 离开时间（取最早），锁屏判断移到版本检查 await 之前 | `app_lifecycle_manager.dart` |
| F11 | `monthTotalsAvg` 改用统一 `summaryOf` 口径（退款净额/未到账/优惠/手续费与账单页一致） | `store_records.dart` |
| F14 | 通知调度前做时区漂移检测并重新匹配 IANA 时区（跨夏令时后提醒差一小时的问题）；已排任务重排依赖下次保存提醒设置 | `notifications_io.dart` |

标记更新：B4 既有实现确认、B6/B7/C3/D6/D7/D8/F7/F11 完成，F14 部分完成（drift 重匹配已做，已排任务自动重排未做）。

## 10. 第七轮追加（C6/C7/C9/D4）

| 项 | 内容 | 文件 |
|---|---|---|
| C6 | 净资产趋势优先用 `netDaily` 每日快照（含余额调整/汇率影响，与资产页一致），快照覆盖不足时回退原倒推逻辑 | `store.dart` |
| C7 | 分类/账户占比 Top6 截断后合并「其他」，占比合计恢复 100% | `charts_page.dart` |
| C9 | 报表新增「日」维度（今日/昨日/去年同日、±1 天切换、区间天数=1）；账户/分类范围筛选仍待做 | `charts_page.dart` |
| D4 | 分期每期手续费：计划级 `feePerPeriod`，期次 `fee`/`amount` 含费，`periodicPayment` 含费，结清只收已到期未还期次的费，表单新增输入，编辑走 `updatePeriodic` 白名单 | `automation.dart`、`installment_form_page.dart` |

## 11. 第八轮追加（股票 G1/G2/G4/G5）

| 项 | 内容 | 文件 |
|---|---|---|
| G1 | 买入/卖出生成成交流水（`expense/income` + `excludeFromStats/ExcludeFromBudget` + `extra.noBalance`，避免与 `syncStockBalance` 重复扣加余额；分类优先「投资/理财」） | `stock_page.dart` |
| G2 | 卖出记录已实现盈亏（`realizedPnl` 累计），流水带 `realizedPnl` | `stock_page.dart` |
| G4 | 清仓不再删除持仓：置 `shares=0` + `closed/closedAt`，保留成本与已实现盈亏；列表显示「已清仓 + 已实现盈亏」；重新买入自动解除 closed | `stock_page.dart` |
| G5 | 现价缺失时显示「—」，不再显示市值 0 / 盈亏 -100% | `stock_page.dart` |

G3（分红记录入口）**未做**，见 remaining。

## 12. 第九轮追加（G3 / F8）

| 项 | 内容 | 文件 |
|---|---|---|
| G3 | 持仓长按菜单：买入 / 卖出 / **记录分红**（现金增加 + `dividends` 累计 + 收入流水 `noBalance`，余额不重复） | `stock_page.dart` |
| F8 | 下载流加 60s chunk 超时与大小上限（预期 +8MB / 未知 512MB），溢出中止并清理；补丁 `newSha256` 缺失时回退全量清单 `rel.sha256`；`bspatch` 输出封顶 1GB 并校验三段长度 | `app_update_client_io.dart`、`bspatch.dart` |

## 13. 第十轮追加（备份恢复 E1/E2/E3）

| 项 | 内容 | 文件 |
|---|---|---|
| E1 | 选择性恢复：输入日期范围，把本地 .bak 中该段账单**并入**当前（只增不删；同 id 以当前为准；补齐被引用的账户/分类/标签）；入口在备份页 | 新增 `BackupController.mergeBackupRange/previewLocalBackupRange`、`AppController` 转发、`backup_page.dart` 弹层 |
| E2 | 恢复前预览：全量恢复与快照恢复的确认弹层都展示「备份 vs 当前」条数与账户数 | `backup_page.dart` |
| E3 | 恢复后核对：恢复完成比对实际条数与预期，一致提示「核对一致」，不一致如实报数 | `backup_page.dart` |

选择性恢复的语义边界（重要）：只**增**账单、不改结构、不删数据——账户/分类/设置保持当前版本，避免了「备份覆盖当前账户结构」的数据风险。
