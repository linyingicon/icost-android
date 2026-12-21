# 有数（YouShu）P2 修复日志

- 日期：2026-12-19
- 说明：清单为**代码已修改**，尚未经 `flutter analyze` / `flutter test` 验证（环境无工具链）。

| # | 严重度 | 问题 | 位置 | 修复 |
|---|---|---|---|---|
| 1 | 高 | 保存队列自锁：保存期间的新修改可能永不落盘 | `lib/app/app_controller.dart` | `_doFlushSave` 改为循环排空脏版本，`finally` 统一重置 `_saveScheduled`；`commit()` 复用 `_scheduleFlush()` |
| 2 | 高 | 冷启动锁屏可被兜底空状态或 `?screen=` 绕过 | `lib/app/app.dart` | 锁屏在「首次」与「只读兜底态→真实数据」时重算；预览旁路仅 `kDebugMode` |
| 3 | 高 | 密钥文件读失败/为空会生成新密钥覆盖原文件 | `lib/core/security/key_manager_io.dart` | 存在即校验：读取异常、空内容、格式非法一律抛错保留原文件 |
| 4 | 高 | SQLite 启动 8s 超时短于内部 15/30s，静默回退旧 JSON 并切走写路径 | `lib/core/database/database_manager.dart` | 超时对齐 90s；`preferSqlite` 读失败返回损坏保护；空库返回 `empty` |
| 5 | 高 | 后台启动迁移覆盖迁移窗口内用户修改 | `lib/app/app_controller.dart` | 记录 `_saveDirtyVersion`，有写入则放弃回填 |
| 6 | 高 | 只读态清空不解除只读；wipe 只清当前存储 | `lib/app/app_controller.dart`、`database_manager.dart` | `resetAll` 置 `_readOnly=false` 并 `flush()`；wipe 两套存储都清 |
| 7 | 高 | WebDAV 局域网白名单可被域名前缀绕过 | `lib/data/datasources/webdav.dart` | 改为严格 IPv4 字面量解析 + 网段判断 |
| 8 | 高 | 主要导入/恢复入口绕过版本与结构校验；恢复前无快照 | `restore_guard.dart`（新增）、`backup_password.dart`、`sync_page.dart`、`backup_repository.dart`、`app_controller.dart` | 统一 `RestoreGuard`；`replaceState` 前自动快照 |
| 9 | 高 | 批量删除忽略失败仍提示「已删除」 | `bills_page.dart` | 统计成功/失败，失败项保留选中并如实提示 |
| 10 | 高 | 删除账户先删后校验、忽略删除失败 → 孤儿账单 | `store_accounts.dart` | 先完成全部校验再删；逐条检查返回值，失败中止 |
| 11 | 高 | 分批到账后编辑/删除/取消按单账户回退 | `store_records.dart` | `_apply` 批次感知，收支与转账两侧逐批落到各自账户 |
| 12 | 高 | 多次部分退款累计满额后编辑原单，每条关联收入都写成全额 | `store_records.dart` | 按已收总额判定「全额」，按比例分摊、末条吸收误差 |
| 13 | 高 | 分期退款无上限、部分退款不回写期次 | `automation.dart` | 退款 `min(输入, 剩余本金)`；部分退款冲减最早待还期次 |
| 14 | 高 | 详情页局部编辑转账丢到账币种 | `record_detail_main.dart` | `_commit` 补 `toCurrency`；仅手动金额带 `toAmount` |
| 15 | 高 | 多币种信用卡快速还款到账币种错误 | `quick_repay.dart`、`editor_page.dart` | 预设补 `toCurrency`，编辑器读预设 |
| 16 | 高 | 应收/应付结算用本位币余额比较原币金额 | `store_arrival.dart` | 改用 `accTotalIn(acc, cur)` |
| 17 | 高 | 封账只读被详情页改账本绕过；到账类入口无封账校验 | `record_detail_main.dart`、`store_arrival.dart` | 封账源/目标拦截、列表排除封账、关联流水同步；到账类入口统一拦截 |
| 18 | 高 | `_keyFuture` 缓存失败，重试永远失败 | `database_manager.dart` | 失败清空缓存后 rethrow |
| 19 | 高 | 头像路径可删除任意文件 | `avatar_io.dart` | 仅允许删除应用文档目录下的固定头像文件 |
| 20 | 中 | 远端密文不可解密时被当作「远端不更新」而覆盖云端 | `sync_engine.dart` | 新增 `lastRemoteUnreadable`，自动同步跳过上传并记录原因 |
| 21 | 中 | 自动同步不更新 `lastAt`，冲突检测失效/误判 | `sync_engine.dart` | 自动同步同时写 `lastAt` |
| 22 | 中 | 合并导入丢 `benefits`/`benefitSales`，且浅拷贝提前污染当前状态 | `backup_service.dart` | 白名单补齐；本机记录深拷贝 |
| 23 | 中 | 新建账户丢 `deposit`/`fpsId`/`rcSourceAccountIds` | `store_accounts.dart` | 落库补写 |
| 24 | 中 | 分类写操作误用 `category()` 兜底 | `store_categories.dart` | 改用 `state.categoryById` 严格查找 |
| 25 | 中 | 账本改名/删除不迁移账户归属 | `store_ledgers.dart` | 同步迁移 `accounts[*].ledger` |
| 26 | 中 | 主 payload 不可用时快照在 UI 不可达；空库被误判损坏；解析失败未进只读 | `database_manager.dart`、`app_controller.dart` | 查快照元数据；空库返回 `empty`；只读判定补关键字 |
| 27 | 中 | Web 存储回退 `.bak` 后用损坏主文件覆盖好备份 | `json_storage_web.dart` | 新增 `_healthy`，不健康时不滚动备份、不生成快照 |
| 28 | 中 | CSV 页面表头取首行与解析器不一致 | `csv_import.dart`、`csv_import_page.dart` | 抽出 `headerIndex` 共用 |
| 29 | 中 | CSV 批内重复不检测 | `csv_import.dart` | 批内 `seen` 指纹集合 |
| 30 | 中 | AA 收款删除按转账币种回退已收 | `store_aa.dart` | 留痕 `aaPaidAmount`，旧数据换算回账单币种 |
| 31 | 中 | 代充确认退款覆盖 `selfPay` | `store_benefits.dart` | 以创建时自付反推可退金额 |

