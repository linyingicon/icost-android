# 有数 App 备份恢复测试报告

- 版本：v1.5.17+190
- 测试均使用独立临时目录；不读取或覆盖用户真实账本。

## 1. 测试矩阵

| 场景 | 状态 | 证据/结果 |
|---|---|---|
| 完整备份（保存 + 每日快照） | **PASS** | `backup_restore_audit_test.dart`：保存 5 条 → 生成 `2026-12-01` 快照 → 主文件与快照均为 `YSC1:` 密文 → 重新加载/读取快照条数 5、金额一致 |
| 加密备份（本地） | **PASS（本地）** | 主文件、`.bak`、每日快照均 AES-256-GCM 加密；错误密钥无法解密（返回损坏保护） |
| 导出/云端加密备份 | **PASS（机制+测试）/ NOT_VERIFIED（真实云）** | 新增 `YSBK1:` 密码加密：PBKDF2-HMAC-SHA256(60000, salt16) + gzip + AES-256-GCM；设置本机备份密码后 JSON 导出、WebDAV/CloudBase 上传自动加密，后台 isolate 执行；导入/云恢复自动尝试本机密码、失败弹窗输入；错误密码/篡改/截断拒绝；旧明文备份兼容；导出/同步包清除 `backupPass`、PIN、云凭据（`encrypted_backup_test.dart` 6 项） |
| 备份完整性校验 | **PASS** | `BackupValidator` 校验 JSON 对象 + `records` 数组 + 关键集合类型；SQLite 快照额外校验 `payload_hash`；篡改快照密文后 `readSnapshotTextAsync` 返回 null，拒绝恢复 |
| 损坏文件 | **PASS** | 非法 JSON / 缺 `records` / 类型错误 / 篡改密文均被拒绝；`importJsonText` 返回 false 且当前账本未变；加密备份密码错误提示明确且不改数据 |
| 恢复中断/校验失败 | **PASS** | 恢复前先校验并在解析失败/校验失败时提前返回；恢复前尝试保留当前快照（`_preserveCurrentBeforeRestore`）；`RestoreService` 拒绝高于当前模型版本的备份与结构缺失备份 |
| 历史版本恢复 | **PASS** | 旧版明文备份（无新字段、带未知字段）可解析并恢复，未知字段保留；恢复保留本机锁屏凭据（`keepSecurity`） |
| 恢复前后账本对比 | **PASS** | 快照恢复前后记录数/金额合计一致；`JsonStoreFile` 恢复回滚点可读回旧数据 |
| 恢复前自动留副本 | **PASS（代码路径）** | `BackupController` 在 `replaceState` 前调用 `createSnapshot`/`snapshotAsync`；测试验证快照作为回滚点可独立读取 |
| 恢复中断（进程被杀） | **PARTIAL / NOT_VERIFIED（真机）** | 写入侧 `.tmp` + rename 原子写、中断后主文件可回退 `.bak`（`stability_audit_test.dart` 模拟截断/遗留 tmp 均通过）；恢复替换过程本身无法在无真机下模拟进程强杀 |
| 本地 `.bak` / `.daily` 历史恢复 | **PASS** | `snapshot_restore_test.dart`、`store_backup_protection_test.dart` 等既有测试通过；损坏主文件不覆盖唯一完好 `.bak` |
| SQLite 快照恢复 | **PASS** | `sqlite_store_audit_test.dart`：快照生成、hash 校验、篡改拒绝；`p0_persistence_safety_test.dart` 统计快照保留最近 7 份 |
| 云端/WebDAV 备份恢复 | **PASS（解析/密码逻辑）/ NOT_VERIFIED（真实服务器）** | 解析失败/空包不会覆盖本地（`applyRemoteIfNewer` 校验并保留锁屏/云凭据）；加密远端自动使用本机备份密码解密（`encrypted_backup_test.dart` 覆盖无密码跳过、有密码覆盖成功）；网络失败返回失败结果不崩溃；WebDAV 强制 HTTPS（仅本机/局域网放行 HTTP） |

## 2. 已知风险与限制

1. 未设置「备份密码」时导出/云端备份仍为明文 JSON（已清除 PIN、云密码、WebDAV 密码等本机凭据），以保持与旧备份/跨设备恢复流程兼容；界面提供设置入口并在未设置时提示设置密码；设置后自动加密。
2. 恢复替换是内存替换后异步落盘；若真机在恢复瞬间被系统强杀，最坏情况依赖恢复前自动快照/旧 `.bak` 回滚（`NOT_VERIFIED`）。
3. SQLite 快照被篡改时 `readBackupTextAsync` 返回 null（不会自动尝试更早快照），提示备份损坏，不覆盖当前数据。
4. 真实云端账号/WebDAV 服务器与真机后台恢复流程未做端到端验证（`NOT_VERIFIED`）。

## 3. 结论

本地备份/快照/恢复校验链路、`YSBK1:` 加密导出与云上传加密逻辑测试全部通过；损坏、篡改、错误密钥/密码、版本不兼容均拒绝且不修改当前数据。真机恢复中断与云端端到端恢复标记 `NOT_VERIFIED`。
