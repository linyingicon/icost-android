# 重构日志（目录架构升级）

## 1. 执行阶段

1. **扫描**：清点 `lib/` 220 个 Dart 文件（约 7.27 万行）与 `test/` 251 个测试文件；
   分析全部相对 import、`part/part of` 关系、条件导入及 22 个读取源码路径的测试。
2. **建立映射**：为每个旧文件确定目标路径与理由（见第 4 节完整映射表）。
3. **模块迁移**：批量迁移文件并将 lib 内所有内部相对导入统一改为
   `package:youshu_app/...` 包导入（对目录层级变化不敏感，降低后续迁移成本）；
   保留 `part`/`part of` 同目录关系不变。
4. **结构细化**：拆分应用入口与启动流程、错误体系、日志配置、数据库版本与事务、
   备份校验/恢复、同步冲突、格式化、主题 Token；新增网络状态层。
5. **测试调整**：251 个测试文件按层级/业务归档，修复 package 导入、源码路径字符串
   与 `source_reader.dart` 相对引用；更新因文件移动而变化的源码级断言路径。
6. **验证**：`dart format lib test`、`flutter analyze`、`flutter test`、APK 构建。

## 2. 关键结构调整

| 旧文件 | 新文件 | 原因 |
| --- | --- | --- |
| `lib/main.dart`（529 行） | `lib/main.dart`（4 行）+ `app/bootstrap/app_bootstrap.dart` + `app/app.dart` + `app/router/app_router.dart` + `app/lifecycle/app_lifecycle_manager.dart` + `app/config/app_config.dart` + `app/config/environment.dart` | 入口只保留引导；应用根组件、路由、生命周期、配置分离 |
| `lib/core/boot/boot_state.dart` | `lib/app/bootstrap/startup_coordinator.dart` | 启动阶段状态机属于应用引导 |
| `lib/core/di/app_dependencies.dart` | `lib/app/di/dependency_container.dart` + `app/bootstrap/dependency_initializer.dart` | 依赖容器与初始化入口归 app 层 |
| `lib/controllers/*.dart`（12 个） | 各 Feature `presentation/controllers/`；`controller_host.dart` → `core/di/`；`sync_controller.dart` → `core/sync/sync_engine.dart`；`migration_controller.dart` → `data/migrations/` | 按模块归属重组 |
| `lib/ui/*.dart`（约 140 个） | 按 18 个 Feature 的 `presentation/pages|widgets/`，公共组件进 `shared/widgets/`，调色/主题进 `shared/theme/` | Feature-First 页面归属 |
| `lib/data/storage/state_store_io.dart` | `lib/core/database/database_manager.dart` | 数据库底层实现进 core/database |
| `lib/data/persistence.dart` | `lib/core/storage/storage_manager.dart` | 持久化抽象归 core/storage |
| `lib/data/platform_path*.dart` | `lib/core/storage/file_storage*.dart` | 文件路径/导出写文件归 core/storage |
| `lib/data/storage/data_cipher.dart` | `lib/core/security/encryption_service.dart` | 加解密实现进 core/security |
| `lib/data/storage/data_key*.dart` | `lib/core/security/key_manager*.dart` | 密钥管理进 core/security |
| `lib/data/exporting.dart` | `lib/core/backup/backup_service.dart` | 备份导出服务进 core/backup |
| `lib/data/storage/background_tasks.dart` | `lib/core/isolate/isolate_manager.dart` | isolate 入口函数归 core/isolate |
| `lib/core/background/background_executor.dart` | `lib/core/isolate/background_executor.dart` | 统一后台执行器归 core/isolate |
| `lib/core/errors/app_exception.dart` | 拆为 `app_exception.dart`（异常类）+ `error_codes.dart` + `error_handler.dart`（映射），原文件 export 保持 API | 异常体系分层 |
| `lib/core/logging/app_logger.dart` | 拆出 `log_config.dart`（容量上限与脱敏规则），`app_logger.dart` 委托 | 日志配置分离 |
| `lib/data/money.dart` + `lib/core/money/money.dart` | 合并为 `lib/core/utils/money.dart` | 统一金额精度工具 |
| `lib/ui/palette.dart` | `lib/shared/theme/app_colors.dart` | 主题颜色归 shared/theme |
| `lib/shared/theme/app_theme.dart` | 拆为 `app_theme.dart`（出口）+ `app_dimensions.dart`（圆角/间距）+ `app_typography.dart`（文字样式） | 主题 Token 分层 |
| `lib/shared/utils/formatters.dart` | 拆为 `shared/formatters/currency_formatter.dart`、`date_formatter.dart`、`number_formatter.dart` + `formatters.dart` 出口 | 格式化职责分离 |
| `lib/i18n.dart`、`lib/i18n_ext.dart` | `lib/shared/localization/` 下同名文件 + `localization_manager.dart` | 国际化归 shared/localization |
| `lib/ui/common.dart`、`dialog.dart`、`charts.dart`、`keypad.dart`、`swipe_actions.dart` | `shared/widgets/` 及子目录（`dialogs/`、`charts/`、`forms/`、`lists/`） | 公共组件归 shared |
| `lib/data/store.dart` + 15 part | `lib/data/datasources/store.dart` + 同目录 part | 账本数据源归 data/datasources |
| `lib/data/repositories/*` | 保持 `lib/data/repositories/` | 已符合目标分层 |
| `lib/ui/format.dart` | 删除（内容仅为兼容 export） | 统一从 `shared/formatters/formatters.dart` 导入 |
| `lib/data/money.dart`、`lib/core/money/money.dart` | 删除（已合并到 `core/utils/money.dart`） | 消除重复入口 |

## 3. 文件与导入修改统计

- 迁移 lib 文件：**202 个**；另有拆分新增文件（app bootstrap/config/router/lifecycle、
  core 拆分文件、shared 拆分文件等）共 28 个新增 Dart 文件。
