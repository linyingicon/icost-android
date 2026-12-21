# 模块依赖关系说明

## 1. 允许的依赖方向

```
app ──────────────► features（路由装配/控制器） ──────► core（数据库/存储/同步/日志...）
 │                         │                              ▲
 │                         ▼                              │
 └────────────► shared ◄───┴──────────► data（模型/仓储/数据源）
```

- Presentation（`features/*/presentation`）→ Domain / Repository / Core / Shared。
- Data（`features/*/data`、`data/`）→ 共享模型、Core 工具。
- Domain 用例只使用纯 Dart 模型与工具，不依赖 Flutter UI 或 SQLite。
- Core 与 Shared 不依赖任何业务 Feature。

## 2. 关键依赖路径

| 起点 | 路径 | 说明 |
| --- | --- | --- |
| `main.dart` | → `app/bootstrap/app_bootstrap.dart` → `app/app.dart` | 入口只做引导 |
| `app/app.dart` | → `app_router` / `lifecycle` / `app_controller` / `shared` | 根组件装配 |
| `features/*/presentation/controllers` | → `core/di/controller_host.dart` → `data/repositories/*` → `data/datasources/store.dart` | 写操作统一经 Repository 后 `commit()` |
| `core/sync/sync_engine.dart` | → `data/datasources/{cloudbase,webdav}.dart`、`core/backup/backup_service.dart`、`core/network/*`、`core/sync/conflict_resolver.dart` | 同步不直接触碰 UI |
| `features/backup_sync/presentation/controllers/backup_controller.dart` | → `core/backup/{restore_service,backup_service}`、`data/repositories/backup_repository.dart`、`core/isolate/background_executor.dart` | 恢复前校验 + 后台解析 |
| `core/database/database_manager.dart` | → `core/database/{database_version,database_transaction}`、`core/isolate/isolate_manager.dart`、`core/security/{encryption_service,key_manager}` | SQLite 与加解密基础层 |
| `data/datasources/store*.dart` | → `core/utils/{money,date_keys}`、`data/models/*`、`data/cache/record_index.dart` | 账本规则聚合 |
| `shared/widgets/*` | → `shared/theme`、`shared/localization` | 不反向依赖 features |

## 3. 循环依赖核查

- 使用 `flutter analyze` 全量检查：**0 error / 0 warning**。
- 目录级依赖方向均由 import 指向更底层模块；`core`、`shared` 没有任何 import 指向 `features/`。
- 验证命令：`grep -rn "package:youshu_app/features" lib/core lib/shared` → 无输出。

## 4. 渐进式迁移保留的耦合点

1. **Store 聚合**：原有 `Store` 为单一 library（15 个 part），承载跨模块账本规则
   （账户/账单/周期/到账/权益/RC/跨境/AA/预算等）。本次保持原样整体迁入
   `data/datasources/`，避免拆分导致规则断层；各 Feature 通过公开 Store 方法与
   Repository 访问，不直接调用底层数据库。
2. **共享模型**：`IcostState` / `Record` / `Account` 等仍由 `data/models/models.dart` 提供，
   被 Store、Repository、Controller、UI 共同使用；待领域边界稳定后再按 Feature 拆实体。
3. **历史页面直接读 Store**：部分页面仍通过 `controller.store` 读取聚合结果，
   本轮不重写成熟 UI 逻辑。
4. **ControllerHost**：位于 `core/di/`，引用共享模型与 Repository 类型，
   是为了保持“app → core → data”单向引用同时不引入 features 反向依赖；
   后续可把接口上移到独立 contract 包/目录。
