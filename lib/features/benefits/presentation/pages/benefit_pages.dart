import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/widgets/account_picker.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/features/categories/presentation/pages/icon_picker_page.dart'
    show IconPickerPage, IconPickResult;
import 'package:youshu_app/shared/widgets/forms/keypad.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

/// 权益（券包）相关页面：
/// - BenefitSellPage：充电转卖录入（融入记账流程，生成 4 笔流水）
/// - BenefitListPage：我的券包（回本总览 + 券包列表）
/// - BenefitDetailPage：券包详情（回本分析 / 使用进度 / 转卖记录）
/// - BenefitFormPage：新增 / 编辑券包
///
/// 全部复用 App 的组件、配色（pal）与图标体系（icoGlyph 的 lbadge/cbadge）。

part 'benefit_sell.dart';
part 'benefit_order.dart';
part 'benefit_selfuse.dart';
part 'benefit_list.dart';
part 'benefit_orders.dart';
part 'benefit_archived.dart';
part 'benefit_detail.dart';
part 'benefit_form.dart';