- lib 内部所有跨文件相对 import 统一重写为 `package:youshu_app/...`（含条件导入/export）。
- 测试文件 245 个发生导入或源码路径字符串重写；12 个测试的 `source_reader.dart`
  相对导入按新层级重新计算；测试文件重排 234 个。
- 删除文件：`lib/ui/format.dart`、`lib/data/money.dart`、`lib/core/money/money.dart`
  （合并/降级为出口后删除，已确认无残留引用；`flutter analyze` 0 error）。

## 4. 旧 → 新路径完整映射表（移动文件）

| 旧路径 | 新路径 |
| --- | --- |
| `lib/app_controller.dart` | `lib/app/app_controller.dart` |
| `lib/app_controller_checks.dart` | `lib/app/app_controller_checks.dart` |
| `lib/controllers/account_controller.dart` | `lib/features/accounts/presentation/controllers/account_controller.dart` |
| `lib/controllers/analytics_controller.dart` | `lib/features/analytics/presentation/controllers/analytics_controller.dart` |
| `lib/controllers/asset_controller.dart` | `lib/features/assets/presentation/controllers/asset_controller.dart` |
| `lib/controllers/backup_controller.dart` | `lib/features/backup_sync/presentation/controllers/backup_controller.dart` |
| `lib/controllers/benefit_controller.dart` | `lib/features/benefits/presentation/controllers/benefit_controller.dart` |
| `lib/controllers/budget_controller.dart` | `lib/features/budgets/presentation/controllers/budget_controller.dart` |
| `lib/controllers/controller_host.dart` | `lib/core/di/controller_host.dart` |
| `lib/controllers/ledger_controller.dart` | `lib/features/ledgers/presentation/controllers/ledger_controller.dart` |
| `lib/controllers/migration_controller.dart` | `lib/data/migrations/migration_controller.dart` |
| `lib/controllers/settings_controller.dart` | `lib/features/settings/presentation/controllers/settings_controller.dart` |
| `lib/controllers/sync_controller.dart` | `lib/core/sync/sync_engine.dart` |
| `lib/controllers/transaction_controller.dart` | `lib/features/records/presentation/controllers/transaction_controller.dart` |
| `lib/core/background/background_executor.dart` | `lib/core/isolate/background_executor.dart` |
| `lib/core/boot/boot_state.dart` | `lib/app/bootstrap/startup_coordinator.dart` |
| `lib/core/di/app_dependencies.dart` | `lib/app/di/dependency_container.dart` |
| `lib/core/money/money.dart` | `lib/core/utils/money.dart` |
| `lib/data/account_icons.dart` | `lib/data/models/account_icons.dart` |
| `lib/data/allocation.dart` | `lib/features/assets/domain/entities/allocation.dart` |
| `lib/data/app_install.dart` | `lib/core/utils/app_install.dart` |
| `lib/data/app_update.dart` | `lib/core/utils/app_update.dart` |
| `lib/data/app_update_models.dart` | `lib/data/models/app_update_models.dart` |
| `lib/data/automation.dart` | `lib/features/automation/domain/usecases/automation.dart` |
| `lib/data/avatar.dart` | `lib/data/datasources/avatar.dart` |
| `lib/data/avatar/avatar_io.dart` | `lib/data/datasources/avatar_io.dart` |
| `lib/data/avatar/avatar_web.dart` | `lib/data/datasources/avatar_web.dart` |
| `lib/data/biometric.dart` | `lib/core/security/biometric.dart` |
| `lib/data/boot_migration.dart` | `lib/data/migrations/boot_migration.dart` |
| `lib/data/bspatch.dart` | `lib/core/utils/bspatch.dart` |
| `lib/data/cashback.dart` | `lib/features/credit_cards/domain/entities/cashback.dart` |
| `lib/data/category_icons.dart` | `lib/data/models/category_icons.dart` |
| `lib/data/category_suggestions.dart` | `lib/features/categories/domain/usecases/category_suggestions.dart` |
| `lib/data/check_update.dart` | `lib/core/utils/check_update.dart` |
| `lib/data/cloudbase.dart` | `lib/data/datasources/cloudbase.dart` |
| `lib/data/credit_share.dart` | `lib/features/credit_cards/domain/entities/credit_share.dart` |
| `lib/data/csv_import.dart` | `lib/features/import_export/domain/usecases/csv_import.dart` |
| `lib/data/date_keys.dart` | `lib/core/utils/date_keys.dart` |
| `lib/data/emoji_vector.dart` | `lib/data/models/emoji_vector.dart` |
| `lib/data/exporting.dart` | `lib/core/backup/backup_service.dart` |
| `lib/data/icon_library.dart` | `lib/data/models/icon_library.dart` |
| `lib/data/models.dart` | `lib/data/models/models.dart` |
| `lib/data/money.dart` | `lib/core/utils/money.dart` |
| `lib/data/notify.dart` | `lib/features/reminders/data/notifications.dart` |
| `lib/data/notify/notify_io.dart` | `lib/features/reminders/data/notifications_io.dart` |
| `lib/data/notify/notify_stub.dart` | `lib/features/reminders/data/notifications_stub.dart` |
| `lib/data/online_rate.dart` | `lib/data/datasources/online_rate.dart` |
| `lib/data/persistence.dart` | `lib/core/storage/storage_manager.dart` |
| `lib/data/platform_path.dart` | `lib/core/storage/file_storage.dart` |
| `lib/data/platform_path_io.dart` | `lib/core/storage/file_storage_io.dart` |
| `lib/data/platform_path_stub.dart` | `lib/core/storage/file_storage_stub.dart` |
| `lib/data/platform_path_web.dart` | `lib/core/storage/file_storage_web.dart` |
| `lib/data/rc_rewards.dart` | `lib/features/credit_cards/domain/entities/rc_rewards.dart` |
| `lib/data/record_index.dart` | `lib/data/cache/record_index.dart` |
| `lib/data/remote_config.dart` | `lib/data/datasources/remote_config.dart` |
| `lib/data/report_share.dart` | `lib/features/analytics/data/report_share.dart` |
| `lib/data/report_share_io.dart` | `lib/features/analytics/data/report_share_io.dart` |
| `lib/data/report_share_stub.dart` | `lib/features/analytics/data/report_share_stub.dart` |
| `lib/data/schema.dart` | `lib/data/migrations/schema.dart` |
| `lib/data/spike_alert.dart` | `lib/features/analytics/domain/usecases/spike_alert.dart` |
| `lib/data/stock.dart` | `lib/features/investments/data/stock.dart` |
| `lib/data/storage/background_tasks.dart` | `lib/core/isolate/isolate_manager.dart` |
| `lib/data/storage/data_cipher.dart` | `lib/core/security/encryption_service.dart` |
| `lib/data/storage/data_key.dart` | `lib/core/security/key_manager.dart` |
| `lib/data/storage/data_key_io.dart` | `lib/core/security/key_manager_io.dart` |
| `lib/data/storage/data_key_web.dart` | `lib/core/security/key_manager_web.dart` |
| `lib/data/storage/json_store_default.dart` | `lib/core/storage/json_storage_default.dart` |
| `lib/data/storage/json_store_io.dart` | `lib/core/storage/json_storage_io.dart` |
| `lib/data/storage/json_store_web.dart` | `lib/core/storage/json_storage_web.dart` |
| `lib/data/storage/state_store.dart` | `lib/core/database/database_connection.dart` |
| `lib/data/storage/state_store_default.dart` | `lib/core/database/database_connection_default.dart` |
| `lib/data/storage/state_store_io.dart` | `lib/core/database/database_manager.dart` |
| `lib/data/storage/state_store_web.dart` | `lib/core/database/database_connection_web.dart` |
| `lib/data/store.dart` | `lib/data/datasources/store.dart` |
| `lib/data/store_aa.dart` | `lib/data/datasources/store_aa.dart` |
| `lib/data/store_accounts.dart` | `lib/data/datasources/store_accounts.dart` |
| `lib/data/store_analytics.dart` | `lib/data/datasources/store_analytics.dart` |
| `lib/data/store_arrival.dart` | `lib/data/datasources/store_arrival.dart` |
| `lib/data/store_benefits.dart` | `lib/data/datasources/store_benefits.dart` |
| `lib/data/store_categories.dart` | `lib/data/datasources/store_categories.dart` |
| `lib/data/store_helpers.dart` | `lib/data/datasources/store_helpers.dart` |
| `lib/data/store_ledgers.dart` | `lib/data/datasources/store_ledgers.dart` |
| `lib/data/store_migration.dart` | `lib/data/datasources/store_migration.dart` |
| `lib/data/store_rc.dart` | `lib/data/datasources/store_rc.dart` |
| `lib/data/store_records.dart` | `lib/data/datasources/store_records.dart` |
| `lib/data/store_settings.dart` | `lib/data/datasources/store_settings.dart` |
| `lib/data/store_tags.dart` | `lib/data/datasources/store_tags.dart` |
| `lib/data/store_xborder.dart` | `lib/data/datasources/store_xborder.dart` |
| `lib/data/todo.dart` | `lib/features/reminders/domain/entities/todo.dart` |
| `lib/data/update/app_update_client_io.dart` | `lib/data/datasources/app_update_client_io.dart` |
| `lib/data/update/app_update_client_web.dart` | `lib/data/datasources/app_update_client_web.dart` |
| `lib/data/webdav.dart` | `lib/data/datasources/webdav.dart` |
| `lib/data/wechat_auth.dart` | `lib/features/backup_sync/data/wechat_auth.dart` |
| `lib/data/wishlist.dart` | `lib/features/assets/domain/entities/wishlist.dart` |
| `lib/i18n.dart` | `lib/shared/localization/i18n.dart` |
| `lib/i18n_ext.dart` | `lib/shared/localization/i18n_ext.dart` |
| `lib/shared/localization/app_localization.dart` | `lib/shared/localization/localization_manager.dart` |
| `lib/shared/utils/formatters.dart` | `lib/shared/formatters/formatters.dart` |
| `lib/shared/widgets/app_card.dart` | `lib/shared/widgets/cards/app_card.dart` |
| `lib/ui/aa_page.dart` | `lib/features/aa/presentation/pages/aa_page.dart` |
| `lib/ui/about_page.dart` | `lib/features/settings/presentation/pages/about_page.dart` |
| `lib/ui/account_detail.dart` | `lib/features/accounts/presentation/pages/account_detail.dart` |
| `lib/ui/account_form.dart` | `lib/features/accounts/presentation/pages/account_form.dart` |
| `lib/ui/account_page.dart` | `lib/features/accounts/presentation/pages/account_page.dart` |
| `lib/ui/account_picker.dart` | `lib/features/accounts/presentation/widgets/account_picker.dart` |
| `lib/ui/account_pickers.dart` | `lib/features/accounts/presentation/pages/account_pickers.dart` |
| `lib/ui/accounts_list.dart` | `lib/features/accounts/presentation/pages/accounts_list.dart` |
| `lib/ui/accounts_page.dart` | `lib/features/accounts/presentation/pages/accounts_page.dart` |
| `lib/ui/app_shell.dart` | `lib/app/app_shell.dart` |
| `lib/ui/appearance_page.dart` | `lib/features/settings/presentation/pages/appearance_page.dart` |
| `lib/ui/arrivals_page.dart` | `lib/features/automation/presentation/pages/arrivals_page.dart` |
| `lib/ui/assets_page.dart` | `lib/features/assets/presentation/pages/assets_page.dart` |
| `lib/ui/avatar_image.dart` | `lib/shared/widgets/avatar_image.dart` |
| `lib/ui/avatar_image_io.dart` | `lib/shared/widgets/avatar_image_io.dart` |
| `lib/ui/avatar_image_stub.dart` | `lib/shared/widgets/avatar_image_stub.dart` |
| `lib/ui/avatar_image_web.dart` | `lib/shared/widgets/avatar_image_web.dart` |
| `lib/ui/backup_page.dart` | `lib/features/backup_sync/presentation/pages/backup_page.dart` |
| `lib/ui/backup_picker.dart` | `lib/features/backup_sync/presentation/pages/backup_picker.dart` |
| `lib/ui/backup_sync_page.dart` | `lib/features/backup_sync/presentation/pages/backup_sync_page.dart` |
| `lib/ui/bank_picker_page.dart` | `lib/features/accounts/presentation/pages/bank_picker_page.dart` |
| `lib/ui/benefit_archived.dart` | `lib/features/benefits/presentation/pages/benefit_archived.dart` |
| `lib/ui/benefit_detail.dart` | `lib/features/benefits/presentation/pages/benefit_detail.dart` |
| `lib/ui/benefit_form.dart` | `lib/features/benefits/presentation/pages/benefit_form.dart` |
| `lib/ui/benefit_list.dart` | `lib/features/benefits/presentation/pages/benefit_list.dart` |
| `lib/ui/benefit_order.dart` | `lib/features/benefits/presentation/pages/benefit_order.dart` |
| `lib/ui/benefit_orders.dart` | `lib/features/benefits/presentation/pages/benefit_orders.dart` |
| `lib/ui/benefit_pages.dart` | `lib/features/benefits/presentation/pages/benefit_pages.dart` |
| `lib/ui/benefit_selfuse.dart` | `lib/features/benefits/presentation/pages/benefit_selfuse.dart` |
| `lib/ui/benefit_sell.dart` | `lib/features/benefits/presentation/pages/benefit_sell.dart` |
| `lib/ui/bills_page.dart` | `lib/features/records/presentation/pages/bills_page.dart` |
| `lib/ui/brand_picker_page.dart` | `lib/features/accounts/presentation/pages/brand_picker_page.dart` |
| `lib/ui/budget_page.dart` | `lib/features/budgets/presentation/pages/budget_page.dart` |
| `lib/ui/budget_setting_page.dart` | `lib/features/budgets/presentation/pages/budget_setting_page.dart` |
| `lib/ui/cashflow_page.dart` | `lib/features/analytics/presentation/pages/cashflow_page.dart` |
| `lib/ui/categories_page.dart` | `lib/features/categories/presentation/pages/categories_page.dart` |
| `lib/ui/category_bills_page.dart` | `lib/features/records/presentation/pages/category_bills_page.dart` |
| `lib/ui/category_edit_page.dart` | `lib/features/categories/presentation/pages/category_edit_page.dart` |
| `lib/ui/category_move_page.dart` | `lib/features/categories/presentation/pages/category_move_page.dart` |
| `lib/ui/chart_manage_page.dart` | `lib/features/analytics/presentation/pages/chart_manage_page.dart` |
| `lib/ui/charts.dart` | `lib/shared/widgets/charts/charts.dart` |
| `lib/ui/charts_page.dart` | `lib/features/analytics/presentation/pages/charts_page.dart` |
| `lib/ui/check_update_page.dart` | `lib/features/settings/presentation/pages/check_update_page.dart` |
| `lib/ui/claim_setup.dart` | `lib/features/automation/presentation/pages/claim_setup.dart` |
| `lib/ui/cloud_login_page.dart` | `lib/features/backup_sync/presentation/pages/cloud_login_page.dart` |
| `lib/ui/cloud_sync_tab.dart` | `lib/features/backup_sync/presentation/pages/cloud_sync_tab.dart` |
| `lib/ui/combo_page.dart` | `lib/features/records/presentation/pages/combo_page.dart` |
| `lib/ui/common.dart` | `lib/shared/widgets/common.dart` |
| `lib/ui/credit_manager_page.dart` | `lib/features/credit_cards/presentation/pages/credit_manager_page.dart` |
| `lib/ui/csv_import_page.dart` | `lib/features/import_export/presentation/pages/csv_import_page.dart` |
| `lib/ui/currency_net_worth_page.dart` | `lib/features/analytics/presentation/pages/currency_net_worth_page.dart` |
| `lib/ui/currency_page.dart` | `lib/features/settings/presentation/pages/currency_page.dart` |
| `lib/ui/data_center_page.dart` | `lib/features/import_export/presentation/pages/data_center_page.dart` |
| `lib/ui/dialog.dart` | `lib/shared/widgets/dialogs/dialog.dart` |
| `lib/ui/editor_page.dart` | `lib/features/records/presentation/pages/editor_page.dart` |
| `lib/ui/financial_health_page.dart` | `lib/features/analytics/presentation/pages/financial_health_page.dart` |
| `lib/ui/format.dart` | `lib/shared/formatters/formatters.dart` |
| `lib/ui/health_page.dart` | `lib/features/backup_sync/presentation/pages/health_page.dart` |
| `lib/ui/hidden_accounts_page.dart` | `lib/features/accounts/presentation/pages/hidden_accounts_page.dart` |
| `lib/ui/icon_picker_page.dart` | `lib/features/categories/presentation/pages/icon_picker_page.dart` |
| `lib/ui/installment_detail_page.dart` | `lib/features/installments/presentation/pages/installment_detail_page.dart` |
| `lib/ui/installment_form_page.dart` | `lib/features/installments/presentation/pages/installment_form_page.dart` |
| `lib/ui/keypad.dart` | `lib/shared/widgets/forms/keypad.dart` |
| `lib/ui/language_page.dart` | `lib/features/settings/presentation/pages/language_page.dart` |
| `lib/ui/ledgers_page.dart` | `lib/features/ledgers/presentation/pages/ledgers_page.dart` |
| `lib/ui/lock_page.dart` | `lib/features/settings/presentation/pages/lock_page.dart` |
| `lib/ui/more_booking_page.dart` | `lib/features/records/presentation/pages/more_booking_page.dart` |
| `lib/ui/net_trend_page.dart` | `lib/features/analytics/presentation/pages/net_trend_page.dart` |
| `lib/ui/palette.dart` | `lib/shared/theme/app_colors.dart` |
| `lib/ui/password_page.dart` | `lib/features/settings/presentation/pages/password_page.dart` |
| `lib/ui/profile_page.dart` | `lib/features/settings/presentation/pages/profile_page.dart` |
| `lib/ui/profile_sheet_page.dart` | `lib/features/settings/presentation/pages/profile_sheet_page.dart` |
| `lib/ui/quick_repay.dart` | `lib/features/credit_cards/presentation/widgets/quick_repay.dart` |
| `lib/ui/rc_bill_actions.dart` | `lib/features/credit_cards/presentation/widgets/rc_bill_actions.dart` |
| `lib/ui/rc_reward_breakdown_page.dart` | `lib/features/benefits/presentation/pages/rc_reward_breakdown_page.dart` |
| `lib/ui/receivable_page.dart` | `lib/features/assets/presentation/pages/receivable_page.dart` |
| `lib/ui/record_detail_main.dart` | `lib/features/records/presentation/pages/record_detail_main.dart` |
| `lib/ui/record_detail_page.dart` | `lib/features/records/presentation/pages/record_detail_page.dart` |
| `lib/ui/record_detail_sheets.dart` | `lib/features/records/presentation/pages/record_detail_sheets.dart` |
| `lib/ui/record_face.dart` | `lib/features/records/presentation/widgets/record_face.dart` |
| `lib/ui/recurring_page.dart` | `lib/features/automation/presentation/pages/recurring_page.dart` |
| `lib/ui/register_page.dart` | `lib/features/backup_sync/presentation/pages/register_page.dart` |
| `lib/ui/reminder_page.dart` | `lib/features/reminders/presentation/pages/reminder_page.dart` |
| `lib/ui/report_card_page.dart` | `lib/features/analytics/presentation/pages/report_card_page.dart` |
| `lib/ui/responsive.dart` | `lib/shared/utils/responsive.dart` |
| `lib/ui/review_page.dart` | `lib/features/dashboard/presentation/pages/review_page.dart` |
| `lib/ui/saving_plan_form_page.dart` | `lib/features/assets/presentation/pages/saving_plan_form_page.dart` |
| `lib/ui/saving_setting_page.dart` | `lib/features/assets/presentation/pages/saving_setting_page.dart` |
| `lib/ui/savings_page.dart` | `lib/features/assets/presentation/pages/savings_page.dart` |
| `lib/ui/stock_page.dart` | `lib/features/investments/presentation/pages/stock_page.dart` |
| `lib/ui/subscription_page.dart` | `lib/features/automation/presentation/pages/subscription_page.dart` |
| `lib/ui/swipe_actions.dart` | `lib/shared/widgets/lists/swipe_actions.dart` |
| `lib/ui/sync_page.dart` | `lib/features/backup_sync/presentation/pages/sync_page.dart` |
| `lib/ui/system_page.dart` | `lib/features/settings/presentation/pages/system_page.dart` |
| `lib/ui/tag_stats_page.dart` | `lib/features/analytics/presentation/pages/tag_stats_page.dart` |
| `lib/ui/tags_page.dart` | `lib/features/records/presentation/pages/tags_page.dart` |
| `lib/ui/template_page.dart` | `lib/features/records/presentation/pages/template_page.dart` |
| `lib/ui/time_page.dart` | `lib/features/settings/presentation/pages/time_page.dart` |
| `lib/ui/todo_page.dart` | `lib/features/reminders/presentation/pages/todo_page.dart` |
| `lib/ui/tracking_page.dart` | `lib/features/automation/presentation/pages/tracking_page.dart` |
| `lib/ui/visible_tab.dart` | `lib/shared/widgets/visible_tab.dart` |
| `lib/ui/wishlist_page.dart` | `lib/features/assets/presentation/pages/wishlist_page.dart` |
| `lib/ui/xborder_pnl_page.dart` | `lib/features/assets/presentation/pages/xborder_pnl_page.dart` |

