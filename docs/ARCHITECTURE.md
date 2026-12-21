# 有数（YouShu）架构说明

> 版本：v1.5.11+184（基于 v1.5.8 源码，承接 P1 重构与 P0 稳定性修复）
> 架构风格：Feature-First + Clean Architecture（渐进式）+ Repository Pattern

## 1. 总览

本次目录架构升级把原来集中在 `lib/ui`（150+ 页面/组件）与 `lib/data`（模型、Store、存储）
的代码，按 **业务功能** 与 **职责层** 迁移到以下分区：

| 分区 | 目录 | 职责 | 依赖方向 |
| --- | --- | --- | --- |
| 应用装配 | `lib/app/` | 入口、启动引导、路由、生命周期、依赖注入、根组件 | App → Features / Core |
| 核心基础设施 | `lib/core/` | 数据库、加密、存储、备份、同步、网络、日志、异常、Isolate、纯工具 | 不依赖任何具体 Feature |
| 数据层 | `lib/data/` | 模型（共享内核）、数据源（含 Store）、Repository、迁移、缓存 | Data → Domain（渐进期以共享模型为中心） |
| 业务功能 | `lib/features/<feature>/` | 页面（presentation）、领域实体/用例（domain）、功能数据（data） | Presentation → Domain；Data → Domain |
| 共享层 | `lib/shared/` | 主题、公共组件、格式化、本地化、通用工具 | Shared 不依赖任何 Feature |

## 2. 启动与运行主链路

```
main.dart
  └─ app/bootstrap/app_bootstrap.dart        平台初始化 + LiquidGlass 预热（3s 超时）+ runApp
      └─ app/app.dart                        IcostApp：主题/语言/锁屏/启动看门狗/生命周期
          ├─ app/router/app_router.dart      深链 ?screen= 路由（RouteNames + 页面装配）
          ├─ app/lifecycle/app_lifecycle_manager.dart  前后台：落盘/同步/回前台锁屏
          ├─ app/app_controller.dart         全局状态入口（800+ 行，已由 P1 拆出领域 Controller）
          │   └─ app/di/dependency_container.dart + bootstrap/dependency_initializer.dart
          │       └─ Repository → Store / StatePersistence（core/storage）
          └─ app/app_shell.dart              底部 5 Tab 外壳
```

启动阶段状态机在 `app/bootstrap/startup_coordinator.dart`（8 个阶段，每阶段 pending / running /
success / failed / recoverable）；只读恢复策略在 `app/bootstrap/startup_recovery.dart`。

## 3. 分层边界

### Presentation（features/*/presentation）
- `pages/`：页面级路由组件；`widgets/`：业务专属组件；`controllers/`：领域控制器
  （AccountController、TransactionController、BudgetController、LedgerController、
  AnalyticsController、AssetController、SettingsController、BenefitController、BackupController）。
- 控制器通过 `core/di/controller_host.dart` 的受控接口访问状态与 Repository，
  不直接管理数据库连接；写操作走 Repository 后调用 `commit()` 统一落盘与通知。

### Domain（features/*/domain）
- 已有实际领域内容按职责迁入：`assets/domain/entities/allocation.dart`、`wishlist.dart`；
  `credit_cards/domain/entities/{cashback,credit_share,rc_rewards}.dart`；
  `categories/domain/usecases/category_suggestions.dart`；
  `analytics/domain/usecases/spike_alert.dart`；
  `automation/domain/usecases/automation.dart`；
  `import_export/domain/usecases/csv_import.dart`；`reminders/domain/entities/todo.dart`。
- **渐进期说明**：核心账本模型（Record / Account / Category / Ledger / IcostState 等）
  仍位于 `data/models/models.dart` 作为共享内核，尚未拆分为各 Feature 的独立实体，
  这是为了避免一次性重写 7 万行成熟业务逻辑造成数据风险（遵循“渐进式迁移优先、数据安全优先”）。

### Data
- `data/models/`：共享模型、自动化规则模型、图标库等。
- `data/datasources/`：`store.dart` 及 15 个 part（账本内存聚合与业务规则），
  `cloudbase.dart`、`webdav.dart`、`remote_config.dart`、`online_rate.dart`、`app_update_client_*`、
  `avatar_*` 等外部数据源。
- `data/repositories/`：10 个 Repository 实现 + 通用 `Repository` 守卫与轻量事务。
- `data/migrations/`：`boot_migration.dart`（后台 isolate 启动迁移）、`schema.dart`
  （模型版本）、`migration_controller.dart`（主线程迁移控制器）。
- `data/cache/`：`record_index.dart`（账单查询索引缓存）。
- `data/data_health.dart`：只读数据健康检查（P0-10）。

### Core
- `core/database/`：SQLite 连接管理（`database_manager.dart`）、平台连接工厂
  （`database_connection*.dart`）、版本常量（`database_version.dart`）、事务锁竞争重试
  （`database_transaction.dart`）。
- `core/security/`：AES-256-GCM 加解密（`encryption_service.dart`）、密钥管理
  （`key_manager*.dart`）、生物识别（`biometric.dart`）。
- `core/storage/`：持久化抽象（`storage_manager.dart`）、JSON 文件存储（`json_storage_*.dart`）、
  路径与导出文件（`file_storage*.dart`）。
- `core/backup/`：导出编码（`backup_service.dart`）、完整性校验（`backup_validator.dart`）、
  恢复校验（`restore_service.dart`）。
- `core/sync/`：同步引擎（`sync_engine.dart`）、冲突判定（`conflict_resolver.dart`）。
- `core/network/`：请求超时配置（`network_client.dart`）、网络状态推断（`network_status.dart`）。
- `core/isolate/`：统一后台执行器（`background_executor.dart`）与 isolate 入口函数
  （`isolate_manager.dart`）。
- `core/errors/`、`core/logging/`、`core/utils/`：统一异常/错误码/映射、脱敏日志与配置、
  金额精度、安全 JSON、日期键、更新与补丁工具。

## 4. 依赖约束执行情况

- `core` 不依赖任何 `features/*`；`shared` 不依赖任何业务模块（已核查无反向 import）。
- 页面不再直接创建数据库连接或写 SQL；SQLite 全部封装在 `core/database/database_manager.dart`。
- 跨模块调用通过 Repository / Controller / Store 公开方法完成，未新增循环依赖
  （`flutter analyze` 0 error / 0 warning）。
- 已知渐进期例外：部分业务页面仍直接读取 `Store`（历史调用面广），
  以及 `core/di/controller_host.dart` 与 `core/backup` 引用共享模型/Repository 类型；
  后续可在不破坏数据兼容的前提下继续收敛。

## 5. P2 增补说明（v1.5.19+192 之后）

- 新增 `core/backup/restore_guard.dart`：恢复/导入的**唯一校验入口**
  （解析 → `BackupValidator.isValidStateShape` → `RestoreService.validateParsed`）。
  WebDAV、云同步、剪贴板导入、快照恢复、`.bak` 恢复全部经此，UI 与 Repository
  不再各自调用 `Exporter.parseAsync` 做恢复。
- `AppController.replaceState` 在整包替换前自动生成快照，所有恢复/导入/合并路径
  共享同一层「误操作可回退」保护。
- 依赖方向未变：`features/presentation → core/backup`、`data/repositories → core/backup`。
- 本轮**未**改动数据库结构、SQLCipher 配置、AES-256-GCM 流程与云同步协议，
  仅修正判定与校验逻辑，详见 `docs/P2_DATABASE_CHANGELOG.md`。
- 待办与验证缺口见 `docs/P2_REMAINING_TASKS.md`、`docs/P2_TEST_REPORT.md`。
