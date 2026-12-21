# 有数 SQLite 本地存储迁移说明

## 本次改动

- 移动端本地状态容器切换为 `youshu.db`；Web 继续使用原 localStorage JSON 存储。
- 首次启动时先读取旧 `icost_state.json`，沿用原 `icost_data.key` 和 AES-256-GCM 解密逻辑，再将完整 `IcostState.toJson()` 写入 SQLite。
- SQLite 中 `app_state.payload`、备份快照的 payload 使用现有 AES-256-GCM 加密；SHA-256 用于迁移回读和载荷完整性校验。
- 保留 `icost_state.json`、`.bak`、`.daily` 和旧密钥，不在迁移时删除或改写它们。
- `app_state` 是第一阶段唯一权威数据源；`records/accounts/categories/tags/ledgers/budgets/categoryBudget` 投影表及索引用于后续逐步迁移查询，不改变现有 Store 和 JSON 云同步协议。
- 数据写入通过串行 Future 队列执行；备份快照、自动保存、恢复、重置均使用兼容接口。

## 数据兼容原则

完整 JSON 原样保留未知字段和扩展字段。金额继续按现有数据语义存储，不统一乘 100；多币种和积分的小数精度不做舍入。云同步、导入导出仍然使用 `Exporter.json` / `Exporter.parse`，不上传 SQLite 文件。

## 安全边界

当前实现是“SQLite + AES-256-GCM 加密 payload”，不是 SQLCipher 数据库页级加密。表结构、索引及部分元数据仍可从数据库文件读取；业务 JSON payload 和快照内容是密文。若产品要求数据库文件整体不可读，需要后续切换到经过 Android/iOS 真机验证的 SQLCipher 驱动，并增加密钥在 Android Keystore / iOS Keychain 的包装存储；本次没有伪称已完成这两项。

## 验证

在具备 Flutter SDK 的环境执行：

```bash
flutter pub get
flutter analyze
flutter test
```

再用测试设备验证：首次从旧 JSON 迁移、迁移中断重启、旧主文件损坏但 `.bak` 可用、数据库载荷校验失败回退、每日快照恢复、`.bak` 恢复、清空重启、云同步导入导出。当前执行环境没有 Flutter/Dart SDK，故不能声称已经完成编译、测试或真机迁移验证。
