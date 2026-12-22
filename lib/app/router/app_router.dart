/// 应用路由装配：负责深链 `?screen=` 到各功能页面的映射与默认首页外壳。
library;

import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/app/app_shell.dart';
import 'package:youshu_app/features/accounts/presentation/pages/accounts_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/about_page.dart';
import 'package:youshu_app/features/assets/presentation/pages/assets_page.dart'
    show computeHealth;
import 'package:youshu_app/features/analytics/presentation/pages/financial_health_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/appearance_page.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/backup_sync_page.dart';
import 'package:youshu_app/features/budgets/presentation/pages/budget_setting_page.dart';
import 'package:youshu_app/features/analytics/presentation/pages/cashflow_page.dart';
import 'package:youshu_app/features/categories/presentation/pages/categories_page.dart';
import 'package:youshu_app/features/analytics/presentation/pages/chart_manage_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/currency_page.dart';
import 'package:youshu_app/features/import_export/presentation/pages/data_center_page.dart';
import 'package:youshu_app/features/import_export/presentation/pages/csv_import_page.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/health_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/language_page.dart';
import 'package:youshu_app/features/records/presentation/pages/more_booking_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/password_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/profile_sheet_page.dart';
import 'package:youshu_app/features/reminders/presentation/pages/reminder_page.dart';
import 'package:youshu_app/features/automation/presentation/pages/recurring_page.dart';
import 'package:youshu_app/features/assets/presentation/pages/saving_setting_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/system_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/time_page.dart';
import 'package:youshu_app/features/automation/presentation/pages/tracking_page.dart'
    show TrackingPage;
import 'package:youshu_app/features/ledgers/presentation/pages/ledgers_page.dart';
import 'package:youshu_app/features/analytics/presentation/pages/net_trend_page.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/features/dashboard/presentation/pages/review_page.dart';
import 'package:youshu_app/features/automation/presentation/pages/subscription_page.dart';
import 'package:youshu_app/features/analytics/presentation/pages/tag_stats_page.dart';
import 'package:youshu_app/features/records/presentation/pages/tags_page.dart';
import 'package:youshu_app/features/records/presentation/pages/template_page.dart';
import 'package:youshu_app/features/records/presentation/pages/combo_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/advisor_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/ai_bookkeeping_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/anomaly_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/debt_center_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/finance_center_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/finance_reports_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/health_score_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/household_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/net_worth_center_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/quick_entry_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/savings_goals_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/subscriptions_manager_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/vouchers_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/widget_settings_page.dart';
import 'route_names.dart';
import '../config/environment.dart';

class AppRouter {
  AppRouter._();

