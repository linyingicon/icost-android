# 有数 App 安全审计报告（第三部分）

- 审计对象：有数 Flutter 项目 v1.5.17+190（续修 v1.5.16+189 审计未修复项）
- 审计日期：2026-12-19
- 审计方式：源码静态审计 + 本地自动化测试（`flutter test`）+ `flutter analyze` + Release APK 构建校验；**未进行真实 Android 设备/模拟器测试**
- 测试环境限制：当前沙箱无 Android 真机、无模拟器、无 Android Keystore 运行时，因此 Android Keystore 真机封装/解封、系统备份行为、真机 SQLCipher 与真机数据库行为只能标记 `NOT_VERIFIED`，未伪造测试结果；对应 Dart 逻辑使用注入桩/桌面 SQLite 做了等价流程测试。

## 1. 状态总览

| 检查项 | 状态 | 结论 |
|---|---|---|
| SQLCipher 真实落地 | **PASS（代码+Linux 测试）/ NOT_VERIFIED（真机）** | 已引入 `sqflite_sqlcipher ^3.4.1`（`net.zetetic:sqlcipher-android:4.10.0@aar`）；Android 上以主密钥经 HMAC-SHA256 派生的页面密钥打开 SQLCipher；历史明文 SQLite 原位迁移为加密库（原库重命名为 `.plain-legacy-*` 保留），迁移失败降级明文打开不删库 |
| 数据库内明文敏感数据 | **PASS** | 主 payload、快照均为 `YSC1:` 密文；v4 已移除从未写入的空投影表；SQLCipher 加密数据库页；FFI 测试检索 DB 原始文件无明文备注/账户名 |
| 数据库密钥生成 | **PASS** | 32 字节（256-bit）使用 `Random.secure()` 生成，base64 存储；每次首次启动生成且不重复 |
| 数据库密钥保存 | **PASS（代码+模拟测试）/ NOT_VERIFIED（真机 Keystore）** | 新增 `YSK2:` 封装格式：Android 上由 `AndroidKeyStore` 不可导出 AES-256-GCM 密钥通过 MethodChannel 封装/解封数据密钥（`MainActivity.kt` + `SecureKeyWrapper`）；旧明文密钥文件首读无感升级；Keystore 不可用环境回退明文密钥文件兼容；解封失败直接报错且**不覆盖原密钥/数据** |
| Android Keystore 使用 | **PASS（代码+注入桩测试）/ NOT_VERIFIED（真机）** | `lib/core/security/secure_key_wrapper.dart`（`MethodChannel('com.youshu.app/secure_key')`）+ `android/app/src/main/kotlin/com/icost/icost_flutter/MainActivity.kt`（`AndroidKeyStore` `AES/GCM/NoPadding`）；单测验证 YSK2 落盘往返、旧明文升级、解封失败保护、非法密钥不覆盖、无 Keystore 环境回退 |
| AES-256-GCM 实现 | **PASS** | `pointycastle` `GCMBlockCipher(AESEngine())`，256-bit key、96-bit 随机 nonce、128-bit tag；每次加密独立 nonce；错误密钥/篡改/截断均认证失败返回 null；旧未压缩 YSC1 与旧明文 JSON 均可读 |
| 密钥/敏感信息日志泄露 | **PASS（代码层）** | `AppLogger` 对密码/token/Authorization/中文密钥脱敏；已修复 `developer.log` 把未脱敏原始 `error` 对象外传的问题；导出备份清除 PIN/密码/云同步与 WebDAV 凭据（测试覆盖） |
| 本地备份加密 | **PASS** | 主文件、`.bak`、每日快照写盘均为 AES-256-GCM 密文；篡改/错误密钥无法读取 |
| 云端/导出备份加密 | **PASS（机制）/ 兼容明文默认** | 新增 `YSBK1:` 客户端加密备份：PBKDF2-HMAC-SHA256（60000 次、随机盐 16B）+ gzip + AES-256-GCM；设置本机「备份密码」后 JSON 导出、WebDAV/CloudBase 上传自动加密（后台 isolate 执行），导入/云恢复自动尝试本机密码或弹窗输入；旧明文备份保持兼容；导出/同步包清除 `backupPass`/PIN 等本机凭据 |
| Android 系统自动备份 | **PASS（代码层）/ NOT_VERIFIED（设备）** | 已在 `AndroidManifest.xml` 增加 `android:allowBackup="false"` 与 `android:fullBackupContent="false"`，避免系统备份同时带走密文与明文密钥文件；未在真机验证系统备份行为 |
| 网络传输安全 | **PASS（代码+Mock 测试）/ NOT_VERIFIED（真实服务器）** | WebDAV 强制 HTTPS：公众 HTTP 地址在配置层 `WebDavConfig.securityError` 与方法层（test/upload/list/download/ensureFolder）双重拒绝且不发请求；仅 localhost/127.0.0.1/::1/局域网段/`.local`/`.lan` 放行 HTTP；无协议自动补 https；CloudBase 走 HTTPS；证书固定仍为 `NOT_IMPLEMENTED` |
| 应用锁/生物识别 | **PARTIAL** | 使用 `local_auth`；PIN/开关存于加密 payload 内，备份导出会清空；设备生物识别与锁屏流程未真机验证（**NOT_VERIFIED**） |
| 应用内更新安全 | **PARTIAL** | 使用 HTTPS 更新通道；APK 由系统安装器校验签名；未见独立签名指纹/哈希强校验代码 |

## 2. 关键实现证据