## 尚未修复（见 P2_REMAINING_TASKS.md）

日志脱敏、生命周期 `inactive` 锁屏、更新包流超时/补丁校验、退款撤销残留清理、`monthTotalsAvg` 口径、跨境 FIFO、净资产趋势一致、Top6 聚合、`weekStart`、预算历史/结转、固定资产、Excel、自动化规则表、冲突 UI、选择性恢复、导入回滚、股票成交流水、分期手续费等。

## 第二轮追加

| # | 严重度 | 问题 | 位置 | 修复 |
|---|---|---|---|---|
| 32 | 功能缺失 | 批量编辑不存在 | `bills_page.dart` | 新增 `_BatchEditSheet`，支持分类/账户/账本/标签/不计收支 |
| 33 | 功能缺失 | 删除不可撤销 | `bills_page.dart`、`store_records.dart` | 删除后 SnackBar 撤销 + `restoreDeletedRecord` 还原余额 |
| 34 | 中 | 统计页硬编码周一起，忽略 `weekStart` | `charts_page.dart:54` | 读取设置并按其计算区间 |
| 35 | 低 | 日志漏 `Authorization: Basic` 与含空格值 | `log_config.dart` | 新增两条脱敏规则 |
| 36 | 低 | 券包编号迁移后索引不失效 | `store_migration.dart` | 迁移后换新列表强制失效 |
| 37 | 中 | 撤销退款/报销后残留手续费/优惠从账单 | `store_arrival.dart` | 撤销时一并删除 `arrivalExtra` 从属单 |

