# 有数 App 第三部分测试覆盖清单

- 版本：v1.5.20+193
- 全量测试命令：`flutter test --reporter expanded`
- 本轮在 v1.5.16+189 的 1410 个用例基础上新增/补充 **20 个用例**；v1.5.18 追加 4 个、v1.5.19 追加 5 个地区识别/还款候选用例；v1.5.20 追加自用独立满减券 6 个用例（4 unit + 2 widget）；全量 **1471 个用例全部通过**。

## 1. 本轮新增测试

| 文件 | 用例数 | 覆盖内容 | 结果 |
|---|---:| `test/unit/features/benefits/benefit_selfuse_standalone_test.dart`、`test/widget/benefits/benefit_selfuse_standalone_test.dart`（v1.5.20） | 6 | 自用支持券包以外满减券：只记实付且不占用券包；门槛/抵扣上限/未达门槛/关联券包互斥校验；原券包自用行为不变；页面可直接用满减券保存、也可从券包切到「不关联券包」 | PASS |
|---|---|
| `test/security/keystore_key_wrap_test.dart` | 5 | `YSK2:` Keystore 封装落盘往返、旧明文密钥首读升级、解封失败进入损坏保护且原密钥/数据不变、非法密钥不覆盖、无 Keystore 环境回退明文兼容 | PASS |
| `test/security/webdav_https_test.dart` | 2 | HTTPS/本机/局域网判定；公众 HTTP 下 test/upload/uploadAuto/downloadNewest/downloadNamed/listFolder 均拒绝且请求数 0 | PASS |
| `test/security/encrypted_backup_test.dart` | 6 | `YSBK1:` 往返/随机盐、错误密码/篡改/截断返回 null、导出不含 `backupPass`/pin、备份密码导出与错误密码拒绝导入、单独密码导出、旧明文兼容、`applyRemoteIfNewer` 加密备份无密码跳过/有密码覆盖 | PASS |
| `test/integration/database/sqlcipher_migration_test.dart` | 4 | 子密钥派生稳定/用途隔离；明文 SQLite 迁移后表/数据/索引/user_version 完整与 `.plain-legacy-*` 字节保留；失败回滚清理；非明文/不存在跳过 | PASS |
| `test/integration/database/record_index_cache_test.dart`（补充 1） | 7（原 6+1） | 编辑/日期/账本切换/删除缓存刷新；补充：RC 积分分组失效测试；待到账测试改用正式 `confirmSettlementArrival` 入口 | PASS |
| `test/integration/database/sqlite_store_audit_test.dart`（补充 1 并更新） | 8（原 7+1） | 更新 v1→v4 校验（无投影表）；新增 v3→v4 升级清理 7 张投影表且主数据/快照/哈希保留 | PASS |
| `test/widget/records/bills_pagination_test.dart` | 1 | 450 条同月账单默认仅构建 200 笔并显示「加载更多」，逐页追加至 400、450 后按钮消失 | PASS |
| `test/unit/features/accounts/hk_card_region_repay_test.dart`（v1.5.18/19） | 9 | 地区识别与还款候选（建行亚洲等香港银行修复、region 误存自愈、还款候选含香港储蓄卡/内地卡不受影响）；**银行预设对齐守卫**：60+ 预设逐一核对保存口径推导无双向误判；双区银行内地实体（汇丰/花旗/渣打/星展/东亚/恒生银行(中国)）识别为内地且还款候选不受香港储蓄卡干扰 | PASS |

## 2. 复用的既有测试（与本次审计相关）

| 领域 | 代表测试 | 结果 |
|---|---|---|
| 持久化/备份安全 | `p0_persistence_safety_test.dart`、`p0_backup_restore_safety_test.dart`、`restore_security_test.dart`、`snapshot_restore_test.dart`、`store_backup_protection_test.dart`、`data_center_merge_test.dart` | PASS（全量回归） |
| 迁移 | `boot_migration_background_test.dart`、`boot_migration_compute_test.dart`、`model_schema_compat_test.dart`、`p0_data_health_migration_test.dart` | PASS |
| 后台 isolate | `p0_background_executor_test.dart`、`boot_background_tasks_test.dart`、`boot_watchdog_test.dart`、`p0_boot_state_test.dart` | PASS |
| 同步 | `cloud_backup_order_test.dart`、`manual_sync_test.dart`、`webdav_restore_picker_test.dart`、`p0_sync_conflict_test.dart` 等 | PASS |
| 性能 | `perf_index_test.dart`、`perf_compare_test.dart`、`large_ledger_benchmark_test.dart`、`list_perf_invariants_test.dart`、`sync_perf_test.dart`、`ui_animation_perf_test.dart` | PASS |
| 记录逻辑 | `transfer_pending_test.dart`、`undo_arrival_test.dart`、`discount_follows_arrival_test.dart`、AA/RC/权益相关用例 | PASS |

## 3. 未覆盖/无法验证项（明确标记）

| 项目 | 状态 | 原因 |
|---|---|---|
| 真实 Android 设备安装/升级/启动/后台切换 | NOT_VERIFIED | 无真机/模拟器 |
| Android Keystore 原生加解密（真机运行时） | NOT_VERIFIED | 已实现代码 + Dart 桩测试；无 AndroidKeystore 运行时 |
| SQLCipher 页面加密（真机原生库） | NOT_VERIFIED | 已接入依赖 + 迁移器桌面模拟测试；无真机 |
| 不同 Android 版本（8/10/12/14 等） | NOT_VERIFIED | 无设备 |
| 低内存/OOM 真机测试 | NOT_VERIFIED | 无设备；仅有主机 RSS 数据（100k 峰值 443MB） |
| 真机断电/WAL 恢复 | NOT_VERIFIED | 仅文件层与 Linux FFI SQLite 模拟 |
| 云端真实账号端到端备份恢复 | NOT_VERIFIED | 无真实云环境凭据；CloudBase 默认停用 |
| 真实 WebDAV 服务器端到端 | NOT_VERIFIED | 无服务器；仅 MockClient 拒绝校验与既有失败容错测试 |

## 4. 静态检查与构建

- `flutter analyze`：0 error / 0 warning（仅历史 `material.dart` 弃用等 info）。
- `flutter build apk --release`：成功；`aapt` 校验 versionName=1.5.19/versionCode=192、minSdk 24/targetSdk 36；`apksigner` 校验 V2 签名 `CN=iCost`。

| `test/unit/features/credit_cards/bill_history_test.dart`（v1.5.21） | 3 | D2 历史账单逐期口径、删旧流水冻结快照、无账单日/非信用卡返回空 | PASS |
| `test/unit/features/reminders/credit_installment_reminder_test.dart`（v1.5.21） | 7 | D3 还款日提醒与同日去重/开关、D5 分期每期提醒与开关/远分期、F14 配置解析与偏移漂移 | PASS |
| `test/unit/features/backup/backup_diff_range_test.dart`（v1.5.21） | 3 | E1 按账户/账本+日期范围过滤合并、E2 逐条 diff 统计与摘要 | PASS |
| `test/unit/features/import_export/excel_io_test.dart`（v1.5.21） | 2 | E6 中文/特殊字符/空单元格 xlsx 往返、sharedStrings 格式读取 | PASS |
| `test/unit/features/automation/automation_rule_test.dart`（v1.5.21） | 4 | F1/F2 优先级执行与日志、停用/不命中、排序与删除、200 条上限与清空 | PASS |
| `test/unit/core/sync_conflict_retry_test.dart`（v1.5.21） | 4 | F4 三选一冲突处理（云端/合并/本机失败与成功）、F5 退避间隔 30s/2m/10m | PASS |
