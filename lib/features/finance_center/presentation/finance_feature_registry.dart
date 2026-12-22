import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/analytics/presentation/pages/cashflow_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/advisor_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/ai_bookkeeping_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/anomaly_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/debt_center_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/finance_reports_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/health_score_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/household_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/net_worth_center_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/savings_goals_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/subscriptions_manager_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/vouchers_page.dart';
import 'package:youshu_app/features/finance_center/presentation/pages/widget_settings_page.dart';
import 'package:youshu_app/features/import_export/presentation/pages/csv_import_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/currency_page.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

enum FinanceFeatureTone { tint, green, orange, red }

class FinanceFeature {
  final String id;
  final String group;
  final String title;
  final String description;
  final IconData icon;
  final FinanceFeatureTone tone;
  final Widget Function(AppController controller) pageBuilder;

  const FinanceFeature({
    required this.id,
    required this.group,
    required this.title,
    required this.description,
    required this.icon,
    required this.tone,
    required this.pageBuilder,
  });

  Color color(Palette colors) {
    switch (tone) {
      case FinanceFeatureTone.green:
        return colors.green;
      case FinanceFeatureTone.orange:
        return colors.orange;
      case FinanceFeatureTone.red:
        return colors.red;
      case FinanceFeatureTone.tint:
        return colors.tint;
    }
  }

  void open(BuildContext context, AppController controller) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => pageBuilder(controller)),
    );
  }

  /// 存钱首页、图表快捷区等窄宫格使用的短名称。
  String get shortTitle {
    switch (id) {
      case 'netWorth':
        return '净资产';
      case 'cashflow':
        return '现金流';
      case 'goals':
        return '储蓄目标';
      case 'subscriptions':
        return '订阅';
      case 'debt':
        return '债务';
      case 'aiBookkeeping':
        return 'AI记账';
      case 'anomaly':
        return '异常检测';
      case 'advisor':
        return 'AI顾问';
      case 'healthScore':
        return '健康分';
      case 'reports':
        return '报告';
      case 'multiCurrency':
        return '多币种';
      case 'bankImport':
        return '账单导入';
      case 'household':
        return '家庭账本';
      case 'vouchers':
        return '凭证';
      case 'widgets':
        return '小组件';
      default:
        return title.length > 4 ? title.substring(0, 4) : title;
    }
  }
}

const String kFinanceGroupAssets = '资产 · 负债 · 规划';
const String kFinanceGroupInsights = '智能分析';
const String kFinanceGroupTools = '实用扩展';

