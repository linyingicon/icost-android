import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/features/credit_cards/domain/entities/credit_share.dart';
import 'package:youshu_app/features/credit_cards/domain/entities/rc_rewards.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/features/investments/data/stock.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/bank_picker_page.dart';
import 'package:youshu_app/features/benefits/presentation/pages/benefit_pages.dart';
import 'package:youshu_app/features/accounts/presentation/pages/brand_picker_page.dart';
import 'package:youshu_app/features/accounts/presentation/pages/account_order_page.dart';
import 'package:youshu_app/shared/widgets/account_name_text.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/features/credit_cards/presentation/widgets/quick_repay.dart';
import 'package:youshu_app/features/records/presentation/widgets/record_face.dart';
import 'package:youshu_app/features/records/presentation/pages/record_detail_page.dart';
import 'package:youshu_app/features/credit_cards/presentation/widgets/rc_bill_actions.dart';
import 'package:youshu_app/features/benefits/presentation/pages/rc_reward_breakdown_page.dart';
import 'package:youshu_app/features/investments/presentation/pages/stock_page.dart';
import 'package:youshu_app/shared/widgets/lists/swipe_actions.dart';
import 'package:youshu_app/features/automation/presentation/pages/tracking_page.dart';

part 'accounts_list.dart';
part 'account_detail.dart';
part 'account_form.dart';
part 'account_pickers.dart';

// 强调色统一走全局 pal.tint（支持用户自定义强调色 / 深浅色），不再硬编码蓝色
Color get kAccent => pal.tint;

/// 账户类型语义色（全 App 唯一映射，随深浅色切换）。
/// 账户列表分组头、选择类型页、表单类型行统一调用，避免多处硬编码分裂。
Color accountTypeColor(String type) {
  switch (type) {
    case 'credit':
    case 'huabei':
      return pal.red;
    case 'receivable':
      return pal.green;
    case 'payable':
      return pal.orange;
    case 'rc':
      return const Color(0xFFAF52DE);
    case 'benefit':
      return const Color(0xFFE8951F);
    case 'invest':
    case 'investChart':
    case 'safe':
      return pal.tint;
    case 'recharge':
      return const Color(0xFFFF9F0A);
    default:
      return pal.tint;
  }
}

String _hexOf(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
