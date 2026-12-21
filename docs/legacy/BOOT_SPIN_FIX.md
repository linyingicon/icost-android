# 有数 v1.3.9 启动无限转圈修复记录

基于用户提供的 `youshu-v1.3.9-source.zip` 修改。

## 本轮修复

1. `lib/data/storage/json_store_io.dart`
   - 旧 JSON 冷启动的 AES-GCM 解密、JSON 解析继续只在后台 isolate 执行。
   - 删除 isolate 启动失败/超时后回退到主 isolate 同步解密和解析的逻辑。大账本同步解析会阻塞 Flutter 事件循环，使启动动画、6 秒看门狗和跳过加载按钮全部无法响应，是无限转圈的重要根因。
   - isolate 失败时返回读取失败，由现有 `.bak` 回退流程处理；不删除、不覆盖原主文件和备份。
   - 启动错误诊断改为异步读取文件，避免损坏/密钥异常分支再次同步读取大文件。

2. `lib/data/storage/state_store_io.dart`
   - SQLite 打开操作缓存 in-flight Future；并发调用共享同一次 `openDatabase()`，避免 `_db` 尚未赋值时重复打开同一数据库。
   - 数据库重建/重置时同步清理打开 Future 缓存。
   - 删除 SQLite payload 解析 helper 的主 isolate 同步回退，改为后台 isolate + 30 秒超时。

## 数据保护

- 不删除 `icost_state.json`、`.bak`、`.daily`、密钥文件或现有 SQLite 数据库。
- 不重置账本，不改动用户数据结构、云同步协议或加密格式。
- isolate 失败时优先按现有备份/只读保护流程处理，不以空状态覆盖旧数据。

## 验证状态

- 已检查修改位置及 ZIP 文件结构完整性。
- 当前工作环境没有 Flutter/Dart SDK，无法运行 `dart format`、`flutter analyze`、`flutter test` 或构建 Android APK / iOS IPA。
- 需要在 Flutter 3.41+ 环境执行：

```bash
flutter pub get
dart format lib/data/storage/json_store_io.dart lib/data/storage/state_store_io.dart
flutter analyze
flutter test
flutter build apk --release
```

- 真机重点回归：大账本首次启动、旧 JSON + `.bak` 回退、SQLite 已有数据启动、SQLite 打开失败、后台 isolate 不可用/超时、启动 6 秒看门狗、正常保存及重启。
