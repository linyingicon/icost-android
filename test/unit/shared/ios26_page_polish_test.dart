import 'package:flutter_test/flutter_test.dart';

import '../../source_reader.dart';

void main() {
  group('iOS 26 页面精修证据（85–92）', () {
    test('85 首页账单卡片 / 资产展示与布局为真实交互页', () {
      final bills = readDartWithParts(
          'lib/features/records/presentation/pages/bills_page.dart');
      expect(bills, contains('TabLargeTitlePage'));
      expect(bills, contains('_header(store, symbol, summary, records)'));
      expect(bills, contains('_filterChips(store)'));
      expect(bills, contains("emptyState("));

      final assets = readDartWithParts(
          'lib/features/assets/presentation/pages/assets_page.dart');
      expect(assets, contains('净资产'));
      expect(assets, contains('总资产'));
      expect(assets, contains('总负债'));
      expect(assets, contains('TabLargeTitlePage'));
    });

    test('86 记账输入、主操作与内置键盘完整', () {
      final editor = readDartWithParts(
          'lib/features/records/presentation/pages/editor_page.dart');
      expect(editor, contains('Keypad('));
      expect(editor, contains('appNumberField('));
      expect(editor, contains('onDone: () => _save()'));
      expect(editor, contains('onDoneAndAgain: () => _save(again: true)'));
      expect(editor, contains("primaryButton('确定'"));
    });

    test('87 账户详情展示余额与按月交易流水，且逐笔推算余额', () {
      final detail = readDartWithParts(
          'lib/features/accounts/presentation/pages/account_detail.dart');
      expect(detail, contains('账户余额'));
      expect(detail, contains('按月流水'));
      expect(detail, contains('_balanceAfter'));
      expect(detail, contains('_recordRow('));
    });

    test('88 预算进度与超支提示', () {
      final page = readDartWithParts(
          'lib/features/budgets/presentation/pages/budget_page.dart');
      expect(page, contains('LinearProgressIndicator'));
      expect(page, contains('spent / budget'));
      expect(page, contains('over = budget > 0 && spent > budget'));

      final setting = readDartWithParts(
          'lib/features/budgets/presentation/pages/budget_setting_page.dart');
      expect(setting, contains('超支'));
      expect(setting, contains('budgetAlertPct'));
    });

    test('89 报表图表、筛选、数据展示', () {
      final charts = readDartWithParts(
          'lib/features/analytics/presentation/pages/charts_page.dart');
      expect(charts, contains('_summaryCard('));
      expect(charts, contains('_scopeChip('));
      expect(charts, contains('chartPalette()'));
      expect(charts, contains('_summaryCard'));
      expect(charts, contains('_trendBarCard'));
    });

    test('90 信用卡账单与还款界面', () {
      final repay = readDartWithParts(
          'lib/features/credit_cards/presentation/widgets/quick_repay.dart');
      expect(repay, contains('本期应还'));
      expect(repay, contains('未出账'));
      expect(repay, contains("'repayment': true"));
      expect(repay, contains('repayAccountCandidates'));

      final manager = readDartWithParts(
          'lib/features/credit_cards/presentation/pages/credit_manager_page.dart');
      expect(manager, contains('账单'));
    });

    test('91 弹窗与原生底部面板统一入口', () {
      final theme = readDartWithParts('lib/shared/theme/app_colors.dart');
      expect(theme, contains('showAppSheet<T>'));
      expect(theme, contains('showOptionDialog<T>'));
      expect(theme, contains('kIosSheetAnimation'));
      expect(theme, contains('showDragHandle: true'));

      final dialog =
          readDartWithParts('lib/shared/widgets/dialogs/dialog.dart');
      expect(dialog, contains('showAppDialog<T>'));
      expect(dialog, contains('AppDialog'));
      expect(dialog, contains('showAppDatePicker'));
    });

    test('92 设置页分组、图标与层级', () {
      final profile = readDartWithParts(
          'lib/features/settings/presentation/pages/profile_page.dart');
      for (final group in [
        '使用模式',
        '记账',
        '资产与存钱',
        '数据与安全',
        '个性化',
        '提醒与关于',
      ]) {
        expect(profile, contains("groupTitle('$group')"),
            reason: '设置页缺少分组：$group');
      }
      expect(profile, contains('settingRow('));
      expect(profile, contains('_rowIcons'));
    });
  });
}