## 第三轮追加

| # | 严重度 | 问题 | 位置 | 修复 |
|---|---|---|---|---|
| 38 | 功能缺失 | 账单图片附件无入口（`photo` 字段存在但不可设置） | 新增 `record_photo_field.dart` 等 9 个文件 | 编辑器工具行 + 详情页均可选图/查看/替换/移除 |
| 39 | 中 | 详情页凭证照片用 `Image.network` 渲染本地路径必裂 | `record_detail_main.dart:946` | 统一走 `recordPhotoImage` 三态渲染 |
| 40 | 高 | 删除头像/照片的路径来自可导入状态，可指向数据库或密钥文件 | `record_photo_io.dart` | 删除限制在 `bill_photos/` 目录内 |

## 第四轮追加

| # | 严重度 | 问题 | 位置 | 修复 |
|---|---|---|---|---|
| 41 | 功能缺失 | 账户排序不存在（选择器固定类型→名称） | 新增 `account_order_page.dart`、`store_accounts.dart` | `ord` 字段 + 拖动排序页 + 选择器接入 |
| 42 | 中 | 信用卡还款记录恒为空（查询存在但 `quick_repay` 未写 `repayment` 标记） | `quick_repay.dart`、`editor_page.dart` | preset 带 `extra.repayment`，编辑器合并 preset extra |

## 第五轮追加

| # | 严重度 | 问题 | 位置 | 修复 |
|---|---|---|---|---|
| 43 | 功能缺失 | CSV 导入无效行被静默丢弃，用户不知原因 | `csv_import.dart:366` | 收集 `skipped` 行号 + 原因 |
| 44 | 功能缺失 | 导入无法撤销，误导入只能手动逐笔删 | `csv_import_page.dart:88` | 结果弹层提供「撤销导入」，按 id 精确回滚 |

## 第六轮追加

| # | 严重度 | 问题 | 位置 | 修复 |
|---|---|---|---|---|
| 45 | 中 | 隐藏账户页 / 账户管理页改余额不生成调整流水 | `hidden_accounts_page.dart:54`、`accounts_list.dart:291` | 统一 `updateAccountWithBalanceTrace` |
| 46 | 中 | 删账户遗留 AA 收款账户引用，回款静默失败 | `store_accounts.dart` | 清 `receivableAccountId` / `aaReceivableId` |
| 47 | 功能缺失 | 预算提醒阈值固定 80% | `app_controller_checks.dart:83` | `budgetAlertPct` 可配 + 设置 UI |
| 48 | 中 | 提前结清多收未来期次利息，与文案矛盾 | `automation.dart:1019` | 只收 overdue 期次利息 |
| 49 | 功能缺失 | 归档分期无入口查看 | `recurring_page.dart:71` | 「已归档」开关 |
| 50 | 中 | 多币种卡未配额度的欠款从使用率消失 + 除零 | `store.dart:902` | 有欠款即列出，limit=0 防除零 |
| 51 | 中 | inactive/hidden 离开不锁屏；锁屏判断被 await 推迟 | `app_lifecycle_manager.dart` | 记录最早离开时间 + 判断前置 |
| 52 | 中 | 月均收支口径与账单页不一致（健康分失真） | `store_records.dart:1091` | 改用 `summaryOf` 统一口径 |
| 53 | 低 | 跨夏令时后通知时区漂移 | `notifications_io.dart:42` | 调度前 drift 检测重匹配（已排任务重排未做） |

## 第七轮追加

| # | 严重度 | 问题 | 位置 | 修复 |
|---|---|---|---|---|
| 54 | 中 | 净资产趋势收支倒推与资产页不一致（余额调整不进曲线） | `store.dart:1279` | 优先 netDaily 快照，不足回退 |
| 55 | 中 | 占比图 Top6 外支出消失、百分比放大 | `charts_page.dart:1048` | 截断后合并「其他」 |
| 56 | 功能缺失 | 报表无「今日」维度 | `charts_page.dart` | 新增「日」范围全套（区间/环比/同比/切换） |
| 57 | 功能缺失 | 分期每期手续费硬编码 0、无入口 | `automation.dart:526`、`installment_form_page.dart` | `feePerPeriod` 全链路（生成/还款/结清/编辑） |

