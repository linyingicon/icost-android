/// 国际化统一出口（P1-09）。
///
/// - 现有翻译资源仍由 `lib/i18n.dart`（基础词典）与 `lib/i18n_ext.dart`
///   （扩展词典）承载，所有现有翻译保持原样。
/// - 新代码统一从本文件使用 `tr()` / [AppStrings]；新增文案必须同时补齐
///   英文与繁体条目，不直接散落硬编码中文。
library;

export 'package:youshu_app/shared/localization/i18n.dart'
    show tr, currentLocale;

import 'package:youshu_app/shared/localization/i18n.dart' as i18n;

/// 应用当前语言（等价于原 `syncLocale`，供装配层调用）。
void applyLocale(String lang) => i18n.syncLocale(lang);

/// 新功能集中文案（P1-09）。
class AppStrings {
  AppStrings._();

  static String get benefitCostZeroHint => i18n.tr('买券成本可为 0（免费领取）');
  static String get purchaseAmountNotNegative => i18n.tr('购买金额不能为负数');
  static String get invalidBenefitCostFields =>
      i18n.tr('请输入有效的买券成本、券总数、充电原价和每券抵扣');
}