## 5. 测试目录调整结果

- `test/`: 1 files
- `test/integration/backup/`: 5 files
- `test/integration/database/`: 4 files
- `test/integration/startup/`: 10 files
- `test/integration/sync/`: 14 files
- `test/migration/`: 4 files
- `test/performance/`: 6 files
- `test/unit/core/`: 15 files
- `test/unit/features/`: 2 files
- `test/unit/features/accounts/`: 2 files
- `test/unit/features/analytics/`: 1 files
- `test/unit/features/assets/`: 8 files
- `test/unit/features/automation/`: 6 files
- `test/unit/features/benefits/`: 4 files
- `test/unit/features/budgets/`: 1 files
- `test/unit/features/categories/`: 3 files
- `test/unit/features/credit_cards/`: 20 files
- `test/unit/features/import_export/`: 1 files
- `test/unit/features/installments/`: 1 files
- `test/unit/features/investments/`: 1 files
- `test/unit/features/ledgers/`: 1 files
- `test/unit/features/records/`: 3 files
- `test/unit/features/reminders/`: 1 files
- `test/unit/shared/`: 19 files
- `test/widget/aa/`: 1 files
- `test/widget/accounts/`: 22 files
- `test/widget/analytics/`: 6 files
- `test/widget/assets/`: 12 files
- `test/widget/automation/`: 3 files
- `test/widget/benefits/`: 9 files
- `test/widget/budgets/`: 1 files
- `test/widget/categories/`: 5 files
- `test/widget/credit_cards/`: 9 files
- `test/widget/installments/`: 2 files
- `test/widget/investments/`: 1 files
- `test/widget/ledgers/`: 2 files
- `test/widget/records/`: 18 files
- `test/widget/reminders/`: 1 files
- `test/widget/settings/`: 3 files
- `test/widget/shared/`: 26 files