  /// 根据当前深链参数构建页面；无匹配时回退到 [AppShell] 默认首页。
  static Widget buildScreen(AppController controller, {String? screen}) {
    final target = screen ?? Environment.screenOverride;
    final store = controller.store;
    switch (target) {
      case RouteNames.editor:
        return EditorPage(controller: controller, defaultMonth: nowMonth());
      case RouteNames.accounts:
        return AccountsPage(controller: controller);
      case RouteNames.accountsForm:
        return Scaffold(
            backgroundColor: pal.bg, body: accountFormPreview(controller));
      case RouteNames.accountPicker:
        return Scaffold(
            backgroundColor: pal.bg,
            body: AccountTypePicker(controller: controller));
      case RouteNames.accountDetail:
        return Scaffold(
            backgroundColor: pal.bg, body: accountDetailPreview(controller));
      case RouteNames.assets:
        return AppShell(controller: controller, initialIndex: 1);
      case RouteNames.assetAllocation:
        if (store == null) return AppShell(controller: controller);
        // 资产配置已并入财务健康页：深链直达财务健康页，与资产页净资产卡入口一致。
        return FinancialHealthPage(
          store: store,
          health: computeHealth(store),
        );
      case RouteNames.savings:
        return AppShell(controller: controller, initialIndex: 2);
      case RouteNames.charts:
        return AppShell(controller: controller, initialIndex: 3);
      case RouteNames.profile:
        return AppShell(controller: controller, initialIndex: 4);
      case RouteNames.budget:
        return BudgetSettingPage(controller: controller);
      case RouteNames.sync:
        return BackupSyncPage(controller: controller, initialTab: 'webdav');
      case RouteNames.data:
        return DataCenterPage(controller: controller);
      case RouteNames.csvImport:
        return CsvImportPage(controller: controller);
      case RouteNames.currency:
        return CurrencyPage(controller: controller);
      case RouteNames.categories:
        return CategoriesPage(controller: controller);
      case RouteNames.ledgers:
        return LedgersPage(controller: controller);
      case RouteNames.tags:
        return TagsPage(controller: controller);
      case RouteNames.templates:
        return TemplatePage(controller: controller);
      case RouteNames.combos:
        return ComboPage(controller: controller);
      // 到账跟踪：直达对应类型的跟踪页（与账户页 RC 积分等入口一致）
      case RouteNames.tracking:
        return TrackingPage(controller: controller, kind: 'all');
      case RouteNames.refundTracking:
        return TrackingPage(controller: controller, kind: 'refund');
      case RouteNames.claimTracking:
        return TrackingPage(controller: controller, kind: 'claim');
      case RouteNames.transferTracking:
        return TrackingPage(controller: controller, kind: 'transfer');
      case RouteNames.rcTracking:
        return TrackingPage(controller: controller, kind: 'rc');
      case RouteNames.assetSettings:
        // 偏好页已并入账户页，保留深链入口但指向账户页
        return AccountsPage(controller: controller);
      case RouteNames.review:
        return ReviewPage(controller: controller);
      case RouteNames.health:
        return HealthPage(controller: controller);
      case RouteNames.netTrend:
        return NetTrendPage(controller: controller);
      case RouteNames.chartManage:
        return ChartManagePage(controller: controller);
      case RouteNames.recurring:
        return RecurringPage(controller: controller);
      case RouteNames.recurringBill:
        return RecurringPage(controller: controller, initialKind: 'bill');
      case RouteNames.savingSetting:
        return SavingSettingPage(controller: controller);
      case RouteNames.backup:
        return BackupSyncPage(controller: controller, initialTab: 'local');
      case RouteNames.password:
        return PasswordPage(controller: controller);
      case RouteNames.appearance:
        return AppearancePage(controller: controller);
      case RouteNames.language:
        return LanguagePage(controller: controller);
      case RouteNames.time:
        return TimePage(controller: controller);
      case RouteNames.about:
        return AboutPage(controller: controller);
      case RouteNames.reminder:
        return ReminderPage(controller: controller);
      case RouteNames.profileSheet:
        return ProfileSheetPage(controller: controller);
      case RouteNames.moreBooking:
        return MoreBookingPage(controller: controller);
      case RouteNames.system:
        return SystemPage(controller: controller);
      case RouteNames.subscription:
        return SubscriptionPage(controller: controller);
      case RouteNames.cashflow:
        return CashflowPage(controller: controller);
      case RouteNames.tagStats:
        return TagStatsPage(controller: controller);
      // v1.5.22 财务中心
      case RouteNames.financeCenter:
        return FinanceCenterPage(controller: controller);
      case RouteNames.netWorthCenter:
        return NetWorthCenterPage(controller: controller);
      case RouteNames.savingsGoals:
        return SavingsGoalsPage(controller: controller);
      case RouteNames.subscriptionsManager:
        return SubscriptionsManagerPage(controller: controller);
      case RouteNames.debtCenter:
        return DebtCenterPage(controller: controller);
      case RouteNames.aiBookkeeping:
        return AiBookkeepingPage(controller: controller);
      case RouteNames.anomalyDetection:
        return AnomalyPage(controller: controller);
      case RouteNames.advisor:
        return AdvisorPage(controller: controller);
      case RouteNames.healthScore:
        return HealthScorePage(controller: controller);
      case RouteNames.financeReports:
        return FinanceReportsPage(controller: controller);
      case RouteNames.household:
        return HouseholdPage(controller: controller);
      case RouteNames.vouchers:
        return VouchersPage(controller: controller);
      case RouteNames.widgetSettings:
        return WidgetSettingsPage(controller: controller);
      case RouteNames.quickEntry:
        return QuickEntryPage(
          controller: controller,
          initialType:
              Uri.base.queryParameters['type'] == 'income' ? 'income' : 'expense',
        );
      default:
        return AppShell(controller: controller);
    }
  }
}
