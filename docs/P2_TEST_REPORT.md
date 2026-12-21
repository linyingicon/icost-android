# 有数（YouShu）P2 测试报告

- 日期：2026-12-20
- 版本：v1.5.21+194
- 环境：Flutter 3.50.2（`/opt/flutter`），Android SDK `/opt/android-sdk`，Gradle 9.5.0（本地分发包）
- 结论：**`flutter analyze` 0 error / 0 warning（仅历史 info 弃用提示）；全量 `flutter test` 1493 项全部通过；Release APK 构建成功并通过签名/版本校验。**

## 1. 自动化验证结果

| 命令 | 结果 | 说明 |
|---|---|---|
| `flutter analyze` | PASS | 无 error / warning；仅 `material.dart` 等历史 info 级弃用提示 |
| `flutter test --reporter compact` | PASS | **1493 项全部通过**（上一基线 1471 项 + 本轮新增 22 项） |
| `flutter build apk --release` | PASS | 产物 91,933,610 字节 |
| `aapt dump badging` | PASS | `package: name='com.youshu.app' versionCode='194' versionName='1.5.21'`，application-label='有数' |
| `apksigner verify --print-certs` | PASS | V2 签名 `CN=iCost, OU=iCost, O=iCost, L=Beijing, ST=Beijing, C=CN`，SHA-256 `5cf70376…efc87d` |

> 构建时临时将 `android/local.properties` 的 `sdk.dir` 指向 `/opt/android-sdk` 并将 Gradle Wrapper 指向本地 `gradle-9.5.0-bin.zip` 以离线构建；构建完成后两处配置均已还原为原值（`/workspace/sdk/android-sdk`、官方 `distributionUrl`）。

## 2. 本轮新增测试（6 个文件，22 项）

| 测试文件 | 项数 | 覆盖 |
|---|---|---|
| `test/unit/features/credit_cards/bill_history_test.dart` | 3 | D2：逐期口径与 `creditStatement` 一致；删旧流水后历史账单金额冻结；无账单日/非信用卡返回空 |
| `test/unit/features/reminders/credit_installment_reminder_test.dart` | 7 | D3：还款日前一天提醒、同日去重、无欠款/非临近/开关关闭不提醒；D5：次日到期提醒、开关关闭不提醒、远分期不提醒；F14：每日/每月提醒配置解析与钳制、时区偏移变化判定 |
| `test/unit/features/backup/backup_diff_range_test.dart` | 3 | E1：按账户过滤、按账本+日期范围合并、只增不删；E2：按 id 统计新增/缺失/变更并生成摘要 |
| `test/unit/features/import_export/excel_io_test.dart` | 2 | E6：中文/特殊字符/空单元格 xlsx 往返一致；读取 sharedStrings 格式（Excel/WPS 常见） |
| `test/unit/features/automation/automation_rule_test.dart` | 4 | F1/F2：按优先级执行改分类/加标签/排除统计并落日志；停用/条件不命中不执行不记日志；上移下移重排与删除；日志最多 200 条并可清空 |
| `test/unit/core/sync_conflict_retry_test.dart` | 4 | F4：采用云端覆盖并清冲突、合并双方保留两边账单、保留本机上传失败保留冲突/成功清除；F5：退避间隔 30s/2m/10m 共 3 次 |

## 3. 本轮修复的测试暴露问题

| 问题 | 原因 | 修复 |
|---|---|---|
| `setAutomationRule` 抛 `Cannot add to an unmodifiable list` | 规则列表缺失时 `_ruleMaps()` 返回 `const []` | 改为返回可增长列表 |
| 同 id 更新仅传 `enabled` 时条件/动作被清空 | `setAutomationRule` 直接以入参整体覆盖 | 同 id 更新改为与旧规则字段合并 |
| 提醒测试中 `commit()` 后旧 `Store` 引用失效 | `commit()` 会重建 `Store` 实例 | 测试改为每次从 `c.store!` 重新获取 |

## 4. 未覆盖 / NOT_VERIFIED（环境限制，与历史一致）

| 项目 | 状态 | 原因 |
|---|---|---|
| 真实 Android 设备安装/升级/启动/后台切换 | NOT_VERIFIED | 无真机/模拟器 |
| Android Keystore / SQLCipher 原生运行时 | NOT_VERIFIED | 无设备，仅有主机模拟/桩测试 |
| 真实 WebDAV / 云端账号端到端备份恢复 | NOT_VERIFIED | 无真实服务器与凭据 |
| Excel 复杂样式 / 多 sheet / 公式 | NOT_VERIFIED | 手写最小 OOXML 仅支持单表文本/数值，非账单场景需求 |
| 低内存 / OOM / 断电 WAL 恢复真机复现 | NOT_VERIFIED | 无设备；仅有主机基准与文件层测试 |