## 6. 验证结果

- `flutter pub get`：通过，依赖解析正常。
- `dart format lib test`：494 个 Dart 文件格式化完成。
- `flutter analyze`：0 error / 0 warning（仅历史 `material.dart` 弃用提示等 info）。
- `flutter test --reporter expanded`：**1371 个用例全部通过**（含目录迁移后全部原有测试、权益转卖两阶段测试与独立满减券测试）。
- APK 构建：
  - `flutter build apk --debug`：成功，产物体积 161 MB；
  - `flutter build apk --release`：成功，产物体积 73.2 MB；
  - 包名 `com.youshu.app`，`versionCode=186`，`versionName=1.5.13`；
  - Release 签名校验通过：V2 签名证书 `CN=iCost`。

## 7. 同期功能调整：权益转卖拆分为两阶段

按业务要求，将权益“充电转卖”从“一次填完电先充与卖券收款”拆为两个阶段：

1. **电先充**：`BenefitSellPage` 只录入充电原价，保存时创建 `sale=0` 的代充单并直接确认 `deposit`（预存押金）与 `refund`（退还押金），页面展示充电原价、自付、预存、退押，不再录入卖券收款。
2. **回款登记**：`BenefitSaleOrderPage` 在收到卖券款后通过“登记回款”录入金额并确认 `collect`；未登记回款时确认 `collect` 会被拒绝（提示“请先填写回款金额”），列表与详情显示“回款待登记”。旧数据中已填写 `sale` 的订单保持兼容，可直接确认收款。
3. 数据层：`BenefitSaleOrder.hasSale` 判断是否已登记回款；`createBenefitSaleOrder` 的 `sale` 改为可选（默认 0、拒绝负数）；`confirmBenefitSaleStage` 新增可选 `sale` 参数用于后续登记回款并生成对应收入流水。
4. 测试：新增 `test/unit/features/benefits/benefit_sale_split_test.dart`（3 个用例）覆盖两阶段流程、负数拒绝与旧单兼容。

