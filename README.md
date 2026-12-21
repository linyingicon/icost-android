# icost-android（有数 YouShu）

> 有数（YouShu）是一款 Flutter 记账 / 个人财务管理应用。当前版本 `1.5.21+194`。

## 项目概览

- **类型**：Flutter App（仅 `android/` / `web/` 平台）
- **版本**：`1.5.21+194`（versionName 1.5.21 / versionCode 194）
- **技术栈**：Flutter 3.50.2 / Dart 3.14.2
- **包名**：`com.youshu.app`（Android namespace `com.icost.icost_flutter`）

## 快速开始

```bash
flutter pub get
flutter run
```

构建 Release APK：

```bash
flutter build apk --release
# 产物：build/app/outputs/flutter-apk/app-release.apk
```

> 注：发布签名密钥（`android/keystore.properties`、`android/app/keystore/*.jks`）已通过 `.gitignore` 排除，仓库中不含真实凭据。本地构建发布版请自行配置签名，格式见 `android/keystore.properties.example`。

## 目录架构（v1.5.11+184）

本项目采用 Feature-First + Clean Architecture（渐进式）+ Repository Pattern 组织：

- `lib/app/`：应用入口、启动引导、路由、生命周期、依赖注入
- `lib/core/`：数据库、加密、存储、备份、同步、日志、异常、Isolate 等基础设施
- `lib/data/`：模型、数据源（含 Store）、Repository、迁移、缓存
- `lib/features/`：18 个业务模块（presentation / domain / data）
- `lib/shared/`：主题、公共组件、格式化、本地化、通用工具

详细文档见 `docs/`：

- [ARCHITECTURE.md](docs/ARCHITECTURE.md)
- [DIRECTORY_STRUCTURE.md](docs/DIRECTORY_STRUCTURE.md)
- [MODULE_DEPENDENCIES.md](docs/MODULE_DEPENDENCIES.md)
- [DATABASE_ARCHITECTURE.md](docs/DATABASE_ARCHITECTURE.md)
- [DATA_MIGRATION.md](docs/DATA_MIGRATION.md)
- [REFACTORING_LOG.md](docs/REFACTORING_LOG.md)（含完整旧→新路径映射表）
- P2 交付文档：`P2_CHANGELOG.md`、`P2_TEST_REPORT.md` 等

## 验证状态

- `flutter analyze`：0 error / 0 warning
- `flutter test`：1534 项全部通过
- Release APK：V2 签名 CN=iCost，构建验证通过
