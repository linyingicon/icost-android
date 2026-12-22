import 'package:flutter/material.dart';

import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

/// 账户展示名：主体名称 + 卡号尾号后缀。
///
/// 尾号单独排版且不参与省略：窄行里长银行名被截断时，
/// 「（1234）」始终完整显示，避免同名多卡又分不出来。
class AccountNameText extends StatelessWidget {
  const AccountNameText({
    super.key,
    required this.account,
    this.style,
    this.suffixStyle,
    this.maxLines = 1,
    this.textAlign,
    this.softWrap,
  });

  /// 直接传账户时使用账户自身的名称与尾号（推荐）。
  final Account account;
  final TextStyle? style;

  /// 尾号后缀样式；默认与主体同字号、弱一档的颜色。
  final TextStyle? suffixStyle;
  final int? maxLines;
  final TextAlign? textAlign;
  final bool? softWrap;

  @override
  Widget build(BuildContext context) {
    final suffix = account.cardSuffix;
    if (suffix.isEmpty) {
      return Text(
        account.name,
        maxLines: maxLines,
        overflow: maxLines == 1 ? TextOverflow.ellipsis : null,
        softWrap: softWrap,
        textAlign: textAlign,
        style: style,
      );
    }
    final base = style ?? const TextStyle();
    final tail = suffixStyle ??
        base.copyWith(color: (base.color ?? pal.label).withValues(alpha: 0.62));
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Flexible(
          child: Text(
            account.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            softWrap: false,
            style: style,
          ),
        ),
        Text(
          suffix,
          maxLines: 1,
          softWrap: false,
          style: tail,
        ),
      ],
    );
  }
}