## 8. 补充：不关联券包也可使用未登记满减券

- `BenefitSellPage` 在不关联券包时新增「满减券（未登记券包可用）」入口，可填写满减门槛与抵扣金额（如满 31 减 30），实时按「自付 = 充电原价 − 抵扣」计算退押与自付；未达门槛时提示不可用并阻止保存。
- `BenefitSaleOrder` 新增 `couponThreshold` 与 `hasCoupon`；`createBenefitSaleOrder` 新增可选参数 `couponThreshold` / `couponCut`，仅允许在 `packageId` 为空时使用，校验门槛、抵扣上限（不能大于门槛）与充电金额达标，不占用任何已登记券包张数或回本统计；已关联券包时填写满减券会被拒绝。
- 代充单详情展示「满减券抵扣（满 ¥X）」与对应自付，充电流水备注区分「满减券抵扣」与未使用的「全额计自付」。
- 新增 `test/unit/features/benefits/benefit_standalone_coupon_test.dart`（4 个用例）与 `test/widget/benefits/benefit_standalone_coupon_test.dart`（2 个用例）。

## 9. 补充：回款 = 券卖出价 + 超出满减门槛部分

- 电先充仍即时执行：存押金 50、实际充电 32、用满31减30券 → 自付 2、立即退回押金 48（退款阶段同步确认）；关联券包与不关联券包的独立满减券逻辑一致。
- 订单保存满减门槛 `couponThreshold`：关联券包取券面充电原价（满 X），独立满减券取填写门槛；旧单可回退读取券包门槛。
- 后续回款阶段改为填写「券卖出价」，回款总额 = 券卖出价 + 超出满减门槛部分（如充电 32、门槛 31 则超出 1；卖券价 25 时回款 26），并分别记录 `salePrice` 与 `sale`；旧流程直接传 `sale` 仍兼容。
- 代充单详情展示券卖出价、超出部分与回款总额拆解，充电流水与回款流水按上述金额记账。