## 第八轮追加

| # | 严重度 | 问题 | 位置 | 修复 |
|---|---|---|---|---|
| 58 | 功能缺失 | 股票买卖无成交流水 | `stock_page.dart:220-241` | 买卖生成 noBalance 流水 |
| 59 | 中 | 卖出无已实现盈亏、清仓即丢失全部记录 | `stock_page.dart:236` | `realizedPnl` 累计 + 清仓保留持仓 |
| 60 | 低 | 现价留空显示市值 0 / 盈亏 -100% | `stock_page.dart:446` | price<=0 显示「—」 |

## 第九轮追加

| # | 严重度 | 问题 | 位置 | 修复 |
|---|---|---|---|---|
| 61 | 功能缺失 | 股票分红无入口 | `stock_page.dart` | 长按菜单 + `_recordDividend` |
| 62 | 高 | 更新下载流无超时无上限（卡死 / 磁盘打爆） | `app_update_client_io.dart:228` | 60s chunk 超时 + 大小封顶 |
| 63 | 高 | 补丁 `newSha256` 缺失即免校验 | `app_update_client_io.dart:125` | 回退 `rel.sha256` |
| 64 | 高 | `bspatch` 的 `newSize` 无上限可 OOM | `bspatch.dart:34` | 1GB 封顶 + 段长度校验 |

## 第十轮追加

| # | 严重度 | 问题 | 位置 | 修复 |
|---|---|---|---|---|
| 65 | 功能缺失 | 备份只能整包覆盖，无选择性恢复 | `backup_controller.dart` | `mergeBackupRange` 按日期只增不删合并 |
| 66 | 功能缺失 | 恢复前无差异预览 | `backup_page.dart` | 确认弹层展示备份 vs 当前条数/账户数 |
| 67 | 功能缺失 | 恢复后无数据核对 | `backup_page.dart` | 恢复完成比对条数，一致/不一致如实提示 |

## 第十一轮追加

| # | 严重度 | 问题 | 位置 | 修复 |
|---|---|---|---|---|
| 68 | 低 | 新装账本缺少「跨境支付通」预置标签时，跨境转账自动打标静默失败 | `store_tags.dart`、`store_records.dart` | `ensureTag` 改为先复用同名标签、缺失时自动创建；补充新装缺标签回归测试（未运行） |

> 本轮同时核对并修正文档：Gradle Wrapper 实际指向 Gradle 9.5.0 官方分发地址，并非 Windows 本地路径；跨境 FIFO 与退款/报销附加账单清理已有实现，仍需 Flutter 测试验证。

## 第十二轮追加（P2 全量执行 · 2026-12-20）

> 本轮在具备 Flutter SDK 的环境执行（Flutter 3.50.2），开始真正编译/测试验证。

