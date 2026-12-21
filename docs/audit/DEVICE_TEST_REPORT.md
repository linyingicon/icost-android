# 有数 App 设备兼容与稳定性测试报告

- 版本：v1.5.17+190（Android minSdk 24 / targetSdk 36，来源：v1.5.17 Release APK `aapt dump badging` 与 Gradle 配置）
- **重要：当前环境没有 Android 真机、没有模拟器（无 adb 设备），无法执行真实 Android 版本矩阵、低内存、Keystore、真机 SQLCipher 与后台切换测试。所有真机项均标记 `NOT_VERIFIED`，未伪造结果。**

## 1. 已执行的替代验证（主机 / 自动化）

| 项 | 状态 | 证据 |
|---|---|---|
| 单元/组件/集成回归 | PASS | `flutter test --reporter expanded` 1430 个用例全部通过（见 `TEST_COVERAGE.md`） |
| 启动/看门狗/后台任务 | PASS | `test/integration/startup/*`（引导状态、看门狗、快照扫描）通过 |
| 异常退出（遗留 `.tmp`、主文件截断） | PASS（模拟） | `stability_audit_test.dart`：遗留半截 `.tmp` 不影响主文件；截断主文件自动回退 `.bak` |
| 连续启动 | PASS（模拟） | 连续 30 次加载同一数据全部成功、条数一致 |
| 长时间运行（保存/读取循环） | PASS（模拟） | 连续 40 次保存+读取循环数据完整、无异常累积 |
| 断网 | PASS（请求层） | `WebDavClient` 连接 `127.0.0.1:1` 上传/下载返回 `ok=false` 与提示文本，不抛未捕获异常 |
| 损坏/空数据边界 | PASS | 空文件与垃圾内容进入损坏保护（不当作空账本覆盖）；原文件保留 |
| Android 清单/构建 | PASS（工程层） | `flutter build apk --release` 成功（88.3MB，versionCode=190，versionName=1.5.17）；`aapt` 校验 minSdk 24/targetSdk 36；`apksigner` 校验 V2 签名 `CN=iCost` |
| 明文 SQLite → SQLCipher 迁移逻辑 | PASS（桌面模拟） | `sqlcipher_migration_test.dart` 验证拷贝/回滚/原库保留（Linux 普通 SQLite 模拟目标库） |
| Android Keystore 封装/解封逻辑 | PASS（桩测试） | `keystore_key_wrap_test.dart` 注入模拟通道验证 `YSK2:` 往返/升级/失败保护；原生 KeyStore 代码仅编译验证 |
| Android 4 个版本真机矩阵 | NOT_VERIFIED | 无真机/模拟器 |
| 低内存环境（低 RAM 设备/OOM） | NOT_VERIFIED | 无设备；主机 100k 条测试 RSS 峰值约 443MB，提示需真机验证 |
| Android Keystore（原生运行时） | NOT_VERIFIED | 已实现代码与 Dart 侧桩测试，无真机运行 AndroidKeyStore |
| SQLCipher（Android 原生库/页面加密） | NOT_VERIFIED | 已接入依赖与迁移逻辑，无真机验证 SQLCipher 打开/迁移/性能 |
| 后台恢复/前后台切换 | NOT_VERIFIED | 无设备；仅代码审计：`WidgetsBindingObserver`/启动补记、`_ensureAutoArrivalTimer` 逻辑存在 |
| 真机异常退出/断电恢复（SQLite WAL） | NOT_VERIFIED | 无设备；仅 Linux FFI SQLite 测试与文件层模拟 |
| 真机长时间稳定性/内存泄漏 | NOT_VERIFIED | 无设备；仅主机短时压力测试 |

## 2. 设备兼容配置检查

- `android/app/build.gradle.kts`：`applicationId = "com.youshu.app"`、`compileSdk = 37`、`minSdk = flutter.minSdkVersion`（构建产物为 24）、`targetSdk = flutter.targetSdkVersion`（构建产物为 36）、Java 17。
- 新增依赖 `sqflite_sqlcipher ^3.4.1`（含 `sqlcipher-android:4.10.0@aar`），Release APK 体积 73.2MB → 88.3MB（主要来自三种 ABI 的原生 SQLCipher 库）。
- 权限：INTERNET、ACCESS_NETWORK_STATE、POST_NOTIFICATIONS、RECEIVE_BOOT_COMPLETED、REQUEST_INSTALL_PACKAGES、USE_BIOMETRIC。
- 清单安全：`allowBackup="false"`、`fullBackupContent="false"`；FileProvider `exported="false"`；通知 receiver `exported="false"`。
- 签名：Release 使用 `android/keystore.properties` 配置的 `icost.jks`（V2 签名证书 `CN=iCost`）；未做真机安装/升级覆盖验证（`NOT_VERIFIED`）。

## 3. 发布前必须补做的真机验证清单

1. Android 8/10/12/14（至少覆盖 minSdk 24 与 targetSdk 36）安装、覆盖升级、冷启动、杀进程恢复。
2. 真机 AndroidKeyStore：首次生成 `YSK2:`、旧明文密钥升级、卸载重装/系统备份恢复、解封失败只读保护。
3. 真机 SQLCipher：全新安装、旧明文库首次迁移（保留 `.plain-legacy-*`）、大账本打开/保存耗时、WAL/锁竞争/断电恢复。
4. 低内存设备（2–4GB RAM）导入 1 万/5 万条账单，观察冷启动、保存、页面切换与 OOM。
5. 生物识别/锁屏、后台切回、通知权限（Android 13+）、WebDAV/云同步在断网/弱网下的行为。