## 10. 保存失败提示与可靠性加固（v1.5.14+187）

- 保存失败横幅显示具体异常摘要，便于定位偶发/环境类保存失败原因；保存成功后自动收起旧的保存失败横幅。
- `_doFlushSave` 对落盘失败自动重试一次（250ms 退避），仍失败才提示导出备份。
- JSON / SQLite 保存在后台 isolate 编码/加密失败时，兜底在主线程完成本次编码加密，避免 isolate 不可用导致保存失败（启动读盘解密仍禁止回退主线程）。
- 全量测试 1371 个用例通过，静态分析 0 error / 0 warning；构建 v1.5.14+187 Debug/Release APK 并校验签名版本。

## 11. 代充进度入口、自动分类图标、回款支出不计收支与到账文案区分（v1.5.15+188）

- 代充进度入口补齐：权益账户详情页（`AccountDetailPage`）与资产页「权益账户」分组新增「代充进度」入口，随时可进入 `BenefitSaleOrdersPage`，第一步「电先充」完成后也能继续登记后续回款；列表同时覆盖未关联券包的独立代充单。
- 系统流水不再一律显示「餐饮」：
  - `recordFace` 改为精确按 `catId` 查分类，未命中时取备注第一段作为名称，并用 `autoCategoryIconFor(name)` 按名称/关键词生成图标与底色；
  - 新增 `autoCategoryIconFor`（分类名/常见消费与收入关键词 → Emoji 线性图标），新增 `Store.autoCategoryIdFor(type, note)` 按名称与备注关键词自动匹配分类；
  - 新建账单页在未手动选择分类时随备注自动切换分类；新建分类页按名称自动生成默认图标；`iconKeyOf` 兼容 `lbadge:`/`cbadge:` 线性图标反查；
  - `Record.isBenefitFlow` 支持不关联券包但带 `benefitSaleId` / `benefitLabel` 的独立单流水。