| # | 功能 | 位置 | 实现 | 验证 |
|---|---|---|---|---|
| 69 | Flutter 3.50 兼容：`card()` 包裹 ListTile 触发框架断言 | `lib/shared/widgets/cards/app_card.dart` | 每行外包透明 Material，让 ListTile 墨迹可见，视觉无损 | 12 个 widget 测试恢复通过 |
| 70 | 顶部 actions 文字按钮溢出（账户排序页「保存」） | `lib/shared/widgets/common.dart` `_head` | 固定宽度改为 minWidth + mainAxisSize.min，文字按钮可撑开 | push_test 账户管理通过 |
| 71 | 预算设置阈值行底部溢出 3px | `budget_setting_page.dart` `_alertPctRow` | 行高 50→56 | overflow_scan 通过 |
| 72 | 清仓保留历史与旧测试断言冲突 | `test/widget/investments/stock_trade_test.dart` | 更新测试断言符合 P2 G4（shares=0 + closed + realizedPnl 累计），非降低断言 | 测试通过 |
| 73 | **C1 预算历史** | `models.dart` Budget、`store_settings.dart`、`budget_page.dart` | 新增 history Map<'YYYY-MM',num>；`setBudgetForMonth`/`budgetForMonth`/`budgetHistory`；修改某月不影响其他月；UI 历史查询弹层；旧数据回退 monthly | `budget_history_carry_test.dart` 3 项通过 |
| 74 | **C2 预算结转** | 同上 + `budget_setting_page.dart` | 新增 carryOver 开关；`budgetCarryIn` 逐月推进（上月预算+结转−支出，可负=超支，跨年支持）；`budgetAvailable`；UI 开关与预算页展示 | `budget_history_carry_test.dart` 5 项通过 |
| 75 | **C4 固定资产/房贷车贷** | `models.dart` Account.assetKind、`store_accounts.dart` | 新增 assetKind 分项（fixed/mortgage/auto/other）+ `setAssetKind`/`assetKindTotals`（负债按负值）；旧数据空值兼容 | `asset_kind_valuation_test.dart` 3 项通过 |
| 76 | **C5 逐资产估值历史** | `models.dart` Account.valuations、`store_accounts.dart` | 新增 valuations 列表，`addValuation` 每次独立记录不覆盖并同步余额；`valuationsOf` 按日期升序 | `asset_kind_valuation_test.dart` 2 项通过 |
| 77 | **C10 健康分统一** | `store.dart` HealthScore.validMonths、`store_analytics.dart`、`assets_page.dart` | `computeHealth` 删除重复实现，统一委托 `store.healthScore()`；资产页/财务健康页/深链共用一套口径 | 资产相关测试 83 项通过 |
| 78 | **C9 报表账户/分类筛选** | `charts_page.dart` | 新增 `_accountFilter`/`_categoryFilter` 集合，在 `_rangeRecords` 统一过滤（账户含 toAccountId，分类含二级父分类）；UI 加筛选 chip + 多选弹层 + 清除；与日/周/月/年/全部/范围维度叠加；测试入口 `setScopeForTest` | `chart_scope_filter_test.dart` 4 项通过 |
| 79 | **C11 大型统计后台 Isolate** | 新增 `stats_background.dart`、`charts_page.dart` | 后台纯函数 `computeStatsInBackground` 计算收支/分类/账户汇总（口径与 Store.summary 一致，含汇率/未到账/退款/手续费）；`computeStatsAsync` 经 compute 在 isolate 执行；图表页 >2 万条走后台，失败不回主线程重算 | `stats_background_test.dart` 3 项（含口径一致性）通过 |
| 80 | **D1 信用卡还款记录展示** | `credit_manager_page.dart`、`store_accounts.dart` | 信用卡卡片加「还款记录」入口 + 弹层列表；修复 `creditRepayments` 不识别 addRecord 平铺到顶层的 repayment 标记的 bug | `repay_records_display_test.dart` 2 项通过 |
| 81 | **F3 自动标签规则** | `store_settings.dart`、`store_records.dart`、`tags_page.dart` | 规则 CRUD（关键词/标签/启用），addRecord 按备注命中自动打标；标签管理页提供规则管理 UI（添加/启停/删除） | `auto_tag_rule_test.dart` 3 项通过 |
| 82 | **股票交易明细 + 分红汇总** | `stock_page.dart` | 持仓页新增「交易明细」列表（从账单筛 stockTrade / 分红流水，清仓后仍保留）+ 累计分红汇总行 | 股票/资产测试 40 项通过 |
| 83 | **自用券支持券包以外的满减券**（用户反馈，与转卖「不关联券包」同口径） | `store_benefits.dart`、`benefit_repository.dart`、`benefit_controller.dart`、`benefit_selfuse.dart` | `recordBenefitSelfUse` 的 `packageId` 可为空，新增 `couponThreshold`/`couponCut`（满 X 减 Y，校验门槛/抵扣上限/未达门槛错误提示），不占用/不影响任何已登记券包与回本；流水 extra 记录 `benefitCouponThreshold`/`benefitCouponCut`；自用页支持选择「不关联券包」并填写满减券（门槛+抵扣弹层、清除、实时计算抵扣/实付） | `benefit_selfuse_standalone_test.dart`（unit 4 项 + widget 2 项）通过；权益全量 110 项通过；全量 1471 项通过 |