/// 财务扩展功能的唯一元数据来源：财务中心、外层快捷区和显示设置共用，
/// 避免标题、图标、说明和路由在多个页面重复维护。
final List<FinanceFeature> kFinanceFeatures = <FinanceFeature>[
  FinanceFeature(
    id: 'netWorth',
    group: kFinanceGroupAssets,
    title: '个人净资产中心',
    description: '总资产、总负债、净资产趋势与构成分析',
    icon: Icons.account_balance_wallet_outlined,
    tone: FinanceFeatureTone.tint,
    pageBuilder: (c) => NetWorthCenterPage(controller: c),
  ),
  FinanceFeature(
    id: 'cashflow',
    group: kFinanceGroupAssets,
    title: '未来现金流预测',
    description: '7 / 30 / 60 / 90 天余额预测与资金缺口提醒',
    icon: Icons.auto_graph,
    tone: FinanceFeatureTone.green,
    pageBuilder: (c) => CashflowPage(controller: c),
  ),
  FinanceFeature(
    id: 'goals',
    group: kFinanceGroupAssets,
    title: '储蓄目标管理',
    description: '目标进度、到期提醒、建议月存与存入记录',
    icon: Icons.flag_outlined,
    tone: FinanceFeatureTone.orange,
    pageBuilder: (c) => SavingsGoalsPage(controller: c),
  ),
  FinanceFeature(
    id: 'subscriptions',
    group: kFinanceGroupAssets,
    title: '订阅管理',
    description: '周期成本、续费提醒与自动扣款入账',
    icon: Icons.subscriptions_outlined,
    tone: FinanceFeatureTone.tint,
    pageBuilder: (c) => SubscriptionsManagerPage(controller: c),
  ),
  FinanceFeature(
    id: 'debt',
    group: kFinanceGroupAssets,
    title: '债务管理中心',
    description: '贷款登记、还款计划、提前还款模拟与压力分析',
    icon: Icons.account_balance_outlined,
    tone: FinanceFeatureTone.red,
    pageBuilder: (c) => DebtCenterPage(controller: c),
  ),
  FinanceFeature(
    id: 'aiBookkeeping',
    group: kFinanceGroupInsights,
    title: 'AI 智能记账',
    description: '自然语言记账、小票文本解析与重复消费提醒',
    icon: Icons.auto_awesome_outlined,
    tone: FinanceFeatureTone.tint,
    pageBuilder: (c) => AiBookkeepingPage(controller: c),
  ),
  FinanceFeature(
    id: 'anomaly',
    group: kFinanceGroupInsights,
    title: '消费异常检测',
    description: '大额、重复、周期上涨和分类激增提醒',
    icon: Icons.warning_amber_rounded,
    tone: FinanceFeatureTone.orange,
    pageBuilder: (c) => AnomalyPage(controller: c),
  ),
  FinanceFeature(
    id: 'advisor',
    group: kFinanceGroupInsights,
    title: 'AI 财务顾问',
    description: '基于本机账目生成洞察，并展示对应数据依据',
    icon: Icons.lightbulb_outline,
    tone: FinanceFeatureTone.green,
    pageBuilder: (c) => AdvisorPage(controller: c),
  ),
  FinanceFeature(
    id: 'healthScore',
    group: kFinanceGroupInsights,
    title: '财务健康评分',
    description: '五维评分、等级说明与改善建议',
    icon: Icons.monitor_heart_outlined,
    tone: FinanceFeatureTone.red,
    pageBuilder: (c) => HealthScorePage(controller: c),
  ),
  FinanceFeature(
    id: 'reports',
    group: kFinanceGroupInsights,
    title: '智能财务报告',
    description: '日报、月报、年报与可导出的 Markdown 报告',
    icon: Icons.description_outlined,
    tone: FinanceFeatureTone.tint,
    pageBuilder: (c) => FinanceReportsPage(controller: c),
  ),
  FinanceFeature(
    id: 'multiCurrency',
    group: kFinanceGroupTools,
    title: '多币种管理',
    description: '自定义币种、汇率更新、历史汇率与折算',
    icon: Icons.currency_exchange,
    tone: FinanceFeatureTone.tint,
    pageBuilder: (c) => CurrencyPage(controller: c),
  ),
  FinanceFeature(
    id: 'bankImport',
    group: kFinanceGroupTools,
    title: '银行账单智能导入',
    description: 'CSV / Excel 映射、预览去重、批量分类与撤销',
    icon: Icons.upload_file_outlined,
    tone: FinanceFeatureTone.green,
    pageBuilder: (c) => CsvImportPage(controller: c),
  ),
  FinanceFeature(
    id: 'household',
    group: kFinanceGroupTools,
    title: '家庭共享账本',
    description: '成员权限、共享账本、家庭统计与冲突裁决',
    icon: Icons.family_restroom,
    tone: FinanceFeatureTone.orange,
    pageBuilder: (c) => HouseholdPage(controller: c),
  ),
  FinanceFeature(
    id: 'vouchers',
    group: kFinanceGroupTools,
    title: '发票与凭证管理',
    description: '小票、发票与账单附件的关联、搜索和查看',
    icon: Icons.receipt_long_outlined,
    tone: FinanceFeatureTone.red,
    pageBuilder: (c) => VouchersPage(controller: c),
  ),
  FinanceFeature(
    id: 'widgets',
    group: kFinanceGroupTools,
    title: '桌面小组件与快捷记账',
    description: '今日 / 本月支出、快捷记账、账户余额与隐私遮罩',
    icon: Icons.widgets_outlined,
    tone: FinanceFeatureTone.tint,
    pageBuilder: (c) => WidgetSettingsPage(controller: c),
  ),
];

const List<String> kFinanceFeatureGroups = <String>[
  kFinanceGroupAssets,
  kFinanceGroupInsights,
  kFinanceGroupTools,
];

/// 图表页外层快捷区优先展示的高频功能；其余功能通过「全部功能」进入。
const List<String> kFinanceQuickFeatureIds = <String>[
  'netWorth',
  'cashflow',
  'goals',
  'subscriptions',
  'debt',
  'healthScore',
  'reports',
  'vouchers',
];