- 回款走完后的支出口径：确认回款（`collect`）后将同一代充单的 `charge` 流水标记为 `excludeFromStats = true`、`excludeFromBudget = true`；撤销回款时恢复 `excludeFromStats = false`（预算标记保持不恢复为不计预算的既有口径）。
- 到账文案按类型区分：支出统一称「报销入账」，收入与转账称「延时到账」；覆盖记账页到账选择器与工具项、账单左滑动作、流水详情、追踪/到账页标题与选择项，并在 `i18n.dart` 增补「报销入账」「延时到账」英文与繁体词条（保留「延迟到账」兼容）。
- 测试：新增 `test/unit/features/benefits/benefit_progress_entry_test.dart`（4 个用例：独立单流水名称与图标、缺失分类按名称生成图标、按备注自动匹配分类、权益账户详情进入代充进度并登记回款）；更新权益流水、到账文案相关测试断言。
- 验证：`flutter analyze` 0 error / 0 warning；`flutter test --reporter expanded` **1375 个用例全部通过**；构建 v1.5.15+188 Debug/Release APK 并校验版本与签名。

## 12. 底层安全、数据库、性能、迁移、备份与稳定性验收（v1.5.16+189）

- 审计与修复详见 `docs/audit/` 下 8 份报告：`SECURITY_AUDIT.md`、`PERFORMANCE_AUDIT.md`、`DATABASE_AUDIT.md`、`MIGRATION_TEST_REPORT.md`、`BACKUP_RESTORE_TEST_REPORT.md`、`DEVICE_TEST_REPORT.md`、`TEST_COVERAGE.md`、`FIX_LOG.md`。
- 安全修复：
  - 移除 SQLite / JSON 保存在 isolate 失败或超时后回退主线程编码加密的降级路径，失败直接抛出且不覆盖原数据；
  - `DataCipher` 增加 gzip 压缩后再 AES-256-GCM，读取兼容历史未压缩 `YSC1:` 与旧明文 JSON；100k 条保存/读取由约 24s 降至约 1.6-1.7s；
  - `AppLogger` 传递给 `developer.log` 的 error 改用脱敏文本；
  - `AndroidManifest.xml` 关闭 `allowBackup` / `fullBackupContent`，避免系统备份同时带走密文与明文密钥；
  - 后台启动迁移补齐 `modelSchemaVersion` 标记。
- 新增测试：`test/security/security_audit_test.dart`、`test/integration/database/sqlite_store_audit_test.dart`（引入 `sqflite_common_ffi` 真实 SQLite 引擎测试 v1→v3 升级）、`test/integration/backup/backup_restore_audit_test.dart`、`test/migration/migration_audit_test.dart`、`test/performance/large_ledger_benchmark_test.dart`（10k/50k/100k 基准）、`test/stability/stability_audit_test.dart`。
- 验证：`flutter analyze` 0 error / 0 warning；`flutter test --reporter expanded` **1410 个用例全部通过**；`flutter build apk --debug` 成功（versionCode=189）。
- 明确未实现/未验证：SQLCipher 页加密、Android Keystore 密钥封装、WebDAV HTTP 限制、云端/导出加密备份、真机 Android 版本/低内存/Keystore/断电恢复验证（无真机与模拟器）。


## 13. 审计遗留项修复（v1.5.17+190）

- 安全：
  - Android Keystore 密钥封装：`SecureKeyWrapper`（MethodChannel `com.youshu.app/secure_key`）+ `MainActivity.kt` AndroidKeyStore AES-256-GCM；密钥文件 `YSK2:` 格式、旧明文密钥自动升级、失败不覆盖原密钥/数据；无 Keystore 环境兼容明文。
  - SQLCipher：引入 `sqflite_sqlcipher ^3.4.1`，Android 上以主密钥派生子密钥打开加密库；新增 `migratePlainSqliteToEncrypted` 完成历史明文库原位迁移（保留 `.plain-legacy-*`，失败降级明文不删库）。
  - WebDAV 强制 HTTPS：`WebDavConfig.securityError` 及 `WebDavClient` 全方法拦截，公众 HTTP 零请求；仅本机/局域网放行 HTTP；同步开关/手动同步前置校验。
  - 加密备份：`BackupCipher`（`YSBK1:`，PBKDF2-HMAC-SHA256 60000 + gzip + AES-256-GCM），后台 isolate 加解密；导出/云端上传按本机备份密码加密，导入/云恢复自动尝试或弹窗输入；旧明文备份兼容；导出/同步包清除 `backupPass`。
- 性能与结构：
  - `Store.index` 改为 O(1) 快路径 + `markRecordsChanged()` 显式失效，补齐全部记录写路径（到账/AA/RC/迁移/分类/账本/详情页就地改账本等）。
  - `SqliteStateStore` 移除常驻明文 `_payload`；schema v4 迁移移除 7 张空投影表（`kStateStoreSchemaVersion = 4`）。
  - 账单列表增量分页（每页 200 笔 + 加载更多）。