## 第十三轮追加（P2 剩余功能收尾 · v1.5.21+194 · 2026-12-20）

> 继续完成 P2 剩余未完成项，全部带单元测试并在 Flutter 3.50.2 环境执行验证。

| # | 功能 | 位置 | 实现 | 验证 |
|---|---|---|---|---|
| 84 | **D2 历史账单逐期快照** | 新增 `lib/data/datasources/store_credit_bills.dart`、`credit_manager_page.dart` | `CreditBillSnapshot` + `creditBillHistory(card,{currency,now,count})` 按账单日逐期推导账单金额/已还/待还/总额，与 `creditStatement` 同口径；已出账金额持久化到账户 `raw['billSnapshots']`（同 statementKey 冻结，历史期只补缺不覆盖，最新期允许刷新已还/待还）；启动时与信用卡管家页打开时调用 `captureCreditBillSnapshots`；管家页卡片新增「历史账单」弹层（多币种切换、期次 Chip、账单日/还款日/金额摘要、期期内流水） | `bill_history_test.dart` 3 项通过 |
| 85 | **D3 信用卡还款提醒** | `lib/app/app_controller_checks.dart`、`notifications_io.dart`、`reminder_page.dart`、`app.dart` | 启动每日一次检查（`lastCreditRepayAlertDay` 去重，默认开启 `creditRepayRemind`）：未隐藏信用卡在还款日当天/前一天汇总推送「今天到期/明天还款」，金额取当期账单；通知页新增开关（切换时重置当日已提醒标记） | `credit_installment_reminder_test.dart` 7 项通过 |
| 86 | **D5 分期每期提醒** | 同上 + `reminder_schedule.dart` | 每日检查未归档分期 `ensureInstallments` 待还期次，到期当天/前一天或已逾期时汇总推送「分期还款提醒/有分期已逾期」；通知页新增开关（`installmentRemind`，切换重置标记） | 同上 |
| 87 | **E1 选择性恢复扩展（账户/账本维度）** | `backup_controller.dart`、`backup_page.dart`、`app_controller.dart` | `previewLocalBackupRange`/`mergeLocalBackupRange`/`mergeBackupRange` 支持 `accountIds`（匹配 accountId 或 toAccountId）与 `ledger`（记录 ledger 空时回退备份账本）过滤；备份页「选择性恢复」改为单一滚动视图：日期起止 + 账户范围多选 + 账本范围选择 + 预览并导入 | `backup_diff_range_test.dart` 3 项通过 |
| 88 | **E2 恢复前逐条差异预览** | 新增 `lib/core/backup/backup_diff.dart`，`backup_controller.dart`、`backup_page.dart` | `BackupDiff.compare` 按 id 比对 records/accounts/categories/tags 的 added/removed/changed 及样本，`summary` 多行文案；全量「恢复备份」/「恢复指定日期快照」确认层展示差异摘要；选择性恢复返回 `BackupRangePreview{matched,newCount,existingCount,items}`，确认层展示匹配/新增/已存在计数与逐条样本 | 同上 |
| 89 | **E6 Excel 导入导出** | 新增 `lib/features/import_export/data/excel_io.dart`、`file_pick*.dart`，`MainActivity.kt`、`data_center_page.dart`、`csv_import_page.dart` | 不新增第三方依赖，基于 `archive` 手写最小 OOXML xlsx 生成（inlineStr，中文不乱码）与读取（兼容 sharedStrings / inlineStr / 数值）；导出菜单新增「Excel 账单（.xlsx）」；导入新增「导入 Excel（.xlsx）」→ Android `OpenDocument` 选文件（15MB 上限）→ 复用 CSV 预览导入流程 | `excel_io_test.dart` 2 项通过 |
| 90 | **F1 自动化规则表** | 新增 `automation_rule.dart`、`store_automation.dart`、`rule_editor_page.dart`，`profile_page.dart`、`store_records.dart` | 规则含 priority/enabled/条件（类型/备注关键词/金额区间/账户/分类）与动作（设分类/加标签/排除统计/排除预算）；`setAutomationRule` 支持增量合并、缺省 priority 排最后、上移下移重写优先级、启用停用、删除；`addRecord` 落库前 `applyAutomationRules` 依优先级执行；我的页「记账」分组新增「自动化规则」入口 | `automation_rule_test.dart` 4 项通过 |
| 91 | **F2 自动化执行日志** | `store_automation.dart`、`rule_editor_page.dart` | 命中规则写入 `raw['automationRuns']`（规则/账单/备注/类型/金额/动作摘要/时间），最多保留 200 条；规则页展示最近日志并支持清空 | 同上 |
| 92 | **F4 同步冲突处理 UI** | `sync_engine.dart`、新增 `sync_conflict_page.dart`、`sync_page.dart`、`cloud_sync_tab.dart` | 冲突时保存本机/云端副本与更新时间，暴露 `pendingSyncConflict`；自动同步检测到冲突时跳过上传避免反复覆盖；`resolveSyncConflict(local/remote/merge)` 三选一（合并用 `Exporter.merge`），上传成功清除冲突、失败保留冲突并提示；同步页/云同步 tab 新增冲突横幅与冲突处理页 | `sync_conflict_retry_test.dart` 4 项通过 |
| 93 | **F5 同步进度与退避重试** | `sync_engine.dart`、`sync_conflict_page.dart`、`sync_page.dart`、`cloud_sync_tab.dart` | 新增阶段进度（连接/解析/上传/完成 0.1→1）；失败按 30s / 2m / 10m 自动重试最多 3 次（`retryScheduled`/`nextRetryAt`/`retryAttemptCount`），`dispose` 取消定时器；同步页与云同步 tab 展示「同步中」进度卡或「第 N 次重试 · 剩余时间」 | 同上 |
| 94 | **F14 通知时区变化后已排通知重排** | `reminder_schedule.dart`、`notifications_io.dart`、`app.dart`、`app_lifecycle_manager.dart` | 新增 `ReminderScheduleConfig.fromSettings` 解析每日/每月提醒设置；启动恢复通知时保存 `notifyZoneOffset`；回前台比较当前时区偏移与保存值，变化则按已保存设置重排全部每日/每月通知并静默落盘；`Notifier.restoreSchedules` 统一恢复并记录参数 | 同上（配置解析/漂移判定 2 项 + 逻辑复用已有提醒测试） |
| 95 | 规则更新增量合并 | `store_automation.dart` | `setAutomationRule` 同 id 更新时与旧规则字段合并（仅传 enabled 不会清空条件/动作），并将规则列表改为可增长列表 | `automation_rule_test.dart` 通过 |
| 96 | 版本与交付 | `pubspec.yaml`、`android/local.properties` | 版本升至 `1.5.21+194`；`flutter analyze` 0 error / 0 warning；全量 `flutter test` 1493 项通过；Release APK 已构建并用 aapt/apksigner 校验（versionName=1.5.21 / versionCode=194，V2 签名 CN=iCost） | 见 `P2_TEST_REPORT.md` |

> 备注：因版本递增脚本按「每段单数字」规则会把 1.5.20 进位为 1.6.0，本次以 `1.5.21` 指定继续 1.5.x 序列并固定 versionCode=194（脚本二次调用产生的 195 已改回 194）。
