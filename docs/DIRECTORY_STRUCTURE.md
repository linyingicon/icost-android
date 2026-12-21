# 目录结构说明

## 1. 顶层目录

```
android/             Android 工程与签名配置（未改动）
assets/              现有资源（sample_state.json、图标库，全部保留）
docs/                架构与迁移文档（本次新增）
lib/                 应用源码（按 Feature-First + Clean Architecture 重组）
test/                自动化测试（按 unit / widget / integration / migration / performance 重组）
tool/                版本号维护脚本（保留）
web/                 Web 入口（保留）
```

## 2. lib/ 目录树（目录级）

```
lib/
├── main.dart                          仅调用 app/bootstrap/app_bootstrap.dart
├── app/
│   ├── app.dart                       应用根组件（主题/语言/锁屏/看门狗）
│   ├── app_shell.dart                 底部 5 Tab 外壳
│   ├── app_controller.dart            全局状态入口（含 part app_controller_checks.dart）
│   ├── bootstrap/
│   │   ├── app_bootstrap.dart         平台初始化 + 玻璃预热 + runApp
│   │   ├── startup_coordinator.dart   8 阶段启动状态机
│   │   ├── dependency_initializer.dart 依赖容器初始化入口
│   │   └── startup_recovery.dart      只读恢复策略与兜底状态
│   ├── config/
│   │   ├── app_config.dart            启动超时等应用配置
│   │   └── environment.dart           Web/移动端环境与 screen 深链参数
│   ├── router/
│   │   ├── app_router.dart            深链/预览路由到页面装配
│   │   └── route_names.dart           路由名称常量
│   ├── lifecycle/
│   │   └── app_lifecycle_manager.dart 前后台生命周期处理
│   └── di/
│       └── dependency_container.dart  AppDependencies 容器
├── core/
│   ├── database/                      数据库管理器/连接工厂/版本/事务重试
│   ├── security/                      AES-256-GCM、密钥管理、生物识别
│   ├── storage/                       StatePersistence、JSON 存储、文件路径
│   ├── backup/                        导出、备份校验、恢复校验
│   ├── sync/                          同步引擎、冲突判定
│   ├── network/                       网络超时配置、网络状态追踪
│   ├── logging/                       AppLogger、日志配置与脱敏规则
│   ├── errors/                        异常体系、错误码、异常映射
│   ├── isolate/                       后台执行器、isolate 入口
│   ├── di/                            ControllerHost 控制器受控接口
│   └── utils/                         金额(Money)、安全 JSON、日期键、更新/补丁工具
├── data/
│   ├── models/                        共享数据模型（models.dart 等）
│   ├── datasources/                   Store 与各远程/本地数据源
│   ├── repositories/                  Repository 实现与轻量事务
│   ├── migrations/                    启动迁移、模型 Schema 版本、迁移控制器
│   └── cache/                         记录索引缓存
├── features/                          18 个业务模块（见下表）
└── shared/
    ├── theme/                         app_colors / app_theme / app_dimensions / app_typography
    ├── localization/                  i18n、i18n_ext、localization_manager
    ├── formatters/                    currency/date/number formatter + 统一出口
    ├── widgets/                       common、app_widgets、app_card、avatar_image
    │   ├── cards/ charts/ dialogs/ forms/ lists/
    └── utils/                         responsive 等通用工具
```

## 3. features/ 模块清单

| 模块 | 页面（pages） | 控制器/领域内容 |
| --- | --- | --- |
| `aa` | aa_page | — |
| `accounts` | accounts_page（含 4 个 part）、account_page、hidden_accounts_page、bank_picker_page、brand_picker_page | AccountController、account_picker 组件 |
| `analytics` | charts_page、chart_manage_page、financial_health_page、net_trend_page、currency_net_worth_page、cashflow_page、report_card_page、tag_stats_page | AnalyticsController、spike_alert 用例、report_share 数据源 |
| `assets` | assets_page、savings_page、saving_plan_form_page、saving_setting_page、receivable_page、wishlist_page、xborder_pnl_page | AssetController、allocation/wishlist 实体 |
| `automation` | recurring_page、arrivals_page、tracking_page、claim_setup、subscription_page | automation 用例（周期/到账/订阅规则） |
| `backup_sync` | backup_page、backup_picker、backup_sync_page、cloud_login_page、cloud_sync_tab、sync_page、health_page、register_page | BackupController、wechat_auth 数据源 |
| `benefits` | benefit_pages（含 8 个 part）、rc_reward_breakdown_page | BenefitController |
| `budgets` | budget_page、budget_setting_page | BudgetController |
| `categories` | categories_page、category_edit_page、category_move_page、icon_picker_page | category_suggestions 用例 |
| `credit_cards` | credit_manager_page | CreditController 逻辑在 store/domain、quick_repay 与 rc_bill_actions 组件、cashback/credit_share/rc_rewards 实体 |
| `dashboard` | review_page | — |
| `import_export` | data_center_page、csv_import_page | csv_import 用例 |
| `installments` | installment_detail_page、installment_form_page | — |
| `investments` | stock_page | stock 数据源码 |
| `ledgers` | ledgers_page | LedgerController |
| `records` | bills_page、editor_page、record_detail_page（含 2 part）、category_bills_page、template_page、tags_page、combo_page、more_booking_page | TransactionController、record_face 组件 |
| `reminders` | reminder_page、todo_page | todo 实体、notify 本地通知数据源 |
| `settings` | about/appearance/check_update/currency/language/lock/password/profile/profile_sheet/system/time 等页面 | SettingsController |

## 4. test/ 目录结构

```
test/
├── source_reader.dart          测试源码读取辅助（读取文件及其 part）
├── fixtures/                   既有二进制/JSON 测试夹具
├── unit/
│   ├── core/                   异常、日志、安全 JSON、金额、后台执行器等
│   ├── features/               按业务模块划分的单元测试（accounts/assets/benefits/credit_cards/...）
│   └── shared/                 共享层逻辑测试
├── widget/
│   └── <feature>/              按业务模块划分的 Widget 测试（含 shared）
├── integration/
│   ├── startup/                启动、看门狗、深链、首装等
│   ├── database/               持久化、写入一致性、备份保护、P0 持久化测试
│   ├── backup/                 备份/恢复/快照安全
│   └── sync/                   云同步、WebDAV、多设备、冲突
├── migration/                  JSON 历史兼容与迁移测试
└── performance/                性能与索引不变量测试
```