- 加密服务：`lib/core/security/encryption_service.dart`
  - `DataCipher.seal`：gzip(UTF-8 JSON) → AES-256-GCM → `YSC1:` + base64(nonce[12] + ciphertext + tag[16])。
  - `DataCipher.deriveSubkey(base64Key, purpose)`：HMAC-SHA256 派生用途隔离子密钥（SQLCipher 页面密钥 `youshu-sqlcipher-v1`）。
  - `DataCipher.open`：先解密，再按 gzip 魔数 `0x1f 0x8b` 判断是否解压；老版本未压缩 YSC1 密文自动走 UTF-8 解码；老明文 JSON 原样返回。
- 密钥管理：`lib/core/security/key_manager_io.dart`、`secure_key_wrapper.dart`
  - 密钥文件位于 `getApplicationSupportDirectory()/icost_data.key`；异步 `loadOrCreateDataKeyAsync` 在 Android 上优先使用 `YSK2:` Keystore 封装；封装/解封失败抛错并保留原文件，绝不生成新密钥覆盖。
  - 帧格式：`YSK2:` + base64(wrapped)；原生侧 GCM 输出 `base64(1B ivLen + iv + ciphertext+tag)`；KeyStore alias `icost_data_key_wrap_v1`。
- SQLite 容器：`lib/core/database/database_manager.dart`、`sqlite_encryption_migration.dart`
  - Android 上 `sqlcipher.openDatabase(path, password: dbPassword)`；`migratePlainSqliteToEncrypted` 通过 `ATTACH DATABASE ... KEY ''` 拷贝 schema/数据/索引/`user_version` 到临时加密库并原子换入，原库保留 `.plain-legacy-<ts>`；失败清理临时文件、原库不变、降级明文打开。
  - `app_state.payload`、`backup_snapshots.payload` 只存密文；`payload_hash` 为明文 SHA-256，用于完整性校验。
- 加密备份：`lib/core/backup/backup_cipher.dart`、`backup_service.dart`
  - `YSBK1:` + base64(salt[16] + nonce[12] + ciphertext + tag[16])；PBKDF2-HMAC-SHA256 60000 次派生 32B 密钥；后台 isolate 帮助函数 `sealBackupTextAsync` / `openBackupTextAsync` / `Exporter.decodeAsync`。
- WebDAV 传输：`lib/data/datasources/webdav.dart`、`lib/core/sync/sync_engine.dart`、`sync_page.dart`
  - `WebDavConfig.securityError` 统一校验；客户端各方法入口短路；自动同步开关与手动同步前置拦截。
- 日志与清单：`lib/core/logging/app_logger.dart`、`android/app/src/main/AndroidManifest.xml`。

## 3. 本轮修复（续 v1.5.16 遗留）

1. **[已修复，高风险] 密钥未使用 Android Keystore** → `YSK2:` Keystore 封装 + 旧密钥无感升级 + 失败保留原文件；Dart 侧 5 项测试通过，真机 `NOT_VERIFIED`。
2. **[已修复，高风险] SQLite 页面/结构明文** → 接入 SQLCipher，页面密钥由主密钥派生（不直接复用主密钥），历史明文库安全迁移并保留原库备份；迁移器 4 项测试通过，真机 `NOT_VERIFIED`。
3. **[已修复，中风险] WebDAV 允许 HTTP + Basic 明文** → 公众地址 HTTP 拒绝且零请求，仅本机/局域网放行；2 项测试通过。
4. **[已修复，中风险] 导出/云端备份为明文 JSON** → `YSBK1:` 密码加密备份并接入导出/云同步/恢复；6 项测试通过。
5. **[已修复，低/结构风险] 预留投影表为空壳且含 raw_json 明文风险** → schema v4 迁移移除 7 张空投影表，并有 v3→v4 升级测试。
6. **[保留，未真机验证]** 证书固定未实现；应用内更新独立签名指纹/哈希强校验未实现；锁屏/生物识别与真机 Keystore/SQLCipher 行为 `NOT_VERIFIED`。

## 4. 测试证据

- `test/security/security_audit_test.dart`（8 项）：密钥长度/随机性、YSC1 随机 nonce 往返、错误密钥/篡改/截断认证失败、历史未压缩 YSC1 兼容、旧明文兼容、日志脱敏、导出凭据清除。
- `test/security/keystore_key_wrap_test.dart`（5 项）：YSK2 封装落盘往返、旧明文密钥自动升级、解封失败保护原文件、非法密钥不覆盖、无 Keystore 回退明文兼容。
- `test/security/webdav_https_test.dart`（2 项）：HTTPS/本机/局域网判定；公众 HTTP 下客户端所有方法拒绝且零网络请求。
- `test/security/encrypted_backup_test.dart`（6 项）：YSBK1 往返/随机盐、错误密码/篡改/截断拒绝、导出不含凭据、备份密码加密导出与错误密码拒绝导入、独立密码导出、旧明文兼容、云端加密备份恢复密码校验。
- `test/integration/database/sqlcipher_migration_test.dart`（4 项）：子密钥派生稳定/用途隔离（64 hex）、明文 SQLite 迁移后表/数据/索引/user_version 完整且原库字节保留、失败回滚清理、非明文/不存在跳过。
- `test/integration/database/sqlite_store_audit_test.dart`（8 项）：DB 文件无明文、篡改保护、快照 hash、v1→v4 升级、v3→v4 清理投影表且数据保留、旧 JSON 迁移等。
- 全量 `flutter test --reporter expanded`：**1430 个用例全部通过**；`flutter analyze` 0 error / 0 warning；Release APK 构建成功（versionCode=190，签名 CN=iCost）。