- 验证：`flutter analyze` 0 error / 0 warning；`flutter test --reporter expanded` **1430 个用例全部通过**（新增/补充 20 项）；`flutter build apk --release` 成功（88.3MB，versionCode=190，versionName=1.5.17，V2 签名 `CN=iCost`）。
- 明确未真机验证：Android Keystore 原生运行时、SQLCipher 原生库、真机数据库/WAL/断电恢复、Android 版本矩阵、低内存/OOM（均 `NOT_VERIFIED`，无设备）。


## 14. 香港银行地区识别修复（v1.5.18+191）

- 问题：「建行亚洲信用卡」有港币账单，快速还款时无法选择香港储蓄卡的港币账户。
- 根因：银行选择器中「建行亚洲」是香港银行（region='hk'），但运行时 `regionByName`/`regionOf` 的香港名称模式缺少它，被内地模式里的「建行」抢先命中 → 信用卡被判定为内地卡，`repayAccountCandidates` 只放行内地储蓄卡。
- 修复：`_hkNamePattern` 补齐建行亚洲/建设银行(亚洲)/建亚/CCB Asia、中信银行(国际)/信银国际、平安数字/平安壹账通；`regionOf` 按名称重算使历史误存 region 的旧数据自愈，无需数据迁移。
- 验证：新增 `hk_card_region_repay_test.dart` 4 项（名称识别、旧数据自愈、港币还款候选含香港储蓄卡、内地卡还款不受影响）；全量 1434 用例通过；`flutter analyze` 0 error / 0 warning。


## 15. 地区识别全面排查（v1.5.19+192）

- 用户要求排查其他是否存在同类地区误判；对全部 60+ 银行预设做双向对齐守卫测试（保存口径 `regionByName(名) ?? 预设地区` 必须等于预设地区）。
- 新发现并修复反向误判：汇丰银行(中国)、花旗银行(中国)、渣打银行(中国)、星展银行(中国)、东亚银行(中国)、恒生银行(中国) 名称含香港关键词被误判为香港卡 → 新增 `_cnSubsidiaryPattern`（含大小写不敏感英文 HSBC China）在香港关键词之前判定为内地。
- 受同一 `regionOf` 影响并已确认正确的流程：快速还款候选、账单分期还款账户、香港储蓄卡返现、跨境换算卡（内地⇄香港）、启动迁移补 HK 多币种结构、账户表单香港默认多币种。
- 验证：`hk_card_region_repay_test.dart` 扩至 9 项；全量 1439 用例通过；`flutter analyze` 0 error / 0 warning。


## 16. 自用核销支持券包以外的满减券（v1.5.20+193）

- 问题：用户在「权益用券 → 券自用」时只能用已登记券包，无法像「充电转卖 → 不关联券包」那样使用券包以外的满减券（满 X 减 Y）。
- 数据层：`recordBenefitSelfUse` 的 `packageId` 改为可空；无券包时必须提供 `couponThreshold`/`couponCut`，校验（门槛>0、抵扣≤门槛、消费≥门槛）与 `createBenefitSaleOrder` 同口径；只记实付（charge − 抵扣），不占用任何券包张数、不影响回本/归档，流水记录 `benefitCouponThreshold`/`benefitCouponCut`。
- 界面：自用页新增「不关联券包（满减券）」选择（复用券包选择弹层）、满减券填写/清除、抵扣与实付实时预览；无已登记券包时页面不再拦截，可直接用满减券。
- 验证：新增 unit 4 项 + widget 2 项；权益全量 110 项通过；全量 1471 项通过；`flutter analyze` 0 error / 0 warning。

## 17. P2 剩余功能收尾：历史账单 / 还款与分期提醒 / 选择性恢复增强 / Excel / 自动化规则 / 同步冲突与重试 / 通知时区重排（v1.5.21+194）

- **历史账单（D2）**：`store_credit_bills.dart` 按账单日逐期推导历史账单并冻结已出账金额，信用卡管家页新增「历史账单」弹层。
- **提醒（D3/D5）**：启动每日一次检查信用卡还款日与分期到期期次并推送通知；通知页新增两个开关。`reminder_schedule.dart` 解析每日/每月提醒配置。
- **恢复增强（E1/E2）**：差异预览 `BackupDiff.compare` 逐条统计增删改；选择性恢复支持账户/账本过滤，确认层展示匹配/新增/已存在计数与样本。
- **Excel（E6）**：`excel_io.dart` 手写最小 OOXML 读写（兼容 inlineStr 与 sharedStrings），Android 原生选择 xlsx，复用 CSV 预览导入。
- **自动化（F1/F2）**：规则表（优先级排序/条件/动作）在 `addRecord` 落库前执行，执行日志持久化最多 200 条，规则管理页可增删改排序启停与查看清空日志。
- **同步（F4/F5）**：冲突三选一处理页 + 横幅；阶段进度与 30s/2m/10m 退避重试进度卡。
- **通知时区（F14）**：记录保存时区偏移，回前台偏移变化按已保存配置重排全部已排通知。
- **验证**：`flutter analyze` 0 error / 0 warning；全量 1493 测试通过；Release APK `1.5.21+194` 签名与版本校验通过。

## 18. v1.6.0 财务中心 15 项新增功能（v1.6.0+196）

- **功能**：净资产中心、现金流预测、储蓄目标、订阅管理、债务管理与提前还款模拟、AI 智能记账、消费异常检测、AI 财务顾问、财务健康评分、智能财务报告、多币种管理、银行账单智能导入、家庭共享账本、凭证管理、桌面小组件与快捷记账。
- **数据库**：加密 payload schema v4 → v5，新增派生索引表 `finance_index` / `finance_meta`，旧表结构与旧数据零改动，升级幂等。
- **验证**：`flutter analyze` 0 error / 0 warning；新增 59 条用例 + 全量 1731 条用例通过；Release APK `1.6.0+196` 构建成功。
