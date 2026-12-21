# 有数（YouShu）P2 剩余任务清单

- 更新时间：2026-12-20（v1.5.21+194）
- 状态：**P2 清单内全部任务已完成并在 Flutter 3.50.2 环境完成编译 / 静态检查 / 全量测试 / Release APK 构建验证。**

## 1. 本轮收尾项（原剩余任务，现已全部完成）

| # | 任务 | 关键位置 | 验收 | 状态 |
|---|---|---|---|---|
| D2 | 历史账单逐期快照 | `lib/data/datasources/store_credit_bills.dart`、`credit_manager_page.dart` | 按账单日逐期查看历史账单，已出账金额冻结不随流水删改变化（多币种/期次切换/期次流水） | PASS（`bill_history_test.dart` 3 项） |
| D3 | 信用卡还款提醒接入通知 | `app_controller_checks.dart`、`notifications_io.dart`、`reminder_page.dart` | 还款日当天/前一天推送汇总通知，每日一次去重，通知页开关可关 | PASS（`credit_installment_reminder_test.dart`） |
| D5 | 分期每期提醒 | 同上 | 每期待还到期当天/前一天或已逾期推送，通知页开关可关 | PASS（同上） |
| E1 | 选择性恢复扩展（账户 / 账本维度） | `backup_controller.dart`、`backup_page.dart` | 日期区间 + 账户多选 + 账本范围过滤后只增不删合并，预览后确认 | PASS（`backup_diff_range_test.dart`） |
| E2 | 恢复前差异预览（逐条级） | `lib/core/backup/backup_diff.dart`、`backup_controller.dart`、`backup_page.dart` | 全量恢复/快照恢复展示 added/removed/changed 统计与样本；选择性恢复展示匹配/新增/已存在计数与逐条样本 | PASS（同上） |
| E6 | Excel 导入导出 | `lib/features/import_export/data/excel_io.dart`、`file_pick*.dart`、`MainActivity.kt`、`data_center_page.dart` | .xlsx 导出中文不乱码、往返一致；导入选文件后复用 CSV 预览导入；读取兼容 Excel/WPS sharedStrings | PASS（`excel_io_test.dart` 2 项） |
| F1 | 自动化规则管理 | `automation_rule.dart`、`store_automation.dart`、`rule_editor_page.dart` | 规则按优先级执行，可增删改、上移下移、启停；我的页有入口 | PASS（`automation_rule_test.dart`） |
| F2 | 自动化执行日志 | 同上 | 命中记录持久化（最多 200 条），规则页可查看与清空 | PASS（同上） |
| F4 | 同步冲突处理 UI | `sync_engine.dart`、`sync_conflict_page.dart`、`sync_page.dart`、`cloud_sync_tab.dart` | 冲突时展示本机/云端信息，三选一（保留本机/采用云端/合并双方）并给出结果 | PASS（`sync_conflict_retry_test.dart`） |
| F5 | 同步进度与退避重试 | `sync_engine.dart`、`sync_conflict_page.dart` | 阶段进度展示；失败按 30s / 2m / 10m 最多重试 3 次并显示倒计时 | PASS（同上） |
| F14 | 通知时区变化后已排通知重排 | `reminder_schedule.dart`、`notifications_io.dart`、`app.dart`、`app_lifecycle_manager.dart` | 启动保存时区偏移，回前台偏移变化按已保存设置重排全部每日/每月通知 | PASS（配置解析/漂移判定测试 + 逻辑测试） |

## 2. 此前已完成项（保留索引）

- 批次 1：B1 批量编辑、B2 列表删除撤销、B3 图片附件、B4 搜索分页、B5 账户排序、B6 余额留痕、B7 删账户清 AA。
- 批次 2：C1 预算历史、C2 预算结转、C3 预警阈值、C4 资产分类、C5 估值历史、C6 净资产趋势一致、C7 占比聚合、C8 本周起始日、C9 报表今日与范围筛选、C10 健康分统一、C11 统计后台 isolate。
- 批次 3：D1 还款记录展示、D4 分期手续费、D6 结清利息口径、D7 归档入口、D8 多币种额度。
- 批次 4：E1 基础版（按日期）、E2 条数级预览、E3 恢复核对、E4 导入错误报告、E5 导入撤销。
- 批次 5：F3 自动标签规则、F6 日志脱敏、F7 生命周期锁屏、F8 更新包防护、F9/F10 到账回退清理、F11 月均口径、F12 跨境 FIFO、F13 券包编号迁移。
- 批次 6：G1 成交流水、G2 已实现盈亏、G3 分红入口与汇总、G4 清仓保留、G5 现价占位。

## 3. 已知遗留 / 非阻塞事项

- Excel 采用手写最小 OOXML（无第三方依赖），仅覆盖单个工作表、文本/数值单元格；复杂样式、公式、多 sheet 不解析（账单导入导出场景足够）。
- 真实 Android 设备安装/升级/后台切换、真机 Keystore/SQLCipher 运行时、真实云端/WebDAV 端到端仍为 `NOT_VERIFIED`（无设备与真实凭据），与历史审计结论一致。
- 信用卡编辑表单欠款回填负数显示（`account_form.dart`）为低优先展示问题，未在本轮改动范围。
