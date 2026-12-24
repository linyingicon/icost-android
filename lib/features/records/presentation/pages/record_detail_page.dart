import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/account_name_text.dart';
import 'package:youshu_app/features/aa/presentation/pages/aa_page.dart';
import 'package:youshu_app/features/accounts/presentation/widgets/account_picker.dart';
import 'package:youshu_app/features/automation/presentation/pages/claim_setup.dart';
import 'package:youshu_app/features/records/presentation/pages/editor_page.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';
import 'package:youshu_app/shared/widgets/forms/keypad.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/features/credit_cards/presentation/widgets/rc_bill_actions.dart';
import 'package:youshu_app/features/records/presentation/widgets/record_face.dart';
import 'package:youshu_app/features/records/presentation/widgets/record_photo_field.dart';

import 'package:youshu_app/shared/widgets/lists/swipe_actions.dart';

part 'record_detail_main.dart';
part 'record_detail_sheets.dart';
